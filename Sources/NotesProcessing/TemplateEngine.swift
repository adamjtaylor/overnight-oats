import Foundation

public struct PromptTemplate: Sendable, Hashable {
    public let name: String
    public let description: String
    public let outputFilenamePrefix: String
    public let body: String

    public init(name: String, description: String, outputFilenamePrefix: String, body: String) {
        self.name = name
        self.description = description
        self.outputFilenamePrefix = outputFilenamePrefix
        self.body = body
    }
}

public enum TemplateError: Error, Sendable {
    case missingFrontmatter
    case malformedFrontmatter
    case missingField(String)
    case ioError(String)
}

public enum TemplateEngine {
    /// Parse a markdown template file with YAML frontmatter.
    /// Body comes after the second `---` line.
    public static func parse(_ contents: String) throws -> PromptTemplate {
        let lines = contents.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.first == "---" else { throw TemplateError.missingFrontmatter }

        guard let endIdx = lines.dropFirst().firstIndex(of: "---") else {
            throw TemplateError.malformedFrontmatter
        }

        var frontmatter: [String: String] = [:]
        for line in lines[1..<endIdx] {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[line.startIndex..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...])
                .trimmingCharacters(in: .whitespaces)
            frontmatter[key] = value
        }

        guard let name = frontmatter["name"] else { throw TemplateError.missingField("name") }
        let description = frontmatter["description"] ?? ""
        let prefix = frontmatter["output_filename_prefix"] ?? "meeting"
        let bodyStart = lines.index(after: endIdx)
        let body = lines[bodyStart...].joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return PromptTemplate(
            name: name,
            description: description,
            outputFilenamePrefix: prefix,
            body: body
        )
    }

    /// Substitute `{{user_notes}}` and `{{transcript}}` in the template body.
    public static func render(
        template: PromptTemplate,
        userNotes: String,
        transcript: String
    ) -> String {
        template.body
            .replacingOccurrences(of: "{{user_notes}}", with: userNotes)
            .replacingOccurrences(of: "{{transcript}}", with: transcript)
    }
}
