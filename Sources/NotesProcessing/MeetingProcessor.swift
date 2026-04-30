import Foundation
import OvernightOatsCore

public enum MeetingProcessorError: Error, Sendable {
    case templateNotFound(String)
    case templateUnreadable(String)
    case ollamaError(String)
}

/// Orchestrates: load template → render with transcript+notes → call Ollama →
/// return final markdown. The `streamProgress` callback is invoked with each
/// streamed token so callers can render the processed notes live.
@MainActor
public final class MeetingProcessor {
    public let templatesRoot: URL
    public let ollama: OllamaClient

    public init(templatesRoot: URL, ollama: OllamaClient? = nil) {
        self.templatesRoot = templatesRoot
        self.ollama = ollama ?? OllamaClient()
    }

    /// Run the full pipeline. Returns the assistant's final markdown text.
    public func process(
        templateName: String,
        userNotes: String,
        transcript: String,
        model: String,
        onToken: @escaping @Sendable (String) -> Void = { _ in }
    ) async throws -> String {
        let template = try loadTemplate(named: templateName)
        let userMessage = TemplateEngine.render(
            template: template,
            userNotes: userNotes,
            transcript: transcript
        )

        // The template body contains both the system instructions and the
        // anchored sections (USER NOTES, TRANSCRIPT). We send it as a single
        // user message and use a tight system message that enforces the
        // "user notes are ground truth" constraint.
        let messages: [OllamaClient.Message] = [
            .init(role: .system, content: systemAnchor),
            .init(role: .user, content: userMessage),
        ]

        do {
            return try await ollama.chat(
                model: model,
                messages: messages,
                onToken: onToken
            )
        } catch let error as OllamaClient.OllamaClientError {
            throw MeetingProcessorError.ollamaError(error.description)
        } catch {
            throw MeetingProcessorError.ollamaError(String(describing: error))
        }
    }

    public func loadTemplate(named name: String) throws -> PromptTemplate {
        let url = templatesRoot.appendingPathComponent("\(name).md")
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw MeetingProcessorError.templateNotFound(name)
        }
        do {
            let contents = try String(contentsOf: url, encoding: .utf8)
            return try TemplateEngine.parse(contents)
        } catch {
            throw MeetingProcessorError.templateUnreadable(String(describing: error))
        }
    }

    public func availableTemplates() -> [String] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: templatesRoot,
            includingPropertiesForKeys: nil
        )) ?? []
        return urls
            .filter { $0.pathExtension == "md" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    private var systemAnchor: String {
        """
        You are a meeting-notes assistant for the user.

        Hard rules:
        - The USER NOTES section in the user's message is GROUND TRUTH. Preserve
          it verbatim. Never contradict, drop, or paraphrase the user's bullets.
        - Use the TRANSCRIPT only to clarify, expand, or fill gaps around what
          the user already wrote.
        - Do not invent decisions, attendees, or action items that don't appear
          in either the notes or the transcript.
        - Output well-formed markdown. Begin directly with the first heading.
        - Keep sections requested by the template; omit empty ones.
        """
    }
}
