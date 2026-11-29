import Foundation

private struct APIError: LocalizedError {
    let errorDescription: String?
    init(_ description: String) { errorDescription = description }
}

private struct ResponseEnvelope: Decodable {
    struct Output: Decodable {
        struct Content: Decodable { let type: String; let text: String? }
        let content: [Content]?
    }
    let status: String
    let output: [Output]
}

private final class ResponseResult: @unchecked Sendable {
    // The completion is the sole writer. The caller reads only after the semaphore signals.
    var value: Result<Data, Error>?
    let ready = DispatchSemaphore(value: 0)
}

public struct StructuredModelClient {
    private let settings: APISettings
    private let session: URLSession
    public init(settings: APISettings, session: URLSession = .shared) {
        self.settings = settings
        self.session = session
    }

    /// Shared structured API transport; document adapters own context and validation.
    public func complete(instructions: String, text: String, schemaData: Data, name: String,
                         images: [Data] = [], run: PredictionRun = PredictionRun()) throws -> Data {
        let chat = settings.baseURL != APISettings.openAIBase
        guard APISettings.accepts(baseURL: settings.baseURL), let url = URL(string: settings.baseURL + (chat ? "/chat/completions" : "/responses")) else { throw APIError("无效的 API 地址") }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer " + settings.key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var content = [["type": "input_text", "text": text]]
        for bytes in images {
            content.append(["type": "input_image", "image_url": "data:image/png;base64," + bytes.base64EncodedString()])
        }
        let schema = try JSONSerialization.jsonObject(with: schemaData)
        let format: [String: Any] = ["type": "json_schema", "name": name, "strict": true, "schema": schema]
        var body: [String: Any] = ["model": settings.model, "instructions": instructions,
                                   "input": [["role": "user", "content": content]], "text": ["format": format], "store": false]
        if chat {
            let instructions = try instructions + "\nReturn a single JSON object matching: " + String(decoding: JSONSerialization.data(withJSONObject: schema), as: UTF8.self)
            var parts: [[String: Any]] = [["type": "text", "text": text]]
            for item in content.dropFirst() {
                if let url = item["image_url"] { parts.append(["type": "image_url", "image_url": ["url": url]]) }
            }
            body = ["model": settings.model, "messages": [["role": "system", "content": instructions], ["role": "user", "content": parts]]]
            if settings.model == "qwen4-max" { body["reasoning_effort"] = "low" }
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let response = ResponseResult()
        let task = session.dataTask(with: request) { data, reply, error in
            defer { response.ready.signal() }
            response.value = Result {
                if let error { throw error }
                guard let http = reply as? HTTPURLResponse, let data else { throw APIError("模型服务没有返回响应") }
                switch http.statusCode {
                case 200..<300: return data
                case 401, 403: throw APIError("请检查 API 密钥和模型访问权限")
                case 429: throw APIError("模型服务达到速率或额度限制")
                default: throw APIError("模型服务返回 HTTP \(http.statusCode)，请检查模型名称或稍后再试")
                }
            }
        }
        try run.resume(task)
        response.ready.wait()
        guard let result = response.value else { throw PredictionError.missingResult }
        let responseData = try result.get()
        if chat {
            struct ChatReply: Decodable {
                struct Choice: Decodable {
                    struct Message: Decodable { let content: String }
                    let message: Message
                    let finish_reason: String
                }
                let choices: [Choice]
            }
            guard let choice = try JSONDecoder().decode(ChatReply.self, from: responseData).choices.first,
                  choice.finish_reason == "stop" else { throw PredictionError.missingResult }
            return Data(choice.message.content.utf8)
        }
        guard let envelope = try? JSONDecoder().decode(ResponseEnvelope.self, from: responseData) else {
            throw PredictionError.invalidResponse
        }
        guard envelope.status == "completed",
              let text = envelope.output.flatMap({ $0.content ?? [] }).first(where: { $0.type == "output_text" })?.text else {
            throw PredictionError.missingResult
        }
        return Data(text.utf8)
    }
}
