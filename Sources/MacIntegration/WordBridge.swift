import Foundation
import CursorCore

public struct WordImageFragment: Encodable {
    public let path, description: String
    public init(file: URL, description: String) { self.path = file.path; self.description = description }
}

public struct WordDocumentChanged: LocalizedError {
    public init() {}
    public var errorDescription: String? { "Word 当前文稿已切换。请核对文件，再点击「选择当前文稿」。" }
}

public struct WordStaleSelection: LocalizedError {
    public var errorDescription: String? { "Word 正文或选区已变化，正在更新建议。" }
}

public enum WordBridge {
    public static func currentDocumentURL() throws -> URL? {
        guard let path: String = try run(["document"]) else { return nil }
        return OfficeDocument(url: URL(fileURLWithPath: path))?.url
    }

    public static func capture(in document: URL? = nil) throws -> WordSnapshot? {
        try run(document.map { ["capture", $0.path] } ?? [])
    }

    public static func apply(_ prediction: WordPrediction, to baseline: WordSnapshot, image: WordImageFragment? = nil) throws -> WordSnapshot {
        try prediction.validate(for: baseline)
        guard (prediction.edits.first?.operation == .insertImageAfter) == (image != nil) else {
            throw BridgeFailure("请先生成并核对图片预览。")
        }
        struct Request: Encodable { let baseline: WordSnapshot; let proposal: WordPrediction; let image: WordImageFragment? }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("office-word-" + UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        let data = try JSONEncoder().encode(Request(baseline: baseline, proposal: prediction, image: image))
        guard FileManager.default.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw BridgeFailure("无法准备 Word 修改，请重试。")
        }
        guard let result: WordSnapshot = try run(["apply", file.path]) else { throw BridgeFailure("Word 文稿已关闭。") }
        return result
    }

    private static func run<Value: Decodable>(_ arguments: [String]) throws -> Value? {
        guard let script = ResourcesBundle.value.url(forResource: "word", withExtension: "js") else {
            throw BridgeFailure("Word 组件缺失，请重新安装 Office Cursor。")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", script.path] + arguments
        let data = try BridgeProcess.collect(process, arguments: arguments, applicationName: "Word")
        guard process.terminationStatus == 0 else {
            let detail = String(decoding: data, as: UTF8.self)
            if detail.contains("WORD_DOCUMENT_CHANGED") { throw WordDocumentChanged() }
            if detail.contains("WORD_STALE") { throw WordStaleSelection() }
            if detail.contains("WORD_UNSUPPORTED") { throw BridgeFailure("当前内容需要保留复杂结构或修订记录，暂不能直接采纳此修改。") }
            if arguments.first == "apply" { throw BridgeFailure("Word 未确认写入结果。请先核对实际内容，再重新生成建议。") }
            throw BridgeFailure("无法读取 Word 正文。请确认光标位于本地 DOCX 正文中，并处理 Word 或系统的待办弹窗。")
        }
        return try JSONDecoder().decode(Value?.self, from: data)
    }
}
