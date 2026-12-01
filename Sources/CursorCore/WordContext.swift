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
    public let partial, readOnly: Bool?
    public var editableText: String { text.hasSuffix("\r") ? String(text.dropLast()) : text }
}

public struct WordPageVisual: Codable, Equatable, Sendable {
    public let position: Int
    public let description: String
    public let label: String?
}

/// Full body text stays local for freshness checks. The model receives only page content.
public struct WordSnapshot: Codable, Equatable, Sendable {
    public let document: String
    public func belongs(to target: URL) -> Bool {
        guard let identity = OfficeDocument(url: target), identity.host == .word else { return false }
        return OfficeDocument(url: URL(fileURLWithPath: document)) == identity
    }
    public let body: String
    public let selectionStart, selectionEnd: Int
    public let paragraphs: [WordParagraph]
    public let pageStart, pageEnd, pageNumber: Int?
    public let visuals: [WordPageVisual]?
    public let annotations: [String]?
    public let trackRevisions: Bool
    public let protection: String
}

public struct WordContext: Encodable, Sendable {
    public let current: WordSnapshot
    public let instruction: String
    public let recentlyDismissed: [String]
    public let allowImages: Bool
    public let unsuccessfulImageQuery: String?
    public init(current: WordSnapshot, instruction: String, recentlyDismissed: [String] = [], unsuccessfulImageQuery: String? = nil, allowImages: Bool = true) {
        self.allowImages = allowImages
        self.unsuccessfulImageQuery = unsuccessfulImageQuery
        self.current = current
        self.instruction = instruction
        self.recentlyDismissed = Array(recentlyDismissed.suffix(8))
    }
    private enum CodingKeys: String, CodingKey {
        case paragraphs, pageNumber, selectionStart, selectionEnd, visuals, annotations, allowImages, instruction, recentlyDismissed, unsuccessfulImageQuery
    }
    public func encode(to encoder: Encoder) throws {
        var output = encoder.container(keyedBy: CodingKeys.self)
        try output.encodeIfPresent(current.pageNumber, forKey: .pageNumber)
        try output.encode(allowImages, forKey: .allowImages)
        try output.encode(current.paragraphs, forKey: .paragraphs)
        try output.encode(current.selectionStart, forKey: .selectionStart)
        try output.encode(min(current.selectionEnd, current.pageEnd ?? current.selectionEnd), forKey: .selectionEnd)
        try output.encode(current.annotations ?? [], forKey: .annotations)
        try output.encode(current.visuals ?? [], forKey: .visuals)
        try output.encode(instruction, forKey: .instruction)
        try output.encodeIfPresent(unsuccessfulImageQuery, forKey: .unsuccessfulImageQuery)
        try output.encode(recentlyDismissed, forKey: .recentlyDismissed)
    }
}
