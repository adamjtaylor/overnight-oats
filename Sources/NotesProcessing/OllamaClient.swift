import Foundation
@preconcurrency import Ollama

/// Thin facade over `Ollama.Client` to keep call sites in our codebase narrow
/// and easy to mock in tests.
///
/// `Ollama.Client` is `@MainActor`-isolated upstream, so this facade is too.
/// Callers from any context simply `await` into it; URLSession itself does
/// network I/O off the main thread, so streaming does not stall the UI.
@MainActor
public final class OllamaClient {
    public let baseURL: URL
    private let underlying: Ollama.Client

    public init(baseURL: URL = URL(string: "http://127.0.0.1:11434")!) {
        self.baseURL = baseURL
        self.underlying = Ollama.Client(host: baseURL)
    }

    public enum OllamaClientError: Error, Sendable, CustomStringConvertible {
        case notRunning
        case modelNotPulled(String)
        case streamingFailed(String)

        public var description: String {
            switch self {
            case .notRunning:
                return "Ollama is not running. Start it with `ollama serve` or the menu-bar app."
            case .modelNotPulled(let name):
                return "Model '\(name)' is not pulled. Run `ollama pull \(name)`."
            case .streamingFailed(let detail):
                return "Streaming failed: \(detail)"
            }
        }
    }

    public struct Message: Sendable, Hashable {
        public enum Role: String, Sendable, Hashable { case system, user, assistant }
        public let role: Role
        public let content: String
        public init(role: Role, content: String) {
            self.role = role
            self.content = content
        }
    }

    /// Health check via `GET /api/version`. Returns true if reachable.
    public func isReachable() async -> Bool {
        do {
            _ = try await underlying.version()
            return true
        } catch {
            return false
        }
    }

    /// List models pulled locally via `GET /api/tags`.
    public func availableModels() async throws -> [String] {
        do {
            let response = try await underlying.listModels()
            return response.models.map(\.name)
        } catch {
            throw OllamaClientError.streamingFailed(String(describing: error))
        }
    }

    /// Stream a chat completion. Tokens delivered to `onToken`; full assistant
    /// content returned at end. The `model` argument is the Ollama model tag,
    /// e.g. `"qwen2.5:14b"` or `"llama3.2:8b"`.
    @discardableResult
    public func chat(
        model: String,
        messages: [Message],
        onToken: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let mapped = messages.map { msg -> Chat.Message in
            switch msg.role {
            case .system:    return Chat.Message.system(msg.content)
            case .user:      return Chat.Message.user(msg.content)
            case .assistant: return Chat.Message.assistant(msg.content)
            }
        }
        do {
            let stream = try underlying.chatStream(
                model: Model.ID(stringLiteral: model),
                messages: mapped
            )
            var accumulated = ""
            for try await chunk in stream {
                let piece = chunk.message.content
                if !piece.isEmpty {
                    accumulated += piece
                    onToken(piece)
                }
                if chunk.done { break }
            }
            return accumulated
        } catch {
            let str = String(describing: error)
            if str.contains("Could not connect") || str.contains("connection was refused") {
                throw OllamaClientError.notRunning
            }
            if str.contains("model") && str.contains("not found") {
                throw OllamaClientError.modelNotPulled(model)
            }
            throw OllamaClientError.streamingFailed(str)
        }
    }
}
