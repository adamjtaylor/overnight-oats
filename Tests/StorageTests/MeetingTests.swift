import Testing
import Foundation
@testable import Storage
import OvernightOatsCore

@Test func slugFolderNameFormat() {
    let date = Date(timeIntervalSince1970: 1714485000) // 2024-04-30 14:30 UTC
    let slug = Meeting.slugFolderName(startedAt: date, title: "Team Standup!")
    #expect(slug.hasSuffix("-team-standup"))
    #expect(slug.contains("2024-04-30"))
}

@Test func writerCreatesFolderAndFiles() throws {
    let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("oo-test-\(UUID().uuidString)")
    let writer = MarkdownWriter(notesRoot: tmp)
    let meeting = Meeting(
        startedAt: Date(),
        duration: 600,
        title: "Test",
        captureMode: .micOnly,
        whisperModel: "large-v3-turbo",
        llmModel: "qwen2.5:14b",
        templateName: "general-meeting",
        folderPath: tmp
    )
    let folder = try writer.write(
        meeting: meeting,
        finalNotes: "## Summary\nfinal notes",
        transcript: "[00:00:00] hi",
        rawNotes: "- a\n- b"
    )
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("meeting.md").path))
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("transcript.md").path))
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("notes.md").path))
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("metadata.json").path))
    let frontmatter = try String(contentsOf: folder.appendingPathComponent("meeting.md"))
    #expect(frontmatter.contains("template: general-meeting"))
    #expect(frontmatter.contains("mode: micOnly"))
    try? FileManager.default.removeItem(at: tmp)
}
