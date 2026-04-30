import Foundation
import GRDB
import OvernightOatsCore

public enum MeetingStoreError: Error, Sendable {
    case openFailed(String)
    case insertFailed(String)
    case queryFailed(String)
}

/// SQLite-backed index of meetings with FTS5 over title + transcript + notes.
///
/// The store is a thin index — full markdown for each meeting still lives in
/// `MarkdownWriter`'s folder-per-meeting layout. The DB is the search index
/// and recents list.
public actor MeetingStore {
    private let dbQueue: DatabaseQueue
    public let databaseURL: URL

    public init(databaseURL: URL? = nil) throws {
        let url = databaseURL ?? Self.defaultDatabaseURL()
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        do {
            var config = Configuration()
            config.foreignKeysEnabled = true
            self.dbQueue = try DatabaseQueue(path: url.path, configuration: config)
        } catch {
            throw MeetingStoreError.openFailed(String(describing: error))
        }
        self.databaseURL = url
        try Self.migrator.migrate(dbQueue)
    }

    public func insert(_ meeting: Meeting, transcript: String, notes: String) async throws {
        do {
            try await dbQueue.write { db in
                try db.execute(
                    sql: """
                        INSERT OR REPLACE INTO meetings
                        (id, started_at, duration, title, capture_mode,
                         whisper_model, llm_model, template_name, folder_path)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        meeting.id.uuidString,
                        meeting.startedAt.timeIntervalSince1970,
                        meeting.duration,
                        meeting.title,
                        meeting.captureMode.rawValue,
                        meeting.whisperModel,
                        meeting.llmModel,
                        meeting.templateName,
                        meeting.folderPath.path,
                    ]
                )
                try db.execute(
                    sql: "DELETE FROM meetings_fts WHERE meeting_id = ?",
                    arguments: [meeting.id.uuidString]
                )
                try db.execute(
                    sql: """
                        INSERT INTO meetings_fts (meeting_id, title, transcript, notes)
                        VALUES (?, ?, ?, ?)
                        """,
                    arguments: [meeting.id.uuidString, meeting.title, transcript, notes]
                )
            }
        } catch {
            throw MeetingStoreError.insertFailed(String(describing: error))
        }
    }

    public func recent(limit: Int = 20) async throws -> [Meeting] {
        do {
            return try await dbQueue.read { db in
                try Self.selectMeetings(
                    db: db,
                    sql: "SELECT * FROM meetings ORDER BY started_at DESC LIMIT ?",
                    arguments: [limit]
                )
            }
        } catch {
            throw MeetingStoreError.queryFailed(String(describing: error))
        }
    }

    public func search(_ query: String, limit: Int = 50) async throws -> [Meeting] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            return try await recent(limit: limit)
        }
        guard let pattern = FTS5Pattern(matchingAllTokensIn: query) else {
            return []
        }
        do {
            return try await dbQueue.read { db in
                try Self.selectMeetings(
                    db: db,
                    sql: """
                        SELECT meetings.*
                          FROM meetings_fts
                          JOIN meetings ON meetings.id = meetings_fts.meeting_id
                         WHERE meetings_fts MATCH ?
                         ORDER BY rank
                         LIMIT ?
                        """,
                    arguments: [pattern, limit]
                )
            }
        } catch {
            throw MeetingStoreError.queryFailed(String(describing: error))
        }
    }

    public func delete(id: UUID) async throws {
        try await dbQueue.write { db in
            try db.execute(sql: "DELETE FROM meetings WHERE id = ?", arguments: [id.uuidString])
            try db.execute(
                sql: "DELETE FROM meetings_fts WHERE meeting_id = ?",
                arguments: [id.uuidString]
            )
        }
    }

    // MARK: - Schema

    private static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        m.registerMigration("v1_meetings") { db in
            try db.execute(sql: """
                CREATE TABLE meetings (
                    id TEXT PRIMARY KEY,
                    started_at REAL NOT NULL,
                    duration REAL NOT NULL,
                    title TEXT NOT NULL,
                    capture_mode TEXT NOT NULL,
                    whisper_model TEXT NOT NULL,
                    llm_model TEXT NOT NULL,
                    template_name TEXT NOT NULL,
                    folder_path TEXT NOT NULL
                );
                """)
            try db.execute(sql: """
                CREATE INDEX meetings_started_at_idx
                    ON meetings(started_at DESC);
                """)
            try db.execute(sql: """
                CREATE VIRTUAL TABLE meetings_fts USING fts5(
                    meeting_id UNINDEXED,
                    title,
                    transcript,
                    notes,
                    tokenize = 'porter unicode61'
                );
                """)
        }
        return m
    }

    private static func selectMeetings(
        db: Database,
        sql: String,
        arguments: StatementArguments
    ) throws -> [Meeting] {
        let rows = try Row.fetchAll(db, sql: sql, arguments: arguments)
        return rows.compactMap { row in
            guard
                let idStr: String = row["id"],
                let id = UUID(uuidString: idStr),
                let startedAtRaw: Double = row["started_at"],
                let duration: Double = row["duration"],
                let title: String = row["title"],
                let captureModeRaw: String = row["capture_mode"],
                let captureMode = CaptureMode(rawValue: captureModeRaw),
                let whisperModel: String = row["whisper_model"],
                let llmModel: String = row["llm_model"],
                let templateName: String = row["template_name"],
                let folderPathStr: String = row["folder_path"]
            else { return nil }

            return Meeting(
                id: id,
                startedAt: Date(timeIntervalSince1970: startedAtRaw),
                duration: duration,
                title: title,
                captureMode: captureMode,
                whisperModel: whisperModel,
                llmModel: llmModel,
                templateName: templateName,
                folderPath: URL(fileURLWithPath: folderPathStr)
            )
        }
    }

    public static func defaultDatabaseURL() -> URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSHomeDirectory())
        return appSupport
            .appendingPathComponent("OvernightOats", isDirectory: true)
            .appendingPathComponent("db.sqlite")
    }

    public static func defaultNotesRoot() -> URL {
        let documents = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first ?? URL(fileURLWithPath: NSHomeDirectory())
        return documents.appendingPathComponent("OvernightOats", isDirectory: true)
    }
}
