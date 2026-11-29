import Foundation

public enum WordAlignment: String, Codable, Sendable {
    case left, center, right, justified, distributed
}

public struct WordParagraph: Codable, Equatable, Sendable {
    public let start, end: Int
    public let text: String
    public let style: String?
    public let alignment: WordAlignment?
    public let outlineLevel: Int?
}

/// Full body text stays local for freshness checks; only the bounded context is sent.
public struct WordSnapshot: Codable, Equatable, Sendable {
    public let document: String
    public func belongs(to target: URL) -> Bool {
        guard let identity = OfficeDocument(url: target), identity.host == .word else { return false }
        return OfficeDocument(url: URL(fileURLWithPath: document)) == identity
    }
    public let body: String
    public let selectionStart, selectionEnd: Int
    public let paragraphs: [WordParagraph]
    public let contextBefore, contextAfter: String
    public let trackRevisions: Bool
    public let protection: String
}

public struct WordContext: Encodable, Sendable {
    public let current: WordSnapshot
    public let instruction: String
    public let recentlyDismissed: [String]
    public let unsuccessfulImageQuery: String?
    public init(current: WordSnapshot, instruction: String, recentlyDismissed: [String] = [], unsuccessfulImageQuery: String? = nil) {
        self.unsuccessfulImageQuery = unsuccessfulImageQuery
        self.current = current
        self.instruction = instruction
        self.recentlyDismissed = Array(recentlyDismissed.suffix(8))
    }
    private enum CodingKeys: String, CodingKey {
        case paragraphs, contextBefore, contextAfter, instruction, recentlyDismissed, unsuccessfulImageQuery
    }
    public func encode(to encoder: Encoder) throws {
        var output = encoder.container(keyedBy: CodingKeys.self)
        try output.encode(current.paragraphs, forKey: .paragraphs)
        try output.encode(current.contextBefore, forKey: .contextBefore)
        try output.encode(current.contextAfter, forKey: .contextAfter)
        try output.encode(instruction, forKey: .instruction)
        try output.encodeIfPresent(unsuccessfulImageQuery, forKey: .unsuccessfulImageQuery)
        try output.encode(recentlyDismissed, forKey: .recentlyDismissed)
    }
}
