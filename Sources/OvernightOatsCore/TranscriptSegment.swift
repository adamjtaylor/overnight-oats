import Foundation

public struct TranscriptSegment: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public let timestamp: TimeInterval
    public let duration: TimeInterval
    public var speakerLabel: String?
    public var text: String

    public init(
        id: UUID = UUID(),
        timestamp: TimeInterval,
        duration: TimeInterval,
        speakerLabel: String? = nil,
        text: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.duration = duration
        self.speakerLabel = speakerLabel
        self.text = text
    }
}

public extension Array where Element == TranscriptSegment {
    /// Render the transcript as plain markdown with `[HH:MM:SS]` timestamps.
    func renderMarkdown(includeSpeakers: Bool = true) -> String {
        var lines: [String] = []
        for segment in self {
            let stamp = "[\(segment.timestamp.formattedHMS)]"
            let speaker = (includeSpeakers ? segment.speakerLabel.map { "**\($0)**: " } : nil) ?? ""
            lines.append("\(stamp) \(speaker)\(segment.text)")
        }
        return lines.joined(separator: "\n")
    }
}

private extension TimeInterval {
    var formattedHMS: String {
        let total = Int(self)
        return String(format: "%02d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }
}
