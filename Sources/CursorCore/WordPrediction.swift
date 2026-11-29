import Foundation

public struct WordTextEdit: Codable, Equatable, Sendable {
    public let paragraphStart: Int
    public let before, after: String
}

public struct WordPrediction: Codable, Equatable, Sendable {
    public let summary: String
    public let edits: [WordTextEdit]

    public func validate(for baseline: WordSnapshot) throws {
        guard baseline.protection == "no document protection", !baseline.trackRevisions,
              !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              summary.count <= 500, edits.count <= 1 else { throw PredictionError.invalidSuggestion }
        let targets = Dictionary(grouping: baseline.paragraphs, by: \.start)
        var seen = Set<Int>()
        for edit in edits {
            guard seen.insert(edit.paragraphStart).inserted,
                  let candidates = targets[edit.paragraphStart], candidates.count == 1,
                  let paragraph = candidates.first, paragraph.text.hasSuffix("\r"),
                  paragraph.text.dropLast() == edit.before,
                  !edit.after.unicodeScalars.contains(where: { [0, 7, 10, 13].contains($0.value) }),
                  edit.after.utf16.count <= 12000, edit.before != edit.after else { throw PredictionError.invalidSuggestion }
        }
    }

    public static func read(_ data: Data, for baseline: WordSnapshot) throws -> WordPrediction {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys) == ["summary", "edits"], let edits = object["edits"] as? [[String: Any]],
              edits.allSatisfy({ Set($0.keys) == ["paragraphStart", "before", "after"] }),
              let prediction = try? JSONDecoder().decode(WordPrediction.self, from: data) else {
            throw PredictionError.invalidResponse
        }
        try prediction.validate(for: baseline)
        return prediction
    }
}

public struct WordAPIPredictor {
    private let client: StructuredModelClient
    public init(settings: APISettings, session: URLSession = .shared) {
        client = StructuredModelClient(settings: settings, session: session)
    }
    public func predict(_ context: WordContext, run: PredictionRun = PredictionRun()) throws -> WordPrediction {
        guard context.current.protection == "no document protection", !context.current.trackRevisions,
              !context.current.paragraphs.isEmpty, context.current.paragraphs.count <= 8 else {
            throw PredictionError.invalidSuggestion
        }
        let schema = ResourcesBundle.value.url(forResource: "word-schema", withExtension: "json")!
        let instructions = ResourcesBundle.value.url(forResource: "word-predict", withExtension: "txt")!
        let output = try client.complete(instructions: String(contentsOf: instructions, encoding: .utf8),
            text: String(decoding: JSONEncoder().encode(context), as: UTF8.self),
            schemaData: Data(contentsOf: schema), name: "word_prediction", run: run)
        return try WordPrediction.read(output, for: context.current)
    }
}
