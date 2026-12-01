import AppKit
import CryptoKit
import MachO
import Security

struct UpdateFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct GitHubUpdate {
    static let repository = "genalyu/office-cursor"
    static let identifier = "io.github.genalyu.pptcursor"
    #if arch(arm64)
    static let archiveName = "office-cursor-macOS-arm64.zip"
    #else
    static let archiveName = "office-cursor-macOS-x86_64.zip"
    #endif

    let build: Int
    let version: String
    let archive: URL
    let size: Int
    let digest: String

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name, state: String
            let label, digest: String?
            let size: Int
        }
        let tag_name: String
        let draft: Bool
        let assets: [Asset]
    }

    static func newest(in data: Data, after installed: Int) throws -> GitHubUpdate? {
        let releases = try JSONDecoder().decode([Release].self, from: data)
        return releases.compactMap { release -> GitHubUpdate? in
            let tag = release.tag_name
            guard !release.draft,
                  tag.range(of: #"^v[0-9]+\.[0-9]+\.[0-9]+(-preview\.[0-9]+)?$"#, options: .regularExpression) != nil,
                  let asset = release.assets.first(where: { $0.name == archiveName && $0.state == "uploaded" }),
                  asset.size > 0, let hash = asset.digest,
                  hash.range(of: #"^sha256:[0-9a-f]{64}$"#, options: .regularExpression) != nil else { return nil }
            let parts = String(tag.dropFirst()).components(separatedBy: "-preview.")
            let number = parts.count == 2 ? parts[1] : String((asset.label ?? "").dropFirst("build-".count))
            guard parts.count == 2 || asset.label == "build-" + number,
                  let build = Int(number), build > installed else { return nil }
            let archive = URL(string: "https://github.com/" + repository + "/releases/download/" + tag + "/" + archiveName)!
            return GitHubUpdate(build: build, version: parts[0], archive: archive, size: asset.size, digest: String(hash.dropFirst(7)))
        }.max { $0.build < $1.build }
    }

    static func check(after installed: Int) async throws -> GitHubUpdate? {
        var best: GitHubUpdate?
        var page = 1
        while true {
            let url = URL(string: "https://api.github.com/repos/" + repository + "/releases?per_page=100&page=" + String(page))!
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw UpdateFailure("未能读取 GitHub 发布记录，请稍后重试。")
            }
            if let next = try newest(in: data, after: best?.build ?? installed) { best = next }
            guard http.value(forHTTPHeaderField: "Link")?.contains("rel=\"next\"") == true else { return best }
            page += 1
        }
    }

    func download(for installed: URL) async throws -> PreparedUpdate {
        let (file, response) = try await URLSession.shared.download(from: archive)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateFailure("下载更新失败，请稍后重试。") }
        return try prepare(file: file, for: installed)
    }

    func prepare(file: URL, for installed: URL) throws -> PreparedUpdate {
        let fm = FileManager.default
        let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
        guard bytes.count == size, SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == digest else {
            throw UpdateFailure("下载文件的 SHA-256 校验失败，请重新下载。")
        }
        let folder = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: installed, create: true)
        do {
            try PreparedUpdate.run("/usr/bin/ditto", ["-x", "-k", file.path, folder.path])
            let app = folder.appendingPathComponent("Office Cursor.app")
            let identity = try installed.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
            guard let old = Bundle(url: installed), old.bundleIdentifier == Self.identifier,
                  let oldBuild = old.infoDictionary?["CFBundleVersion"] as? String, let oldNumber = Int(oldBuild), oldNumber < build,
                  let bundle = Bundle(url: app), bundle.bundleIdentifier == Self.identifier,
                  bundle.infoDictionary?["CFBundleVersion"] as? String == String(build),
                  bundle.infoDictionary?["CFBundleShortVersionString"] as? String == version,
                  let executable = bundle.executableURL, fm.isExecutableFile(atPath: executable.path) else {
                throw UpdateFailure("下载包与当前应用或发布版本不匹配。")
            }
            try PreparedUpdate.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
            let oldTeam = try Self.signingTeam(of: installed)
            if let oldTeam, try Self.signingTeam(of: app) != oldTeam { throw UpdateFailure("新版应用的签名团队不匹配。") }
            #if arch(arm64)
            let cpu = CPU_TYPE_ARM64
            #else
            let cpu = CPU_TYPE_X86_64
            #endif
            guard bundle.executableArchitectures?.contains(NSNumber(value: cpu)) == true else {
                throw UpdateFailure("下载包不支持本机架构。")
            }
            return PreparedUpdate(installed: installed, staged: app, identity: identity)
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    private static func signingTeam(of app: URL) throws -> String? {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess else {
            throw UpdateFailure("无法读取应用签名。")
        }
        return (info as NSDictionary?)?[kSecCodeInfoTeamIdentifier] as? String
    }
}

struct PreparedUpdate {
    let installed, staged: URL
    let identity: (any NSCopying & NSObjectProtocol & NSSecureCoding)?

    static func run(_ binary: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateFailure("更新步骤失败（" + process.executableURL!.lastPathComponent + "）。") }
    }

    func install(relaunch: (URL) throws -> Void) throws {
        let current = URL(fileURLWithPath: installed.path)
        let currentID = try current.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        guard let identity, let currentID, identity.isEqual(currentID) else { throw UpdateFailure("应用已移动或被另一项更新替换，请重新检查。") }
        func swap() throws {
            guard renameatx_np(AT_FDCWD, staged.path, AT_FDCWD, installed.path, UInt32(RENAME_SWAP)) == 0 else {
                throw UpdateFailure("无法替换应用。请将 Office Cursor 拖入可写的「应用程序」文件夹后再试。")
            }
        }
        try swap()
        do { try relaunch(installed) }
        catch { try swap(); throw error }
        try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
    }
}
