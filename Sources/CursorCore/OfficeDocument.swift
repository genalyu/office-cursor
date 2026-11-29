import Foundation

/// Host identity is part of document scope: a Word range is never a slide target.
public enum OfficeHost: String, Codable, CaseIterable, Sendable {
    case powerPoint, word
    public var bundleIdentifier: String {
        switch self {
        case .powerPoint: return "com.microsoft.Powerpoint"
        case .word: return "com.microsoft.Word"
        }
    }
    public var displayName: String { self == .powerPoint ? "PowerPoint" : "Word" }
    public var fileExtension: String { self == .powerPoint ? "pptx" : "docx" }
    public init?(bundleIdentifier: String?) {
        guard let bundleIdentifier, let match = Self.allCases.first(where: {
            $0.bundleIdentifier.caseInsensitiveCompare(bundleIdentifier) == .orderedSame
        }) else { return nil }
        self = match
    }
    public init?(documentURL: URL) {
        guard documentURL.isFileURL, documentURL.host == nil || documentURL.host == "" || documentURL.host == "localhost" else { return nil }
        switch documentURL.pathExtension.lowercased() {
        case "pptx": self = .powerPoint
        case "docx": self = .word
        default: return nil
        }
    }
}

public struct OfficeDocument: Equatable, Sendable {
    public let host: OfficeHost
    public let url: URL
    public init?(url: URL) {
        guard let host = OfficeHost(documentURL: url) else { return nil }
        self.host = host
        self.url = url.resolvingSymlinksInPath().standardizedFileURL
    }
}
