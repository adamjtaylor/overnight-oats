<p align="center">
  <img src="art/AppIcon-1024.png" alt="overnight oats app icon" width="180" />
</p>

# overnight oats

Local-first macOS meeting transcription. A privacy-preserving replacement for Granola — records, transcribes, and processes meeting notes entirely on-device.

- **Microphone-only mode** is the default. Nothing leaves the machine.
- **Mic + system audio** is opt-in for capturing Zoom / Meet / browser audio. Requires Screen Recording permission.
- Transcription runs locally via [WhisperKit](https://github.com/argmaxinc/WhisperKit).
- Note processing runs locally via [Ollama](https://ollama.com).

## Status

Early development. See `IMPLEMENTATION.md` for phases and progress.

## Requirements

- macOS 14.4 or later (Sonoma) — Apple Silicon
- [Xcode 16+](https://developer.apple.com/xcode/)
- [Homebrew](https://brew.sh)
- [Ollama](https://ollama.com) running locally on `127.0.0.1:11434`

## Setup

```bash
# Install build tools
brew install xcodegen

# Generate the Xcode project
make project

# Open in Xcode
make open

# Or build + run from CLI once Xcode is installed
make run
```

The first time you run, WhisperKit will download the default model (`large-v3-turbo`, ~1.5 GB) into `~/Library/Application Support/OvernightOats/Models/`.

## Layout

```
App/                    SwiftUI menu-bar app target (OvernightOats.app)
Sources/                SPM library targets (testable without Xcode)
  AudioCapture/         AVAudioEngine + ScreenCaptureKit
  Transcription/        WhisperKit wrapper
  NotesProcessing/      Ollama client + template engine
  Storage/              SQLite (GRDB) + markdown writer
  OvernightOatsCore/    Shared types, models
Tests/                  Unit tests per package
project.yml             XcodeGen project definition
Package.swift           SPM workspace for library targets
```

## Development

```bash
# Run library tests (no Xcode required)
swift test

# Regenerate Xcode project after editing project.yml
make project

# Clean build artefacts
make clean
```

## Privacy

- All transcription happens on-device with WhisperKit.
- All note processing happens on-device with Ollama.
- The app makes no network calls except to `127.0.0.1:11434` (Ollama).
- A debug-build network monitor asserts this in tests.
