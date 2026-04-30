import Foundation
import OvernightOatsCore
import Transcription
import NotesProcessing
import Storage

@main
struct OvernightOatsCLI {
    static func main() async {
        let args = CommandLine.arguments.dropFirst()
        let cmd = args.first ?? "record"

        do {
            switch cmd {
            case "doctor":
                try await Doctor().run()
            case "record":
                try await Recorder().run(args: Array(args.dropFirst()))
            case "process":
                try await ProcessOnly().run(args: Array(args.dropFirst()))
            case "help", "-h", "--help":
                printUsage()
            default:
                FileHandle.standardError.write(Data("Unknown command: \(cmd)\n".utf8))
                printUsage()
                exit(2)
            }
        } catch {
            FileHandle.standardError.write(Data("Error: \(error)\n".utf8))
            exit(1)
        }
    }

    static func printUsage() {
        let usage = """
        oo-demo — exercise the overnight-oats library pipeline without Xcode.

        USAGE:
          swift run oo-demo doctor
              Health checks: Ollama reachable? Which models? Can WhisperKit init?

          swift run oo-demo record [--seconds N] [--model TAG] [--template NAME]
              Records from mic, transcribes live, then processes via Ollama.
              Press Ctrl+C or wait `seconds` to stop. Default 30s.
              Default model: gemma4:e4b. Default template: general-meeting.

          swift run oo-demo process <transcript.md> <notes.md> [--model TAG]
              Runs the processor on already-captured files (no recording).

        OUTPUT:
          ~/Documents/OvernightOats/<YYYY-MM-DD-HHMM-title>/
            meeting.md        ← Ollama output (or transcript-only fallback)
            transcript.md     ← raw transcript with timestamps
            notes.md          ← what you typed (CLI prompts after recording)
            metadata.json
        """
        print(usage)
    }
}

// MARK: - Doctor

struct Doctor {
    func run() async throws {
        print("== overnight oats doctor ==\n")

        // Ollama reachability
        let ollama = await OllamaClient()
        let reachable = await ollama.isReachable()
        print("• Ollama at 127.0.0.1:11434: \(reachable ? "reachable ✓" : "NOT reachable ✗")")
        if !reachable {
            print("  Start it with: ollama serve  (or open the menu-bar app)")
        } else {
            do {
                let models = try await ollama.availableModels()
                if models.isEmpty {
                    print("  No models pulled. Try: ollama pull gemma4:e4b")
                } else {
                    print("  Models pulled:")
                    for m in models.sorted() { print("    - \(m)") }
                }
            } catch {
                print("  Could not list models: \(error)")
            }
        }
        print()

        // Templates
        let root = bundledTemplatesRoot()
        print("• Templates at \(root.path):")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path))?
            .filter { $0.hasSuffix(".md") }
            .sorted() ?? []
        if names.isEmpty {
            print("  ✗ No templates found.")
        } else {
            for n in names { print("  - \(n)") }
        }
        print()

        // WhisperKit init (downloads model on first run)
        print("• WhisperKit: initializing (downloads model on first run, ~1.5 GB)…")
        let t0 = Date()
        let transcriber = LiveTranscriber()
        do {
            try await transcriber.warmUp()
            let elapsed = String(format: "%.1f", Date().timeIntervalSince(t0))
            print("  Loaded in \(elapsed)s. Model: \(await transcriber.modelName)")
        } catch {
            print("  ✗ Init failed: \(error)")
        }
        print()
        print("Done.")
    }
}

// MARK: - Recorder

struct Recorder {
    func run(args: [String]) async throws {
        var seconds: Double = 30
        var model = "gemma4:e4b"
        var template = "general-meeting"
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--seconds":
                i += 1
                if i < args.count, let n = Double(args[i]) { seconds = n }
            case "--model":
                i += 1
                if i < args.count { model = args[i] }
            case "--template":
                i += 1
                if i < args.count { template = args[i] }
            default: break
            }
            i += 1
        }

        print("== overnight oats: record demo ==")
        print("model=\(model) template=\(template) seconds=\(Int(seconds))\n")

        let transcriber = LiveTranscriber()
        print("Loading WhisperKit (first-run download is ~1.5 GB)…")
        try await transcriber.warmUp()
        print("Loaded. Starting microphone in 1s — speak after the line.\n")

        try? await Task.sleep(nanoseconds: 1_000_000_000)
        let started = Date()

        let stream = try await transcriber.startMicTranscription()

        // Auto-stop timer
        let stopTask = Task { [seconds] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            await transcriber.stop()
        }

        var lastConfirmedCount = 0
        var allSegments: [TranscriptSegment] = []
        for await update in stream {
            allSegments = update.combined
            let newCount = update.confirmed.count
            if newCount > lastConfirmedCount {
                for seg in update.confirmed[lastConfirmedCount..<newCount] {
                    let stamp = String(format: "[%05.1f]", seg.timestamp)
                    print("\(stamp) \(seg.text)")
                }
                lastConfirmedCount = newCount
            }
        }
        stopTask.cancel()

        print("\n— recording stopped —\n")
        let duration = Date().timeIntervalSince(started)

        print("Type one-line user notes (Enter to skip), then press Enter:")
        let userNotes = readLine() ?? ""

        let transcriptMd = allSegments.renderMarkdown()
        if transcriptMd.isEmpty {
            print("⚠ No transcript captured. Did the microphone permission prompt appear?")
        }

        // Process via Ollama
        let templatesRoot = bundledTemplatesRoot()
        let processor = await MeetingProcessor(templatesRoot: templatesRoot)
        print("\n== Ollama (\(model)) processing ==\n")

        let processed: String
        do {
            processed = try await processor.process(
                templateName: template,
                userNotes: userNotes,
                transcript: transcriptMd,
                model: model,
                onToken: { token in
                    FileHandle.standardOutput.write(Data(token.utf8))
                }
            )
            print()
        } catch {
            print("\n⚠ Ollama processing failed: \(error)\n")
            processed = "## Notes\n\n\(userNotes.isEmpty ? "_No notes._" : userNotes)\n\n_Ollama unavailable; transcript saved separately._"
        }

        // Save
        let notesRoot = MeetingStore.defaultNotesRoot()
        let writer = MarkdownWriter(notesRoot: notesRoot)
        let meeting = Meeting(
            startedAt: started,
            duration: duration,
            title: "demo",
            captureMode: .micOnly,
            whisperModel: await transcriber.modelName,
            llmModel: model,
            templateName: template,
            folderPath: notesRoot
        )
        let folder = try writer.write(
            meeting: meeting,
            finalNotes: processed,
            transcript: transcriptMd,
            rawNotes: userNotes
        )
        let store = try MeetingStore()
        try await store.insert(meeting, transcript: transcriptMd, notes: userNotes)

        print("Saved → \(folder.path)")
    }
}

// MARK: - Process-only

struct ProcessOnly {
    func run(args: [String]) async throws {
        guard args.count >= 2 else {
            print("usage: oo-demo process <transcript.md> <notes.md> [--model TAG]")
            exit(2)
        }
        let transcriptPath = args[0]
        let notesPath = args[1]
        var model = "gemma4:e4b"
        var template = "general-meeting"
        if let mIdx = args.firstIndex(of: "--model"), mIdx + 1 < args.count {
            model = args[mIdx + 1]
        }
        if let tIdx = args.firstIndex(of: "--template"), tIdx + 1 < args.count {
            template = args[tIdx + 1]
        }

        let transcript = (try? String(contentsOfFile: transcriptPath, encoding: .utf8)) ?? ""
        let notes = (try? String(contentsOfFile: notesPath, encoding: .utf8)) ?? ""

        let processor = await MeetingProcessor(templatesRoot: bundledTemplatesRoot())
        print("== Ollama (\(model)) processing ==\n")
        _ = try await processor.process(
            templateName: template,
            userNotes: notes,
            transcript: transcript,
            model: model,
            onToken: { FileHandle.standardOutput.write(Data($0.utf8)) }
        )
        print()
    }
}

// MARK: - Helpers

func bundledTemplatesRoot() -> URL {
    // The CLI is run from the repo root via `swift run`; templates live there.
    let cwd = FileManager.default.currentDirectoryPath
    let local = URL(fileURLWithPath: cwd).appendingPathComponent("Templates")
    if FileManager.default.fileExists(atPath: local.path) {
        return local
    }
    // Fallback: walk up from the current file looking for Templates/
    var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    for _ in 0..<6 {
        let candidate = dir.appendingPathComponent("Templates")
        if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        dir = dir.deletingLastPathComponent()
    }
    return local
}
