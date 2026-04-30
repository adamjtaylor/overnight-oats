import Testing
import Foundation
@testable import Storage
import OvernightOatsCore

@Suite struct MeetingStoreTests {
    func makeStore() throws -> MeetingStore {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("oo-store-\(UUID().uuidString).sqlite")
        return try MeetingStore(databaseURL: url)
    }

    func makeMeeting(
        title: String = "Standup",
        captureMode: CaptureMode = .micOnly,
        offsetSeconds: TimeInterval = 0
    ) -> Meeting {
        Meeting(
            startedAt: Date(timeIntervalSince1970: 1_700_000_000 + offsetSeconds),
            duration: 600,
            title: title,
            captureMode: captureMode,
            whisperModel: "large-v3-turbo",
            llmModel: "qwen2.5:14b",
            templateName: "general-meeting",
            folderPath: URL(fileURLWithPath: "/tmp/oo")
        )
    }

    @Test func insertsAndReturnsRecent() async throws {
        let store = try makeStore()
        let meeting = makeMeeting()
        try await store.insert(meeting, transcript: "hello world", notes: "- bullet")

        let recents = try await store.recent()
        #expect(recents.count == 1)
        #expect(recents.first?.title == "Standup")
        #expect(recents.first?.id == meeting.id)
    }

    @Test func recentSortsByStartedAtDescending() async throws {
        let store = try makeStore()
        let m1 = makeMeeting(title: "Older", offsetSeconds: 0)
        let m2 = makeMeeting(title: "Newer", offsetSeconds: 3600)
        try await store.insert(m1, transcript: "t", notes: "n")
        try await store.insert(m2, transcript: "t", notes: "n")

        let recents = try await store.recent()
        #expect(recents.map(\.title) == ["Newer", "Older"])
    }

    @Test func searchFindsMatchInTranscript() async throws {
        let store = try makeStore()
        let m1 = makeMeeting(title: "Q2 plan")
        let m2 = makeMeeting(title: "Hiring", offsetSeconds: 60)
        try await store.insert(
            m1,
            transcript: "Robin will own the migration to BigQuery",
            notes: "- decision"
        )
        try await store.insert(
            m2,
            transcript: "Discussed candidate experience with React",
            notes: ""
        )

        let hits = try await store.search("BigQuery")
        #expect(hits.count == 1)
        #expect(hits.first?.title == "Q2 plan")
    }

    @Test func searchFindsMatchInNotes() async throws {
        let store = try makeStore()
        let m = makeMeeting(title: "Brainstorm")
        try await store.insert(m, transcript: "general talk", notes: "- pyannote diarization idea")

        let hits = try await store.search("pyannote")
        #expect(hits.first?.id == m.id)
    }

    @Test func deleteRemovesFromBothTables() async throws {
        let store = try makeStore()
        let m = makeMeeting()
        try await store.insert(m, transcript: "alpha bravo", notes: "n")
        try await store.delete(id: m.id)

        let recents = try await store.recent()
        #expect(recents.isEmpty)

        let hits = try await store.search("alpha")
        #expect(hits.isEmpty)
    }

    @Test func reInsertReplacesPreviousFTS() async throws {
        let store = try makeStore()
        let m = makeMeeting()
        try await store.insert(m, transcript: "alpha", notes: "n")
        try await store.insert(m, transcript: "bravo", notes: "n")

        #expect(try await store.search("alpha").isEmpty)
        #expect(try await store.search("bravo").count == 1)
    }
}
