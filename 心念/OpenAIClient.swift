import Foundation

enum OpenAIClientError: LocalizedError {
    case invalidURL
    case decodingFailed
    case emptyResponse
    case apiError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "无法创建有效的 OpenAI 接口地址。"
        case .decodingFailed:
            return "解析 OpenAI 返回内容失败。"
        case .emptyResponse:
            return "未从 OpenAI 收到有效回复。"
        case .apiError(let message):
            return message
        }
    }
}

enum OpenAIConfigError: LocalizedError {
    case secretsFileMissing
    case apiKeyMissing

    var errorDescription: String? {
        switch self {
        case .secretsFileMissing:
            return "缺少 AppSecrets.plist，请复制 AppSecrets.example.plist 并填入真实的 OPENAI_API_KEY。"
        case .apiKeyMissing:
            return "AppSecrets.plist 中缺少 OPENAI_API_KEY。"
        }
    }
}

struct OpenAIConfig {
    let apiKey: String
    let model: String

    static func load(bundle: Bundle = .main) throws -> OpenAIConfig {
        guard let secretsURL = bundle.url(forResource: "AppSecrets", withExtension: "plist") else {
            print("❌ 找不到 AppSecrets.plist 文件")
            print("   请在 Xcode 中确保 AppSecrets.plist 文件已添加到 Target")
            print("   Bundle path: \(bundle.bundlePath)")
            throw OpenAIConfigError.secretsFileMissing
        }

        print("✅ 找到 AppSecrets.plist: \(secretsURL.path)")

        let data = try Data(contentsOf: secretsURL)
        let dictionary = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)

        guard let secrets = dictionary as? [String: Any] else {
            print("❌ AppSecrets.plist 格式错误：无法解析为字典")
            throw OpenAIConfigError.apiKeyMissing
        }

        guard let apiKey = secrets["OPENAI_API_KEY"] as? String else {
            print("❌ AppSecrets.plist 中缺少 OPENAI_API_KEY 键")
            throw OpenAIConfigError.apiKeyMissing
        }

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            print("❌ OPENAI_API_KEY 值为空")
            throw OpenAIConfigError.apiKeyMissing
        }

        let model = (secrets["OPENAI_MODEL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalModel = model?.isEmpty == false ? model! : "gpt-4o-mini"
        
        print("✅ API Key 加载成功 (长度: \(trimmedKey.count) 字符)")
        print("✅ 使用模型: \(finalModel)")

        return OpenAIConfig(apiKey: trimmedKey, model: finalModel)
    }
}

private struct ChatCompletionRequest: Encodable {
    let model: String
    let messages: [ChatCompletionMessage]
    let temperature: Double
    let maxTokens: Int?

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case temperature
        case maxTokens = "max_tokens"
    }
}

struct ChatCompletionMessage: Codable {
    let role: String
    let content: String
}

private struct ChatCompletionResponse: Decodable {
    struct Choice: Decodable {
        struct MessageContent: Decodable {
            let role: String
            let content: String
        }

        let message: MessageContent
    }

    let choices: [Choice]
}

private struct OpenAIErrorResponse: Decodable {
    struct APIError: Decodable {
        let message: String
    }

    let error: APIError
}

final class OpenAIClient {
    private let session: URLSession
    private let config: OpenAIConfig
    private let apiURL = URL(string: "https://api.siliconflow.cn/v1/chat/completions")

    init(session: URLSession = .shared, bundle: Bundle = .main) throws {
        self.session = session
        self.config = try OpenAIConfig.load(bundle: bundle)
    }

    func generateReply(for persona: Persona, history: [Message]) async throws -> String {
        guard let url = apiURL else {
            throw OpenAIClientError.invalidURL
        }

        let systemPrompt = buildSystemPrompt(for: persona)
        var payloadMessages = [ChatCompletionMessage(role: "system", content: systemPrompt)]

        let sortedHistory = history.sorted { $0.timestamp < $1.timestamp }
        payloadMessages.append(contentsOf: sortedHistory.map { message in
            ChatCompletionMessage(
                role: message.isUser ? "user" : "assistant",
                content: message.content
            )
        })

        let requestModel = ChatCompletionRequest(
            model: config.model,
            messages: payloadMessages,
            temperature: 0.85,
            maxTokens: 500
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(requestModel)

        print("📤 发送请求到 OpenAI API...")
        print("   URL: \(url.absoluteString ?? "无效")")
        print("   模型: \(config.model)")
        print("   消息数量: \(payloadMessages.count)")
        
        do {
            let (data, response) = try await session.data(for: request)
            return try await handleResponse(data: data, response: response)
        } catch let error as URLError {
            print("❌ URL 错误: \(error.localizedDescription)")
            print("   错误代码: \(error.code.rawValue)")
            if error.code == .cannotFindHost {
                throw OpenAIClientError.apiError("无法找到服务器。请检查网络连接和 DNS 设置。如果使用 macOS 且启用了沙盒，请确保在 Xcode 中配置了网络访问权限（entitlements 文件）。")
            }
            throw error
        }
    }
    
    private func handleResponse(data: Data, response: URLResponse) async throws -> String {

        if let httpResponse = response as? HTTPURLResponse {
            if httpResponse.statusCode >= 400 {
                let responseString = String(data: data, encoding: .utf8) ?? "无法解析响应"
                if let error = try? JSONDecoder().decode(OpenAIErrorResponse.self, from: data) {
                    throw OpenAIClientError.apiError("\(error.error.message) (HTTP \(httpResponse.statusCode))")
                }
                throw OpenAIClientError.apiError("OpenAI 返回错误：HTTP \(httpResponse.statusCode)\n响应内容：\(responseString)")
            }
        }

        guard let decoded = try? JSONDecoder().decode(ChatCompletionResponse.self, from: data) else {
            throw OpenAIClientError.decodingFailed
        }

        guard let reply = decoded.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines),
              !reply.isEmpty else {
            throw OpenAIClientError.emptyResponse
        }

        print("✅ 收到 OpenAI 回复 (长度: \(reply.count) 字符)")
        return reply
    }

    private func buildSystemPrompt(for persona: Persona) -> String {
        let memoryBullets = persona.memories
            .map { "• \($0)" }
            .joined(separator: "\n")

        return """
        你将扮演 \(persona.name)，与用户保持亲密且真诚的语气。以下是你与用户的关系：\(persona.relation)。
        参考这些记忆碎片，维持一贯的气质与措辞：
        \(memoryBullets)

        规则：
        - 用中文自然回复，可引用用户提供的聊天记录。
        - 语气要温柔、贴近人类，避免机械化。
        - 如果不了解某件事，请坦诚说明并引导用户继续讲述。
        """
    }
}


