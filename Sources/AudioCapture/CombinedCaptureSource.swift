import Foundation

/// Captures microphone + system audio in parallel and emits a single mixed
/// 16 kHz mono Float32 stream. Mic and system samples are aligned by length:
/// every ~50 ms we drain `min(micCount, sysCount)` samples from each side,
/// add them, soft-clip, and emit.
///
/// Drift handling: if either side is consistently faster, the slower side's
/// queue empties and we wait for it. If a side stops producing entirely, we
/// pass the other side through unmodified after a short timeout so the
/// transcript doesn't stall.
public actor CombinedCaptureSource {
    private let mic = MicCaptureSource()
    private let system = SystemCaptureSource()

    private var continuation: AsyncStream<[Float]>.Continuation?
    private var micBuffer: [Float] = []
    private var sysBuffer: [Float] = []
    private var lastMicAt: Date = .distantPast
    private var lastSysAt: Date = .distantPast
    private var micConsumeTask: Task<Void, Never>?
    private var sysConsumeTask: Task<Void, Never>?
    private var mixTask: Task<Void, Never>?

    public init() {}

    public func start() async throws -> AsyncStream<[Float]> {
        // Don't enable AEC on the mic in combined mode — we have a clean
        // copy of the system audio already; subtraction would be redundant
        // and could distort the user's voice.
        let micStream = try await mic.start(enableEchoCancellation: false)
        let sysStream = try await system.start()

        let (out, cont) = AsyncStream.makeStream(of: [Float].self)
        continuation = cont

        micConsumeTask = Task { [weak self] in
            for await chunk in micStream {
                await self?.appendMic(chunk)
            }
        }
        sysConsumeTask = Task { [weak self] in
            for await chunk in sysStream {
                await self?.appendSystem(chunk)
            }
        }
        mixTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 50_000_000)
                await self?.flush()
            }
        }
        return out
    }

    public func stop() async {
        micConsumeTask?.cancel()
        sysConsumeTask?.cancel()
        mixTask?.cancel()
        await mic.stop()
        await system.stop()
        await flush(final: true)
        continuation?.finish()
        continuation = nil
        micBuffer.removeAll()
        sysBuffer.removeAll()
    }

    private func appendMic(_ samples: [Float]) {
        micBuffer.append(contentsOf: samples)
        lastMicAt = Date()
    }

    private func appendSystem(_ samples: [Float]) {
        sysBuffer.append(contentsOf: samples)
        lastSysAt = Date()
    }

    private func flush(final: Bool = false) async {
        let pairable = min(micBuffer.count, sysBuffer.count)
        if pairable > 0 {
            var mixed = [Float](repeating: 0, count: pairable)
            for i in 0..<pairable {
                let s = micBuffer[i] + sysBuffer[i]
                mixed[i] = s > 1 ? 1 : (s < -1 ? -1 : s)
            }
            micBuffer.removeFirst(pairable)
            sysBuffer.removeFirst(pairable)
            continuation?.yield(mixed)
        }

        // If one source has gone silent for >500ms and the other has data,
        // pass the live side through alone — better than a stalled transcript.
        let now = Date()
        let micStale = now.timeIntervalSince(lastMicAt) > 0.5
        let sysStale = now.timeIntervalSince(lastSysAt) > 0.5

        if (micStale || final) && !sysBuffer.isEmpty {
            let drained = sysBuffer
            sysBuffer.removeAll()
            continuation?.yield(drained)
        }
        if (sysStale || final) && !micBuffer.isEmpty {
            let drained = micBuffer
            micBuffer.removeAll()
            continuation?.yield(drained)
        }
    }
}
