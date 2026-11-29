import AppKit
import CursorCore
import MacIntegration

/// Owns the preview and fragment until the pending proposal or write releases it.
final class WordPicture {
    enum SearchFailure: LocalizedError {
        case noResults
        var errorDescription: String? { "未找到可用的公共领域图片。请换一个主题后重试。" }
    }
    struct Metadata: Decodable {
        let title, license, description: String
        let sourceURL: URL
    }
    let directory: URL
    let metadata: Metadata
    let image: NSImage
    var fragment: WordImageFragment {
        WordImageFragment(file: directory.appendingPathComponent("office-image-" + directory.lastPathComponent + ".docx"),
                          description: metadata.description)
    }
    private init(directory: URL, metadata: Metadata, image: NSImage) {
        self.directory = directory
        self.metadata = metadata
        self.image = image
    }
    deinit { try? FileManager.default.removeItem(at: directory) }

    static func search(query: String, run: PredictionRun) throws -> WordPicture {
        let environment = NativeSessionLauncher.environment(codex: nil)
        guard let script = Bundle.main.url(forResource: "word_image", withExtension: "py"),
              let python = EnvironmentDiagnostics.python(environment: environment).url else {
            throw BridgeFailure("Word 联网配图需要 Python 3 和 Pillow。请按使用指南安装后重试。")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            let process = Process()
            process.executableURL = python
            process.environment = environment
            process.arguments = EnvironmentDiagnostics.workerArguments(for: python, [script.path, query, directory.path])
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try run.execute(process, timeout: 55, timeoutError: BridgeFailure("搜索公共图片超时，请稍后重试。"))
            if process.terminationStatus == 2 { throw SearchFailure.noResults }
            guard process.terminationStatus == 0 else {
                throw BridgeFailure("公共素材下载失败，请检查网络后重试。")
            }
            let metadata = try JSONDecoder().decode(Metadata.self, from: Data(contentsOf: directory.appendingPathComponent("metadata.json")))
            guard metadata.sourceURL.scheme == "https", metadata.sourceURL.host == "commons.wikimedia.org" else {
                throw BridgeFailure("素材来源无法核对，请重新搜索。")
            }
            guard let image = NSImage(contentsOf: directory.appendingPathComponent("web-0.png")) else {
                throw BridgeFailure("无法打开图片预览，请重新搜索。")
            }
            return WordPicture(directory: directory, metadata: metadata, image: image)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
}
