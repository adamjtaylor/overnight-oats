import Foundation
import OvernightOatsCore

/// Writes meeting artefacts (final notes, transcript, raw notes, metadata) to a
/// per-meeting folder under the user's notes root.
public struct MarkdownWriter: Sendable {
    public let notesRoot: URL

    public init(notesRoot: URL) {
        self.notesRoot = notesRoot
    }

    public enum WriterError: Error, Sendable {
        case ioError(String)
    }

    /// Write the four standard files into `<notesRoot>/<slug>/`. Returns the folder URL.
    @discardableResult
    public func write(
        meeting: Meeting,
        finalNotes: String,
        transcript: String,
        rawNotes: String
    ) throws -> URL {
        let folder = notesRoot.appendingPathComponent(
            Meeting.slugFolderName(startedAt: meeting.startedAt, title: meeting.title),
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let frontmatter = renderFrontmatter(meeting: meeting)
        try writeFile(folder.appendingPathComponent("meeting.md"), content: frontmatter + "\n\n" + finalNotes)
        try writeFile(folder.appendingPathComponent("transcript.md"), content: transcript)
        try writeFile(folder.appendingPathComponent("notes.md"), content: rawNotes)

        let metadata = try JSONEncoder.pretty.encode(meeting)
        try metadata.write(to: folder.appendingPathComponent("metadata.json"))

        return folder
    }

    private func writeFile(_ url: URL, content: String) throws {
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            throw WriterError.ioError("Failed to write \(url.lastPathComponent): \(error)")
        }
    }

    private func renderFrontmatter(meeting: Meeting) -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        return """
        ---
        date: \(iso.string(from: meeting.startedAt))
        duration_minutes: \(Int(meeting.duration / 60))
        template: \(meeting.templateName)
        mode: \(meeting.captureMode.rawValue)
        whisper_model: \(meeting.whisperModel)
        llm_model: \(meeting.llmModel)
        ---
        """
    }
}

private extension JSONEncoder {
    static let pretty: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
}
