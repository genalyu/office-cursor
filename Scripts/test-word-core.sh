#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift build --target CursorCore
bin=$(swift build --show-bin-path)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
import CursorCore
let raw = #"{"document":"/private/never-send.docx","body":"PRIVATE_FULL_BODY","selectionStart":10,"selectionEnd":10,"paragraphs":[{"start":10,"end":20,"text":"We helps.\r","style":null}],"contextBefore":"Earlier paragraph.","contextAfter":"Later paragraph.","trackRevisions":false,"protection":"no document protection"}"#
let baseline = try JSONDecoder().decode(WordSnapshot.self, from: Data(raw.utf8))
precondition(baseline.belongs(to: URL(fileURLWithPath: "/private/never-send.docx")))
precondition(!baseline.belongs(to: URL(fileURLWithPath: "/different/never-send.docx")))
let context = WordContext(current: baseline, instruction: "Fix grammar", recentlyDismissed: ["Unnecessary title"])
let encoded = String(decoding: try JSONEncoder().encode(context), as: UTF8.self)
precondition(!encoded.contains("PRIVATE_FULL_BODY") && !encoded.contains("never-send") && !encoded.contains("Earlier paragraph") && encoded.contains("We helps."))
let valid = #"{"summary":"Fix grammar","edits":[{"paragraphStart":10,"before":"We helps.","after":"We help."}]}"#
let reply = valid.replacingOccurrences(of: #""paragraphStart":"#, with: #""operation":"replaceText","paragraphStart":"#)
let imageReply = reply.replacingOccurrences(of: "replaceText", with: "insertImageAfter").replacingOccurrences(of: "We help.", with: "Topaz Solar Farm")
let image = try WordPrediction.read(Data(imageReply.utf8), for: baseline, requireOperation: true)
precondition(image.edits.first?.operation == .insertImageAfter)
for query in ["", " ", String(repeating: "x", count: 161)] {
    do {
        _ = try WordPrediction.read(Data(imageReply.replacingOccurrences(of: "Topaz Solar Farm", with: query).utf8), for: baseline)
        fatalError("Accepted an empty or oversized image query")
    } catch {}
}
let prediction = try WordPrediction.read(Data(valid.utf8), for: baseline)
do {
    _ = try WordPrediction.read(Data(valid.utf8), for: baseline, requireOperation: true)
    fatalError("Accepted a model reply with no edit operation")
} catch { }
precondition(prediction.edits.count == 1)
for invalid in [valid.replacingOccurrences(of: "Start\":10", with: "Start\":11"),
                valid.replacingOccurrences(of: "We helps.", with: "Already changed"),
                valid.replacingOccurrences(of: "We help.", with: #"New\nparagraph"#),
                valid.replacingOccurrences(of: "We help.", with: #"New\r\nparagraph"#),
                valid.replacingOccurrences(of: "We help.", with: "We helps."),
                valid.replacingOccurrences(of: #""summary":"#, with: #""extra":true,"summary":"#)] {
    do { _ = try WordPrediction.read(Data(invalid.utf8), for: baseline); fatalError("Accepted invalid edit") }
    catch { }
}
for op in ["insertBefore", "insertAfter"] {
    let insertion = valid.replacingOccurrences(of: #""paragraphStart":"#, with: #""operation":""# + op + #"","paragraphStart":"#)
    let parsed = try WordPrediction.read(Data(insertion.utf8), for: baseline)
    precondition(parsed.edits[0].operation.rawValue == op)
    for invalid in [insertion.replacingOccurrences(of: op, with: "unknown"),
                    insertion.replacingOccurrences(of: "We help.", with: "  "),
                    insertion.replacingOccurrences(of: "We help.", with: #"Bad\u000bline"#),
                    insertion.replacingOccurrences(of: "We help.", with: #"Bad\u2029paragraph"#),
                    insertion.replacingOccurrences(of: "We helps.", with: "Changed anchor")] {
        do { _ = try WordPrediction.read(Data(invalid.utf8), for: baseline); fatalError("Accepted invalid insertion") } catch { }
    }
}
let alignedRaw = raw.replacingOccurrences(of: #""style":null"#, with: #""style":null,"alignment":"left""#)
let aligned = try JSONDecoder().decode(WordSnapshot.self, from: Data(alignedRaw.utf8))
let numbered = try JSONDecoder().decode(WordSnapshot.self, from: Data(raw.replacingOccurrences(of: #""style":null"#, with: #""style":"正文","outlineLevel":0"#).utf8))
let heading = #"{"summary":"Apply heading","edits":[{"operation":"setHeadingLevel","paragraphStart":10,"before":"0","after":"2"}]}"#
for level in 1...9 {
    let input = heading.replacingOccurrences(of: #""after":"2""#, with: "\"after\":\"" + String(level) + "\"")
    let applied = try WordPrediction.read(Data(input.utf8), for: numbered, requireOperation: true)
    precondition(applied.edits[0].headingLevel == level)
}
for invalid in ["0", "10", "-1", "+1", "01", "style heading1", ""] {
    let input = heading.replacingOccurrences(of: #""after":"2""#, with: "\"after\":\"" + invalid + "\"")
    do { _ = try WordPrediction.read(Data(input.utf8), for: numbered); fatalError("Invalid heading level") } catch {}
}
do { _ = try WordPrediction.read(Data(heading.utf8), for: baseline); fatalError("Missing heading baseline") } catch {}
let unknownStyle = try JSONDecoder().decode(WordSnapshot.self, from: Data(raw.replacingOccurrences(of: #""style":null"#, with: #""style":null,"outlineLevel":0"#).utf8))
do { _ = try WordPrediction.read(Data(heading.utf8), for: unknownStyle); fatalError("Missing style baseline") } catch {}
let fmt = #"{"summary":"Center","edits":[{"operation":"setAlignment","paragraphStart":10,"before":"left","after":"center"}]}"#
for target in ["center", "right", "justified", "distributed"] {
    let value = fmt.replacingOccurrences(of: "center", with: target)
    let accepted = try WordPrediction.read(Data(value.utf8), for: aligned, requireOperation: true)
    precondition(accepted.edits[0].operation == .setAlignment)
}
for invalid in [fmt.replacingOccurrences(of: "center", with: "left"),
                fmt.replacingOccurrences(of: "center", with: "random"),
                fmt.replacingOccurrences(of: "left", with: "right"),
                fmt.replacingOccurrences(of: "Start\":10", with: "Start\":11")] {
    do { _ = try WordPrediction.read(Data(invalid.utf8), for: aligned); fatalError("Accepted invalid alignment") } catch { }
}
do { _ = try WordPrediction.read(Data(fmt.utf8), for: baseline); fatalError("Unknown format baseline") } catch { }
precondition(prediction.edits[0].operation == .replaceText)
precondition(OfficeHost(documentURL: URL(fileURLWithPath: "/tmp/a.DOCX")) == .word)
precondition(OfficeHost(documentURL: URL(fileURLWithPath: "/tmp/a.pptx")) == .powerPoint)
precondition(OfficeHost(documentURL: URL(string: "https://example.com/a.docx")!) == nil)
precondition(OfficeHost(documentURL: URL(string: "file://remote/a.docx")!) == nil)
precondition(OfficeDocument(url: URL(fileURLWithPath: "/tmp/a.docx")) != OfficeDocument(url: URL(fileURLWithPath: "/tmp/a.pptx")))
final class Mock: URLProtocol {
    static var calls = 0
    static var replies: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.calls += 1
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 4096)
            while true { let count = stream.read(&bytes, maxLength: bytes.count); precondition(count >= 0); if count == 0 { break }; data.append(contentsOf: bytes.prefix(count)) }
        }
        let body = try! JSONSerialization.jsonObject(with: data) as! [String: Any]
        let text = String(decoding: data, as: UTF8.self)
        precondition(!text.contains("PRIVATE_FULL_BODY") && !text.contains("never-send"))
        precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-only")
        let chat = request.url!.path.hasSuffix("chat/completions")
        let output = Self.replies.isEmpty ? reply : Self.replies.removeFirst()
        let payload: [String: Any]
        if chat {
            precondition(body["reasoning_effort"] as? String == "low")
            precondition(body["messages"] != nil)
            payload = ["choices": [["finish_reason": "stop", "message": ["content": output]]]]
        } else {
            precondition(body["store"] as? Bool == false)
            let format = (body["text"] as! [String: Any])["format"] as! [String: Any]
            precondition(format["name"] as? String == "word_prediction")
            payload = ["status": "completed", "output": [["content": [["type": "output_text", "text": output]]]]]
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: payload))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
let config = URLSessionConfiguration.ephemeral
config.protocolClasses = [Mock.self]
let session = URLSession(configuration: config)
for endpoint in [APISettings.openAIBase, "https://dashscope.aliyuncs.com/compatible-mode/v1"] {
    let model = WordAPIPredictor(settings: APISettings(model: "qwen4-max", key: "test-only", baseURL: endpoint), session: session)
    let callsBeforeSwitch = Mock.calls
    do {
        _ = try model.predict(context, document: URL(fileURLWithPath: "/different/never-send.docx"))
        fatalError("Sent a different document's text")
    } catch is WordPredictionDocumentMismatch { }
    precondition(Mock.calls == callsBeforeSwitch)
    let proposed = try model.predict(context, document: URL(fileURLWithPath: baseline.document))
    precondition(proposed == prediction)
    let invalid = reply.replacingOccurrences(of: "We helps.", with: "Wrong anchor")
    let document = URL(fileURLWithPath: baseline.document)
    Mock.replies = [invalid, reply]
    var repairs = 0
    let repaired = try model.predict(context, document: document) { repairs += 1 }
    precondition(repaired == prediction && repairs == 1 && Mock.replies.isEmpty)
    Mock.replies = [invalid, invalid]
    let skipped = try model.predict(context, document: document) { repairs += 1 }
    precondition(skipped.edits.isEmpty && skipped.summary.contains("Word") && repairs == 2 && Mock.replies.isEmpty)
    enum Stale: Error { case changed }
    Mock.replies = [invalid]
    let staleCalls = Mock.calls
    do {
        _ = try model.predict(context, document: document) { throw Stale.changed }
        fatalError("Retried after a page change")
    } catch Stale.changed {}
    precondition(Mock.calls == staleCalls + 1)
    let beforeUnsupported = Mock.calls
    for snapshot in [raw.replacingOccurrences(of: "no document protection", with: "read only"),
                     raw.replacingOccurrences(of: "false", with: "true"),
                     raw.replacingOccurrences(of: #""style":null"#, with: #""readOnly":true"#)] {
        let state = try JSONDecoder().decode(WordSnapshot.self, from: Data(snapshot.utf8))
        let idle = try model.predict(WordContext(current: state, instruction: ""), document: document)
        precondition(idle.edits.isEmpty && Mock.calls == beforeUnsupported)
    }
    let cancellation = PredictionRun(); cancellation.cancel()
    let before = Mock.calls
    do { _ = try model.predict(context, document: URL(fileURLWithPath: baseline.document), run: cancellation); fatalError("Started cancelled request") } catch { }
    precondition(Mock.calls == before)
}
print("Word context privacy, host scope, strict edit validation, shared provider transport and cancellation passed")
SWIFT
swiftc -I "$bin/Modules" "$tmp/main.swift" "$bin"/CursorCore.build/*.swift.o -o "$tmp/check"
"$tmp/check"
cat Sources/MacIntegration/Resources/word.js Scripts/test-word-bridge.js > "$tmp/bridge.cjs"
node "$tmp/bridge.cjs"
