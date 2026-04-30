import Foundation

public struct Meeting: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public var startedAt: Date
    public var duration: TimeInterval
    public var title: String
    public var captureMode: CaptureMode
    public var whisperModel: String
    public var llmModel: String
    public var templateName: String
    public var folderPath: URL

    public init(
        id: UUID = UUID(),
        startedAt: Date,
        duration: TimeInterval,
        title: String,
        captureMode: CaptureMode,
        whisperModel: String,
        llmModel: String,
        templateName: String,
        folderPath: URL
    ) {
        self.id = id
        self.startedAt = startedAt
        self.duration = duration
        self.title = title
        self.captureMode = captureMode
        self.whisperModel = whisperModel
        self.llmModel = llmModel
        self.templateName = templateName
        self.folderPath = folderPath
    }
}

public extension Meeting {
    /// Folder name in the form `2026-04-30-1430-team-standup`.
    static func slugFolderName(startedAt: Date, title: String) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd-HHmm"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        let stamp = fmt.string(from: startedAt)
        let slug = title
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let suffix = slug.isEmpty ? "meeting" : slug
        return "\(stamp)-\(suffix)"
    }
}
