import Foundation
import Dispatch

enum LLMError: Error { case transientError(message: String) }
enum SummaryTestOutcome { case succeeded, cancelled, failed }

final class SummaryCancellationProbe {
    private let lock = NSLock()
    private var values: Set<String> = []

    func set(_ name: String, _ enabled: Bool = true) {
        lock.lock()
        defer { lock.unlock() }
        if enabled { values.insert(name) } else { values.remove(name) }
    }

    func has(_ name: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return values.contains(name)
    }
}

func runSummaryCancellationChecks() async {
    let probe = SummaryCancellationProbe()
    let suite = "CompactSummaryCancellationTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    let scope = AutomaticCodexCompactionScope(sessionId: "cancel-chat", providerInstanceId: "relay", modelId: "codex")
    for _ in 0..<95 { AutomaticCodexCompaction.recordResponse(for: scope, defaults: defaults) }
    let stream = AsyncThrowingStream<String, Error> { continuation in
        continuation.onTermination = { _ in probe.set("stream-ended") }
        continuation.yield("partial summary")
    }
    let consumeTask = Task<String, Error> {
        defer { probe.set("consumer-ended") }
        var text = ""
        for try await chunk in stream {
            try Task.checkCancellation()
            text += chunk
            probe.set("chunk-received")
        }
        return text
    }
    let watchdog = Task {
        defer { probe.set("watchdog-ended") }
        try? await Task.sleep(nanoseconds: 600 * 1_000_000_000)
    }
    let progress = CompactStreamProgress(overallLimit: 900, stallLimit: 120)
    let outer = Task { () -> SummaryTestOutcome in
        probe.set("is-compacting")
        AutomaticCodexCompaction.markAttempted(for: scope, now: 1_000, defaults: defaults)
        defer { probe.set("is-compacting", false) }
        do {
            _ = try await awaitSummaryConsumer(consumeTask, watchdog: watchdog, progress: progress)
            AutomaticCodexCompaction.resetSession(scope.sessionId, defaults: defaults)
            return .succeeded
        } catch is CancellationError {
            AutomaticCodexCompaction.clearAttempt(for: scope, defaults: defaults)
            return .cancelled
        } catch {
            return .failed
        }
    }
    for _ in 0..<1_000 {
        if probe.has("chunk-received") && probe.has("is-compacting") { break }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    check("Fake summary stream yields before suspending", probe.has("chunk-received") && probe.has("is-compacting"))
    let stoppedAt = Date()
    outer.cancel()
    let outcome = await outer.value
    check("Stop returns a cancelled outcome promptly", outcome == .cancelled && Date().timeIntervalSince(stoppedAt) < 2)
    check("Stop terminates the suspended stream and consumer", probe.has("stream-ended") && probe.has("consumer-ended"))
    check("Stop releases compaction state", !probe.has("is-compacting"))
    check("Stop preserves the due response count", AutomaticCodexCompaction.count(for: scope, defaults: defaults) == 95)
    check("Stop clears the attempted timestamp", AutomaticCodexCompaction.lastAttemptedAt(for: scope, defaults: defaults) == nil)
    for _ in 0..<1_000 {
        if probe.has("watchdog-ended") { break }
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
    check("Stop also retires the watchdog", probe.has("watchdog-ended"))

    let timedProgress = CompactStreamProgress(overallLimit: 900, stallLimit: 120)
    await timedProgress.recordBreach(.stalled(120))
    let timedConsumer = Task<String, Error> { throw CancellationError() }
    let timedWatchdog = Task {}
    do {
        _ = try await awaitSummaryConsumer(timedConsumer, watchdog: timedWatchdog, progress: timedProgress)
        check("Watchdog timeout must not succeed", false)
    } catch LLMError.transientError(let message) {
        check("Watchdog cancellation remains a timeout, not user cancellation", message == "the model stopped responding for 120s")
    } catch {
        check("Watchdog timeout keeps its classification", false)
    }
    defaults.removePersistentDomain(forName: suite)
    print("All summary consumer cancellation checks passed.")
}

let summaryChecksDone = DispatchSemaphore(value: 0)
Task.detached {
    await runSummaryCancellationChecks()
    summaryChecksDone.signal()
}
check("Summary cancellation checks finish within the offline deadline", summaryChecksDone.wait(timeout: .now() + 10) == .success)
