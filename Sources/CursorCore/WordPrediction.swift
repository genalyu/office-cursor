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

public struct WordPrediction: Codable, Equatable, Sendable {
    public let summary: String
    public let edits: [WordTextEdit]

    public func validate(for baseline: WordSnapshot) throws {
        guard baseline.protection == "no document protection", !baseline.trackRevisions,
              !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              summary.count <= 500, edits.count <= 1 else { throw PredictionError.invalidSuggestion }
        let targets = Dictionary(grouping: baseline.paragraphs, by: \.start)
        for edit in edits {
            guard let candidates = targets[edit.paragraphStart], candidates.count == 1,
                  let paragraph = candidates.first, paragraph.readOnly != true,
                  (paragraph.partial == true ? edit.operation == .replaceText : paragraph.text.hasSuffix("\r")),
                  !edit.after.unicodeScalars.contains(where: {
                      ($0.value < 32 && $0.value != 9) || $0.value == 0x85 || $0.value == 0x2028 || $0.value == 0x2029
                  }), edit.after.utf16.count <= 12000 else { throw PredictionError.invalidSuggestion }
            if edit.operation != .setAlignment && edit.operation != .setHeadingLevel && paragraph.editableText != edit.before {
                throw PredictionError.invalidSuggestion
            }
            switch edit.operation {
            case .setHeadingLevel:
                guard let style = paragraph.style, !style.isEmpty,
                      let current = paragraph.outlineLevel, (0...9).contains(current),
                      edit.before == String(current), let level = edit.headingLevel, level != current else {
                    throw PredictionError.invalidSuggestion
                }
            case .insertImageAfter:
                guard !edit.after.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, edit.after.count <= 160,
                      !edit.after.contains("\t") else { throw PredictionError.invalidSuggestion }
            case .setAlignment:
                guard let current = paragraph.alignment, current.rawValue == edit.before,
                      let target = WordAlignment(rawValue: edit.after), target != current else {
                    throw PredictionError.invalidSuggestion
                }
            case .replaceText:
                guard edit.before != edit.after else { throw PredictionError.invalidSuggestion }
            case .insertBefore, .insertAfter:
                guard !edit.after.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw PredictionError.invalidSuggestion }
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
            throw PredictionError.invalidResponse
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
    public func predict(_ context: WordContext, document: URL, run: PredictionRun = PredictionRun()) throws -> WordPrediction {
        guard context.current.belongs(to: document), context.current.protection == "no document protection", !context.current.trackRevisions,
              !context.current.paragraphs.isEmpty else {
            throw PredictionError.invalidSuggestion
        }
        let schema = ResourcesBundle.value.url(forResource: "word-schema", withExtension: "json")!
        let instructions = ResourcesBundle.value.url(forResource: "word-predict", withExtension: "txt")!
        let prompt = try String(contentsOf: instructions, encoding: .utf8)
        let text = String(decoding: try JSONEncoder().encode(context), as: UTF8.self)
        let output: Data
        switch provider {
        case .api(let client):
            output = try client.complete(instructions: prompt, text: text, schemaData: Data(contentsOf: schema), name: "word_prediction", run: run)
        case .cli(let executable):
            output = try StructuredCLI.complete(executable: executable, request: prompt + "\n" + text, schema: schema, run: run)
        }
        let prediction = try WordPrediction.read(output, for: context.current, requireOperation: true)
        guard context.allowImages || prediction.edits.first?.operation != .insertImageAfter else {
            throw PredictionError.invalidSuggestion
        }
        return prediction
    }
}
