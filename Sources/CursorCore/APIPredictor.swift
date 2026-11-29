import Foundation

public struct APISettings: Sendable, Encodable {
    public let model: String
    public static let openAIBase = "https://api.openai.com/v1"
    public let baseURL: String
    let key: String
    public static func accepts(baseURL: String) -> Bool {
        if baseURL == openAIBase { return true }
        guard let url = URLComponents(string: baseURL), let host = url.host,
              url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil, url.path == "/compatible-mode/v1" else { return false }
        return host.hasSuffix(".maas.aliyuncs.com") || host == "dashscope.aliyuncs.com" || host == "dashscope-intl.aliyuncs.com"
    }
    public func selecting(model: String) -> APISettings {
        APISettings(model: model, key: key, baseURL: baseURL)
    }

    public init(model: String, key: String, baseURL: String = APISettings.openAIBase) {
        self.baseURL = baseURL
        self.model = model
        self.key = key
    }
}

public struct APIPredictor {
    private let client: StructuredModelClient
    public init(settings: APISettings, session: URLSession = .shared) {
        client = StructuredModelClient(settings: settings, session: session)
    }

    public func predict(_ context: EditContext, images: [ReferenceImage] = [], currentPage: Data? = nil,
                        run: PredictionRun = PredictionRun()) throws -> Prediction {
        let data = try client.complete(instructions: PredictionInput.instructions(),
            text: PredictionInput.context(context, images: images, hasPage: currentPage != nil),
            schemaData: Data(contentsOf: PredictionInput.schema), name: "slide_prediction",
            images: [currentPage].compactMap({ $0 }) + images.map(\.thumbnail), run: run)
        return try Prediction.read(data, for: context.current, images: images)
    }
}
