import Testing
@testable import NotesProcessing

@Test func parsesFrontmatterAndBody() throws {
    let raw = """
    ---
    name: Test
    description: A test template
    output_filename_prefix: test
    ---
    Body has {{user_notes}} and {{transcript}}.
    """
    let template = try TemplateEngine.parse(raw)
    #expect(template.name == "Test")
    #expect(template.description == "A test template")
    #expect(template.outputFilenamePrefix == "test")
    #expect(template.body.contains("{{user_notes}}"))
}

@Test func rendersPlaceholders() throws {
    let raw = """
    ---
    name: T
    ---
    Notes: {{user_notes}}
    Transcript: {{transcript}}
    """
    let template = try TemplateEngine.parse(raw)
    let out = TemplateEngine.render(
        template: template,
        userNotes: "- bullet",
        transcript: "[00:00:00] hi"
    )
    #expect(out.contains("Notes: - bullet"))
    #expect(out.contains("Transcript: [00:00:00] hi"))
}

@Test func missingFrontmatterThrows() {
    #expect(throws: TemplateError.self) {
        try TemplateEngine.parse("no frontmatter here")
    }
}
