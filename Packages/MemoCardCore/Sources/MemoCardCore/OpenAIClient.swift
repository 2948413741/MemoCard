import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Configuration for a user-supplied OpenAI-compatible API endpoint.
/// API keys are passed transiently at call time from Keychain and never stored in source or backups.
public struct OpenAIConfig: Equatable, Sendable {
    public let baseURL: String
    public let model: String
    public let apiKey: String

    public init(baseURL: String, model: String, apiKey: String) {
        self.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var chatCompletionsURL: URL? {
        var trimmed = baseURL
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasSuffix("/chat/completions") {
            return URL(string: trimmed)
        }
        if trimmed.hasSuffix("/v1") {
            return URL(string: "\(trimmed)/chat/completions")
        }
        return URL(string: "\(trimmed)/v1/chat/completions")
    }
}

public enum OpenAIClientError: LocalizedError, Equatable, Sendable {
    case invalidEndpoint
    case missingAPIKey
    case missingModel
    case emptyInput
    case httpError(statusCode: Int, message: String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "API Base URL 无效，请检查设置中的地址格式（例如 https://api.openai.com/v1）。"
        case .missingAPIKey:
            return "尚未配置 API Key，请先在设置中填写并保存到本机 Keychain。"
        case .missingModel:
            return "尚未配置模型名称（例如 gpt-4o-mini）。"
        case .emptyInput:
            return "当前卡片没有可供 AI 处理的文本或图片内容。"
        case .httpError(let statusCode, let message):
            return "API 请求失败（HTTP \(statusCode)）：\(message)"
        case .invalidResponse:
            return "未能解析 API 返回的内容，请确认模型兼容 OpenAI Chat Completions 格式。"
        }
    }
}

/// Result of AI summarization & optional self-test answer extraction.
public struct AISummaryResult: Equatable, Sendable {
    public let keyPointsMarkdown: String
    public let selfTestAnswerMarkdown: String?

    public init(keyPointsMarkdown: String, selfTestAnswerMarkdown: String?) {
        self.keyPointsMarkdown = keyPointsMarkdown
        self.selfTestAnswerMarkdown = selfTestAnswerMarkdown
    }
}

/// Lightweight OpenAI-compatible client for multimodal OCR-to-Markdown and study card summarization.
public struct OpenAIClient: Sendable {
    public init() {}

    /// Builds a Chat Completions URLRequest with optional base64 JPEG/PNG images for Vision OCR or summarization.
    public func buildChatRequest(
        config: OpenAIConfig,
        systemPrompt: String,
        userText: String,
        imageDataList: [Data] = []
    ) throws -> URLRequest {
        guard let url = config.chatCompletionsURL else {
            throw OpenAIClientError.invalidEndpoint
        }
        guard !config.apiKey.isEmpty else {
            throw OpenAIClientError.missingAPIKey
        }
        guard !config.model.isEmpty else {
            throw OpenAIClientError.missingModel
        }

        var contentParts: [[String: Any]] = [
            ["type": "text", "text": userText]
        ]

        for imageData in imageDataList {
            let base64 = imageData.base64EncodedString()
            let mime = imageData.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? "image/png" : "image/jpeg"
            contentParts.append([
                "type": "image_url",
                "image_url": [
                    "url": "data:\(mime);base64,\(base64)"
                ]
            ])
        }

        let userContent: Any = imageDataList.isEmpty ? userText : contentParts
        let payload: [String: Any] = [
            "model": config.model,
            "temperature": 0.2,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userContent]
            ]
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return request
    }

    /// Parses standard OpenAI Chat Completions JSON response into assistant text.
    public func parseAssistantContent(from data: Data) throws -> String {
        guard
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = root["choices"] as? [[String: Any]],
            let first = choices.first,
            let message = first["message"] as? [String: Any]
        else {
            throw OpenAIClientError.invalidResponse
        }

        if let text = message["content"] as? String {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let parts = message["content"] as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
            if !joined.isEmpty {
                return joined.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        throw OpenAIClientError.invalidResponse
    }

    /// Converts card images and/or handwritten canvas snapshot into clean Markdown + LaTeX.
    public func ocrToMarkdown(config: OpenAIConfig, imageDataList: [Data]) async throws -> String {
        guard !imageDataList.isEmpty else {
            throw OpenAIClientError.emptyInput
        }
        let systemPrompt = """
        你是一名精准的学术与笔记 OCR 助手。请将用户提供的图片或手写便签准确识别为结构清晰的 Markdown：
        1. 数学公式请统一使用 LaTeX：行内公式用 $...$，独立公式用 $$...$$。
        2. 代码片段使用带语言标识的围栏代码块 ```lang。
        3. 保留原有的条理、列表与重点，不要编造图片中不存在的内容，不要输出多余寒暄。
        """
        let userText = "请识别以下图片/手写内容，并输出可直接用于复习卡片的 Markdown 文本。"
        let request = try buildChatRequest(
            config: config,
            systemPrompt: systemPrompt,
            userText: userText,
            imageDataList: imageDataList
        )
        return try await execute(request: request)
    }

    /// Summarizes card content into concise review bullets and an optional self-test answer block.
    public func summarizeForReview(
        config: OpenAIConfig,
        title: String,
        markdown: String,
        imageDataList: [Data] = []
    ) async throws -> AISummaryResult {
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !imageDataList.isEmpty else {
            throw OpenAIClientError.emptyInput
        }
        let systemPrompt = """
        你是一名高效学习与复习卡片专家。请基于用户的复习卡片内容，提炼结构化的复习要点，并生成一份精炼的自测参考答案。
        请严格使用以下分隔符格式输出（保留 Markdown 与 LaTeX 公式）：
        ===KEY_POINTS===
        （3-6 条精炼复习要点）
        ===SELF_TEST_ANSWER===
        （适合遮罩自测的核心结论或解题关键步骤）
        """
        let userText = """
        卡片标题：\(title.isEmpty ? "未命名卡片" : title)
        现有笔记：
        \(trimmed.isEmpty ? "（请结合附带图片/手写内容分析）" : trimmed)
        """
        let request = try buildChatRequest(
            config: config,
            systemPrompt: systemPrompt,
            userText: userText,
            imageDataList: imageDataList
        )
        let raw = try await execute(request: request)
        return Self.parseSummaryResult(raw)
    }

    /// Lightweight connectivity check against the user's configured model.
    public func testConnection(config: OpenAIConfig) async throws -> String {
        let request = try buildChatRequest(
            config: config,
            systemPrompt: "Reply concisely.",
            userText: "Respond with OK."
        )
        return try await execute(request: request)
    }

    public static func parseSummaryResult(_ raw: String) -> AISummaryResult {
        let kpMarker = "===KEY_POINTS==="
        let ansMarker = "===SELF_TEST_ANSWER==="
        if let ansRange = raw.range(of: ansMarker) {
            let beforeAns = String(raw[..<ansRange.lowerBound])
                .replacingOccurrences(of: kpMarker, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let answer = String(raw[ansRange.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return AISummaryResult(
                keyPointsMarkdown: beforeAns.isEmpty ? raw : beforeAns,
                selfTestAnswerMarkdown: answer.isEmpty ? nil : answer
            )
        }
        let cleaned = raw
            .replacingOccurrences(of: kpMarker, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return AISummaryResult(keyPointsMarkdown: cleaned, selfTestAnswerMarkdown: nil)
    }

    private func execute(request: URLRequest) async throws -> String {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OpenAIClientError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw OpenAIClientError.httpError(
                statusCode: http.statusCode,
                message: String(body.prefix(300))
            )
        }
        return try parseAssistantContent(from: data)
    }
}
