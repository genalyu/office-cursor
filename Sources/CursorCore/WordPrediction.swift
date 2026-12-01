import Foundation

public struct WordTextEdit: Codable, Equatable, Sendable {
    public enum Operation: String, Codable, Sendable { case replaceText, insertBefore, insertAfter, setAlignment, setHeadingLevel, insertImageAfter }
    public let operation: Operation
    public let paragraphStart: Int
    public let before, after: String

    public var headingLevel: Int? {
        guard operation == .setHeadingLevel, let level = Int(after), (0...9).contains(level), after == String(level) else { return nil }
        return level
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        operation = values.contains(.operation) ? try values.decode(Operation.self, forKey: .operation) : .replaceText
        paragraphStart = try values.decode(Int.self, forKey: .paragraphStart)
        before = try values.decode(String.self, forKey: .before)
        after = try values.decode(String.self, forKey: .after)
    }
}

private enum WordProposalError: String, LocalizedError {
    case structure = "建议需要包含有效的摘要和最多一项修改。"
    case target = "修改位置必须是当前 Word 页中可编辑的段落，跨页段落仅支持修改本页文字。"
    case original = "建议中的原文必须与目标段落完全一致，且不含末尾的段落标记。"
    case content = "修改后的内容必须符合所选操作的格式和长度要求。"
    case formatting = "段落格式的原值必须匹配，并且新值必须有效且不同。"
    case unchanged = "修改前后的文字相同。"
    case image = "本次建议仅支持文字和格式修改。"

    var errorDescription: String? { rawValue }
}

public struct WordPrediction: Codable, Equatable, Sendable {
    public let summary: String
    public let edits: [WordTextEdit]

    public func validate(for baseline: WordSnapshot) throws {
        guard baseline.protection == "no document protection", !baseline.trackRevisions,
              !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              summary.count <= 500, edits.count <= 1 else { throw WordProposalError.structure }
        let targets = Dictionary(grouping: baseline.paragraphs, by: \.start)
        for edit in edits {
            guard let candidates = targets[edit.paragraphStart], candidates.count == 1,
                  let paragraph = candidates.first, paragraph.readOnly != true,
                  (paragraph.partial == true ? edit.operation == .replaceText : paragraph.text.hasSuffix("\r")) else { throw WordProposalError.target }
            guard !edit.after.unicodeScalars.contains(where: {
                      ($0.value < 32 && $0.value != 9) || $0.value == 0x85 || $0.value == 0x2028 || $0.value == 0x2029
                  }), edit.after.utf16.count <= 12000 else { throw WordProposalError.content }
            if edit.operation != .setAlignment && edit.operation != .setHeadingLevel && !paragraph.editableText.utf16.elementsEqual(edit.before.utf16) {
                throw WordProposalError.original
            }
            switch edit.operation {
            case .setHeadingLevel:
                guard let style = paragraph.style, !style.isEmpty,
                      let current = paragraph.outlineLevel, (0...9).contains(current),
                      edit.before == String(current), let level = edit.headingLevel, level != current else {
                    throw WordProposalError.formatting
                }
            case .insertImageAfter:
                guard !edit.after.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, edit.after.count <= 160,
                      !edit.after.contains("\t") else { throw WordProposalError.content }
            case .setAlignment:
                guard let current = paragraph.alignment, current.rawValue == edit.before,
                      let target = WordAlignment(rawValue: edit.after), target != current else {
                    throw WordProposalError.formatting
                }
            case .replaceText:
                guard edit.before != edit.after else { throw WordProposalError.unchanged }
            case .insertBefore, .insertAfter:
                guard !edit.after.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw WordProposalError.content }
            }
        }
    }

    public static func read(_ data: Data, for baseline: WordSnapshot, requireOperation: Bool = false) throws -> WordPrediction {
        let legacyKeys: Set<String> = ["paragraphStart", "before", "after"]
        let currentKeys = legacyKeys.union(["operation"])
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys) == ["summary", "edits"], let edits = object["edits"] as? [[String: Any]],
              edits.allSatisfy({ edit in
                  let keys = Set(edit.keys)
                  return keys == currentKeys || (!requireOperation && keys == legacyKeys)
              }),
              let prediction = try? JSONDecoder().decode(WordPrediction.self, from: data) else {
            throw WordProposalError.structure
        }
        try prediction.validate(for: baseline)
        return prediction
    }
}

public struct WordAPIPredictor {
    private enum Provider { case api(StructuredModelClient), cli(URL) }
    private let provider: Provider
    public init(executable: URL) { provider = .cli(executable) }
    public init(settings: APISettings, session: URLSession = .shared) {
        provider = .api(StructuredModelClient(settings: settings, session: session))
    }
    public func predict(_ context: WordContext, document: URL, run: PredictionRun = PredictionRun(),
                        beforeRetry: () throws -> Void = {}) throws -> WordPrediction {
        let state = context.current
        guard state.belongs(to: document) else { throw WordPredictionDocumentMismatch() }
        if state.protection != "no document protection" {
            return WordPrediction(summary: "Word 文档已受保护，解除保护后会继续预测。", edits: [])
        }
        if state.trackRevisions {
            return WordPrediction(summary: "Word 文档已启用修订，关闭修订后会继续预测。", edits: [])
        }
        guard state.paragraphs.contains(where: { $0.readOnly != true }) else {
            return WordPrediction(summary: "当前页没有可直接修改的正文。移到可编辑的段落后会继续预测。", edits: [])
        }

        let schema = ResourcesBundle.value.url(forResource: "word-schema", withExtension: "json")!
        let instructions = ResourcesBundle.value.url(forResource: "word-predict", withExtension: "txt")!
        let prompt = try String(contentsOf: instructions, encoding: .utf8)
        let text = String(decoding: try JSONEncoder().encode(context), as: UTF8.self)
        func request(_ instructions: String) throws -> WordPrediction {
            let output: Data
            switch provider {
            case .api(let client):
                output = try client.complete(instructions: instructions, text: text, schemaData: Data(contentsOf: schema), name: "word_prediction", run: run)
            case .cli(let executable):
                output = try StructuredCLI.complete(executable: executable, request: instructions + "\n" + text, schema: schema, run: run)
            }
            let prediction = try WordPrediction.read(output, for: state, requireOperation: true)
            guard context.allowImages || prediction.edits.first?.operation != .insertImageAfter else {
                throw WordProposalError.image
            }
            return prediction
        }
        do { return try request(prompt) }
        catch let error as WordProposalError {
            try beforeRetry()
            let correction = "\n上次建议未通过 Word 校验：" + error.rawValue + " 请根据所给页面重新生成一项有效修改；如果没有合适的修改，返回空 edits。"
            do { return try request(prompt + correction) }
            catch is WordProposalError {
                return WordPrediction(summary: "跳过了无法应用的 Word 建议。编辑当前页或翻页后会继续预测，也可重新生成。", edits: [])
            }
        }
    }
}

public struct WordPredictionDocumentMismatch: LocalizedError {
    public var errorDescription: String? { "当前 Word 文档已切换，请重新选择文档。" }
}
