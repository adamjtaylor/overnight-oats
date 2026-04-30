import Testing
import Foundation
@testable import NotesProcessing

@Suite struct MeetingProcessorTests {
    func makeTemplatesDir() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("oo-templates-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @MainActor
    @Test func loadsTemplateFromDisk() throws {
        let dir = try makeTemplatesDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let body = """
        ---
        name: Test
        description: Tester
        output_filename_prefix: test
        ---
        Body with {{user_notes}} and {{transcript}}.
        """
        try body.write(to: dir.appendingPathComponent("test.md"), atomically: true, encoding: .utf8)

        let processor = MeetingProcessor(templatesRoot: dir)
        let template = try processor.loadTemplate(named: "test")
        #expect(template.name == "Test")
        #expect(template.outputFilenamePrefix == "test")
    }

    @MainActor
    @Test func availableTemplatesListsMarkdownOnly() throws {
        let dir = try makeTemplatesDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        try "---\nname: A\n---\nBody".write(to: dir.appendingPathComponent("a.md"), atomically: true, encoding: .utf8)
        try "---\nname: B\n---\nBody".write(to: dir.appendingPathComponent("b.md"), atomically: true, encoding: .utf8)
        try "ignore".write(to: dir.appendingPathComponent("README.txt"), atomically: true, encoding: .utf8)

        let processor = MeetingProcessor(templatesRoot: dir)
        #expect(processor.availableTemplates() == ["a", "b"])
    }

    @MainActor
    @Test func missingTemplateThrows() throws {
        let dir = try makeTemplatesDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let processor = MeetingProcessor(templatesRoot: dir)
        #expect(throws: MeetingProcessorError.self) {
            _ = try processor.loadTemplate(named: "absent")
        }
    }
}
