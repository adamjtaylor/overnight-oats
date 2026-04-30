import Testing
@testable import Transcription
import OvernightOatsCore

@Test func transcriberOptionsDefaults() {
    let options = TranscriberOptions()
    #expect(options.enableDiarization == false)
    #expect(options.language == nil)
}

@Test func transcriptMarkdownIncludesTimestamp() {
    let segments = [
        TranscriptSegment(timestamp: 0, duration: 2, text: "Hello world"),
        TranscriptSegment(timestamp: 65, duration: 3, speakerLabel: "A", text: "Welcome back"),
    ]
    let md = segments.renderMarkdown()
    #expect(md.contains("[00:00:00]"))
    #expect(md.contains("[00:01:05]"))
    #expect(md.contains("**A**"))
}
