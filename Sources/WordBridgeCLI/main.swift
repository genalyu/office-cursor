import Foundation
import CursorCore
import MacIntegration

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    let snapshot: WordSnapshot?
    if arguments.count == 3, arguments[0] == "apply" {
        let baseline = try JSONDecoder().decode(WordSnapshot.self, from: Data(contentsOf: URL(fileURLWithPath: arguments[1])))
        let prediction = try WordPrediction.read(Data(contentsOf: URL(fileURLWithPath: arguments[2])), for: baseline)
        snapshot = try WordBridge.apply(prediction, to: baseline)
    } else if arguments.count == 2, arguments[0] == "capture" {
        snapshot = try WordBridge.capture(in: URL(fileURLWithPath: arguments[1]))
    } else if arguments.isEmpty { snapshot = try WordBridge.capture() }
    else { throw NSError(domain: "OfficeCursor.CLI", code: 2, userInfo: [NSLocalizedDescriptionKey: "Usage: word-inspect [capture document.docx | apply baseline.json proposal.json]"]) }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    FileHandle.standardOutput.write(try encoder.encode(snapshot))
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
