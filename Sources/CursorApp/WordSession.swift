import Foundation
import CursorCore
import MacIntegration

/// Owned by the UI thread. A cancelled read or model reply can never publish a preview.
final class WordSession {
    enum Event {
        case phase(SessionPhase, String)
        case preview(String, WordParagraph, WordTextEdit, String, WordPicture?)
        case documentChanged(String)
        case accepted(String)
        case finishedWrite
    }

    private let notify: (Event) -> Void
    private var token = UUID()
    private var run: PredictionRun?
    private var pending: (WordSnapshot, WordPrediction, WordPicture?)?
    private var baseline: WordSnapshot?
    private var checking = false
    private var model: WordAPIPredictor?
    private var document: URL?
    private var instruction = ""
    private var dismissed: [String] = []
    private(set) var writing = false
    private(set) var active = false
    private var stopAfterWrite = false

    init(notify: @escaping (Event) -> Void) { self.notify = notify }

    func stop() {
        if writing { stopAfterWrite = true; return }
        token = UUID()
        run?.cancel()
        run = nil
        pending = nil
        baseline = nil
        checking = false
        model = nil
        dismissed = []
        active = false
        notify(.phase(.paused, "已暂停"))
    }

    func start(_ model: WordAPIPredictor, document: URL, instruction: String) {
        guard !writing else { return }
        stop()
        self.document = document
        self.model = model
        self.instruction = instruction
        generate(expected: nil)
    }

    private func generate(expected: WordSnapshot?) {
        guard let model, let document else { return }
        let generation = UUID(), run = PredictionRun()
        token = generation
        baseline = nil
        checking = false
        pending = nil
        self.run = run
        active = true
        let instruction = instruction, dismissed = dismissed
        notify(.phase(.read, "正在读取 Word 当前页…"))
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () throws -> (WordSnapshot, WordPrediction, WordPicture?) in
                guard let state = try WordBridge.capture(in: document) else { throw Failure.openDocument }
                guard state.belongs(to: document) else { throw WordDocumentChanged() }
                if let expected, expected != state { throw Failure.changed }
                DispatchQueue.main.async {
                    if self.token == generation {
                        let label = state.pageNumber.map { "第 " + String($0) + " 页" } ?? "当前页"
                        self.notify(.phase(.predict, "正在为" + label + "生成建议…"))
                    }
                }
                func predict(previousQuery: String? = nil, allowImages: Bool = true) throws -> WordPrediction {
                    let context = WordContext(current: state, instruction: instruction, recentlyDismissed: dismissed,
                                              unsuccessfulImageQuery: previousQuery, allowImages: allowImages)
                    return try model.predict(context, document: document, run: run) {
                        guard try WordBridge.capture(in: document) == state else { throw Failure.changed }
                    }
                }
                func search(_ query: String) throws -> WordPicture {
                    guard try WordBridge.capture(in: document) == state else { throw Failure.changed }
                    DispatchQueue.main.async {
                        if self.token == generation { self.notify(.phase(.search, "正在搜索公共图片 · " + query)) }
                    }
                    let image = try WordPicture.search(query: query, run: run)
                    if instruction.isEmpty, state.visuals?.contains(where: {
                        $0.description.contains(image.metadata.sourceURL.absoluteString)
                    }) == true { throw WordPicture.SearchFailure.noResults }
                    return image
                }
                var prediction = try predict()
                var picture: WordPicture?
                if let edit = prediction.edits.first, edit.operation == .insertImageAfter {
                    do {
                        do { picture = try search(edit.after) }
                        catch WordPicture.SearchFailure.noResults {
                            guard try WordBridge.capture(in: document) == state else { throw Failure.changed }
                            DispatchQueue.main.async {
                                if self.token == generation { self.notify(.phase(.predict, "未找到合适图片，正在重新判断配图…")) }
                            }
                            let refined = try predict(previousQuery: edit.after)
                            if let retry = refined.edits.first, retry.operation == .insertImageAfter {
                                guard retry.paragraphStart == edit.paragraphStart,
                                      retry.after.localizedCaseInsensitiveCompare(edit.after) != .orderedSame else {
                                    throw WordPicture.SearchFailure.noResults
                                }
                                picture = try search(retry.after)
                            }
                            prediction = refined
                        }
                    } catch {
                        guard instruction.isEmpty, !(error is CancellationError) else { throw error }
                        guard try WordBridge.capture(in: document) == state else { throw Failure.changed }
                        // A failed optional image lookup should not end automatic editing.
                        DispatchQueue.main.async {
                            if self.token == generation { self.notify(.phase(.predict, "正在检查本页文字和格式…")) }
                        }
                        prediction = try predict(allowImages: false)
                    }
                }
                guard try WordBridge.capture(in: document) == state else { throw Failure.changed }
                return (state, prediction, picture)
            }
            DispatchQueue.main.async {
                guard self.token == generation else { return }
                self.run = nil
                switch result {
                case .success(let (state, prediction, picture)):
                    self.baseline = state
                    if let edit = prediction.edits.first, let paragraph = state.paragraphs.first(where: { $0.start == edit.paragraphStart }) {
                        self.pending = (state, prediction, picture)
                        self.notify(.preview(URL(fileURLWithPath: state.document).lastPathComponent, paragraph, edit, prediction.summary, picture))
                    } else {
                        self.notify(.phase(.ready, prediction.summary))
                    }
                case .failure(let error):
                    self.finish(with: error)
                }
            }
        }
    }

    /// Refresh after input settles, when focus returns, or during a background page check.
    /// Reading an unchanged snapshot never asks the model again.
    var canRecheck: Bool { active && !writing && run == nil }

    func recheck(whileCurrent: @escaping () -> Bool, completion: @escaping (Bool) -> Void) {
        guard active, !writing, run == nil, !checking, let document else { completion(false); return }
        guard let baseline else { generate(expected: nil); completion(false); return }
        let generation = token
        checking = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try WordBridge.capture(in: document) }
            DispatchQueue.main.async {
                guard self.token == generation else { completion(false); return }
                self.checking = false
                guard self.active, !self.writing, whileCurrent() else { completion(false); return }
                switch result {
                case .success(let current?) where current == baseline:
                    completion(true)
                case .success(.some):
                    self.instruction = ""
                    self.dismissed = []
                    self.generate(expected: nil)
                    completion(false)
                case .success(nil):
                    self.finish(with: Failure.openDocument)
                    completion(false)
                case .failure(let error):
                    self.finish(with: error)
                    completion(false)
                }
            }
        }
    }

    func dismiss() {
        guard let (state, prediction, _) = pending else { return }
        pending = nil
        dismissed = Array((dismissed + [prediction.summary]).suffix(8))
        generate(expected: state)
    }

    func accept() {
        guard let (state, prediction, picture) = pending, !writing else { return }
        pending = nil
        writing = true
        notify(.phase(.apply, "正在写入 Word…"))
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result {
                try withExtendedLifetime(picture) {
                    try WordBridge.apply(prediction, to: state, image: picture?.fragment)
                }
            }
            DispatchQueue.main.async {
                self.writing = false
                let shouldStop = self.stopAfterWrite
                self.stopAfterWrite = false
                if case .success = result { self.notify(.accepted(self.instruction)) }
                self.notify(.finishedWrite)
                if shouldStop { self.stop(); return }
                switch result {
                case .success(let updated):
                    self.instruction = ""
                    self.dismissed = []
                    self.generate(expected: updated)
                case .failure(let error):
                    self.finish(with: error)
                }
            }
        }
    }

    private func finish(with error: Error) {
        baseline = nil
        pending = nil
        if (error as? Failure) == .changed || error is WordStaleSelection {
            instruction = ""
            dismissed = []
            notify(.phase(.ready, "正文或选区已变化，继续为当前页预测。"))
            return
        }
        active = false
        if error is WordDocumentChanged || (error as? Failure) == .openDocument {
            notify(.documentChanged(error.localizedDescription))
        } else {
            notify(.phase(.failed, error.localizedDescription))
        }
    }

    private enum Failure: LocalizedError {
        case openDocument, changed
        var errorDescription: String? {
            switch self {
            case .openDocument: return "请在 Word 中打开本地 DOCX，并将光标放在正文中。"
            case .changed: return "文稿或选区已变化，请在当前页重新生成。"
            }
        }
    }
}
