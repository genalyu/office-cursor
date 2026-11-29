import AppKit
import CursorCore
import Security
import LocalAuthentication

enum ModelConnection { case cli, api(APISettings) }
enum ModelConnectionRequest {
    case cli
    case api(base: String, model: String, typedKey: String, cachedSettings: APISettings?)
}

final class ModelSettings: NSObject {
    static let beijing = "https://dashscope.aliyuncs.com/compatible-mode/v1"
    private static let keychainLock = NSLock()
    private static let defaults = UserDefaults.standard
    private static func query(_ base: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "io.github.genalyu.pptcursor.model",
         kSecAttrAccount as String: base]
    }

    static var hasSavedConnection: Bool { defaults.string(forKey: "modelBase") != nil }

    /// Only endpoint and model are needed to populate the settings form.
    static func rememberedAPI(preferences: UserDefaults = .standard) -> APISettings? {
        guard let base = preferences.string(forKey: "modelBase") ?? preferences.string(forKey: "lastAPIBase"),
              APISettings.accepts(baseURL: base) else { return nil }
        return APISettings(model: preferences.string(forKey: "modelName") ?? "qwen4-max", key: "", baseURL: base)
    }

    static func unlockRequest(preferences: UserDefaults = .standard) -> ModelConnectionRequest? {
        guard preferences.string(forKey: "modelBase") != nil,
              let saved = rememberedAPI(preferences: preferences) else { return nil }
        return .api(base: saved.baseURL, model: saved.model, typedKey: "", cachedSettings: nil)
    }

    static func restore() -> APISettings? {
        guard let base = defaults.string(forKey: "modelBase"),
              APISettings.accepts(baseURL: base), let key = try? secret(base), !key.isEmpty else { return nil }
        return APISettings(model: defaults.string(forKey: "modelName") ?? "qwen4-max", key: key, baseURL: base)
    }

    private static func secret(_ base: String, interactive: Bool = false) throws -> String? {
        keychainLock.lock()
        defer { keychainLock.unlock() }
        // Existing installations use the legacy login keychain, which can ignore
        // LAContext for an ACL/signature prompt. Deny interaction for background reads.
        var previousInteraction: DarwinBoolean = true
        if !interactive {
            SecKeychainGetUserInteractionAllowed(&previousInteraction)
            SecKeychainSetUserInteractionAllowed(false)
        }
        defer { if !interactive { SecKeychainSetUserInteractionAllowed(previousInteraction.boolValue) } }
        var item: CFTypeRef?
        var request = query(base)
        request[kSecReturnData as String] = true
        // A rebuilt ad-hoc signature can require Keychain authorization. Never
        // block startup or merely opening a settings form on a password dialog.
        if !interactive {
            let context = LAContext()
            context.interactionNotAllowed = true
            request[kSecUseAuthenticationContext as String] = context
        }
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            let detail = status == errSecUserCanceled ? "已取消授权。需要时可再次点击解锁。"
                : "系统未允许读取已保存的密钥。可以重新解锁，或在「更多选项 → 模型连接」选择其他连接。"
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: detail])
        }
        guard let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(base: String, model: String, key: String) throws -> APISettings {
        keychainLock.lock()
        defer { keychainLock.unlock() }
        let attributes = [kSecValueData as String: Data(key.utf8)]
        let request = query(base)
        var status = SecItemUpdate(request as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(request.merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        defaults.set(base, forKey: "modelBase")
        defaults.set(model, forKey: "modelName")
        return APISettings(model: model, key: key, baseURL: base)
    }

    private let provider = NSPopUpButton()
    private let model = NSTextField()
    private let key = NSSecureTextField()
    private let endpoint = NSTextField()
    private let grid = NSGridView()
    private let panel = NSAlert()
    private var current: APISettings?

    @objc private func changeProvider() {
        let index = provider.indexOfSelectedItem
        let isBailian = index == 0
        let matches = current.map { ($0.baseURL != APISettings.openAIBase) == isBailian } ?? false
        endpoint.stringValue = matches ? current!.baseURL : (isBailian ? Self.beijing : APISettings.openAIBase)
        model.stringValue = matches ? current!.model : (isBailian ? "qwen4-max" : "gpt-5-mini")
        key.stringValue = ""
        key.placeholderString = matches ? "留空沿用已保存密钥，必要时由系统授权" : "输入 API 密钥"
        key.toolTip = "密钥存储在 macOS 钥匙串。输入新值可替换此地址的密钥。"
        for i in 1...3 { grid.row(at: i).isHidden = index == 2 }
        grid.row(at: 3).isHidden = !isBailian
    }

    static func resolve(_ request: ModelConnectionRequest,
                        preferences: UserDefaults = .standard,
                        loadKey: @escaping (String) throws -> String? = { try secret($0, interactive: true) },
                        writeKey: @escaping (String, String, String) throws -> APISettings = { try save(base: $0, model: $1, key: $2) },
                        completion: @escaping (Result<ModelConnection, Error>) -> Void) {
        // Security.framework may wait for its own authorization UI. Keep both
        // reads and writes off AppKit's event loop.
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result<ModelConnection, Error> {
                switch request {
                case .cli:
                    if let base = preferences.string(forKey: "modelBase") {
                        preferences.set(base, forKey: "lastAPIBase")
                    }
                    preferences.removeObject(forKey: "modelBase")
                    return .cli
                case let .api(base, model, typedKey, cachedSettings):
                    if !typedKey.isEmpty { return .api(try writeKey(base, model, typedKey)) }
                    let settings: APISettings
                    if let cachedSettings { settings = cachedSettings.selecting(model: model) }
                    else if let key = try loadKey(base), !key.isEmpty {
                        settings = APISettings(model: model, key: key, baseURL: base)
                    } else {
                        throw NSError(domain: "OfficeCursor.ModelConnection", code: 1,
                                      userInfo: [NSLocalizedDescriptionKey: "钥匙串中找不到此接口的密钥。请在「更多选项 → 模型连接」检查接口或选择其他连接。"])
                    }
                    // Reusing an existing key needs no second Keychain write/prompt.
                    preferences.set(base, forKey: "modelBase")
                    preferences.set(model, forKey: "modelName")
                    return .api(settings)
                }
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    static func choose(current: APISettings?) -> ModelConnectionRequest? {
        let form = ModelSettings()
        return withExtendedLifetime(form) { form.show(current) }
    }

    private func show(_ settings: APISettings?) -> ModelConnectionRequest? {
        current = settings ?? Self.rememberedAPI()
        provider.addItems(withTitles: ["阿里云百炼", "OpenAI", "Codex CLI"])
        if settings != nil || Self.hasSavedConnection, let current {
            provider.selectItem(at: current.baseURL == APISettings.openAIBase ? 1 : 0)
        } else {
            provider.selectItem(at: 2)
        }
        provider.target = self
        provider.action = #selector(changeProvider)
        for (label, field) in [("服务商", provider as NSView), ("模型", model), ("API 密钥", key), ("连接地址", endpoint)] {
            grid.addRow(with: [NSTextField(labelWithString: label), field])
            field.setAccessibilityLabel(label)
        }
        grid.column(at: 0).width = 76
        grid.column(at: 1).width = 350
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .fill
        grid.rowSpacing = 12
        grid.columnSpacing = 14
        for index in 0..<grid.numberOfRows {
            grid.row(at: index).height = 26
            grid.row(at: index).yPlacement = .center
        }
        grid.frame = NSRect(x: 0, y: 0, width: 440, height: 146)
        endpoint.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        endpoint.toolTip = "百炼北京、国际地域或业务空间的 HTTPS 接口地址"
        model.placeholderString = "服务商提供的模型名称"
        if let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") {
            panel.icon = NSImage(contentsOf: icon)
        }
        panel.messageText = "模型连接"
        panel.informativeText = "生成建议时，当前页或段落上下文会发送给所选模型服务。API 密钥保存在这台 Mac 的钥匙串中。"
        panel.accessoryView = grid
        panel.addButton(withTitle: "保存连接")
        panel.addButton(withTitle: "取消")
        changeProvider()
        while panel.runModal() == .alertFirstButtonReturn {
            if provider.indexOfSelectedItem == 2 {
                return .cli
            }
            let base = endpoint.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let name = model.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard APISettings.accepts(baseURL: base), !name.isEmpty,
                  (base != APISettings.openAIBase) == (provider.indexOfSelectedItem == 0) else {
                panel.informativeText = "请检查模型名称及服务商的 HTTPS 接口地址。"
                continue
            }
            let typed = key.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let cached = settings.flatMap { $0.baseURL == base ? $0 : nil }
            return .api(base: base, model: name, typedKey: typed, cachedSettings: cached)
        }
        return nil
    }
}
