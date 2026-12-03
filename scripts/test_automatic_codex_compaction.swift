import Foundation

func check(_ name: String, _ condition: @autoclosure () -> Bool) {
    guard condition() else {
        fputs("FAIL: \(name)\n", stderr)
        exit(1)
    }
    print("PASS: \(name)")
}

let suite = "AutomaticCodexCompactionTests.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
let reopenedDefaults = UserDefaults(suiteName: suite)!
let first = AutomaticCodexCompactionScope(sessionId: "chat-a", providerInstanceId: "xingchi-a", modelId: "codex-model")
let otherModel = AutomaticCodexCompactionScope(sessionId: "chat-a", providerInstanceId: "xingchi-a", modelId: "other-model")
let otherProvider = AutomaticCodexCompactionScope(sessionId: "chat-a", providerInstanceId: "provider-b", modelId: "codex-model")
let otherChat = AutomaticCodexCompactionScope(sessionId: "chat-b", providerInstanceId: "xingchi-a", modelId: "codex-model")

check("Responses-compatible provider qualifies", AutomaticCodexCompaction.isCodexResponseProvider(providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: "https://relay.example"))
check("Official Codex OAuth qualifies", AutomaticCodexCompaction.isCodexResponseProvider(providerType: "openAI", credentialType: "oauth", customBaseURL: nil))
check("Unrelated provider is ignored", !AutomaticCodexCompaction.isCodexResponseProvider(providerType: "anthropic", credentialType: "apiKey", customBaseURL: nil))
check("OpenAI chat-completions API key is ignored", !AutomaticCodexCompaction.isCodexResponseProvider(providerType: "openAI", credentialType: "apiKey", customBaseURL: nil))
check("Custom OpenAI OAuth relay is ignored", !AutomaticCodexCompaction.isCodexResponseProvider(providerType: "openAI", credentialType: "oauth", customBaseURL: "https://relay.example"))
check("Failed requests are ignored", !AutomaticCodexCompaction.shouldCountResponse(providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: nil, stopReason: nil, hasContent: true, synthetic: false))
check("Synthetic internal tool streams are ignored", !AutomaticCodexCompaction.shouldCountResponse(providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: nil, stopReason: .endTurn, hasContent: true, synthetic: true))
check("Compaction model responses are excluded from counters", !AutomaticCodexCompaction.shouldCountResponse(providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: nil, stopReason: .endTurn, hasContent: true, synthetic: false, purpose: .compaction))
check("Successful Codex responses count", AutomaticCodexCompaction.shouldCountResponse(providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: nil, stopReason: .endTurn, hasContent: true, synthetic: false))
for reason in [AgentStopReason.maxTokens, .refusal] {
    check("Truncation and refusal do not count: \(reason)", !AutomaticCodexCompaction.shouldCountResponse(providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: nil, stopReason: reason, hasContent: true))
}
check("Empty terminal output does not count", !AutomaticCodexCompaction.shouldCountResponse(providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: nil, stopReason: .endTurn, hasContent: false))
check("Terminal followed by interruption does not count", !AutomaticCodexCompaction.shouldCountResponse(providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: nil, stopReason: .endTurn, hasContent: true, interrupted: true))
check("Tool-only completed response counts", AutomaticCodexCompaction.shouldCountResponse(providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: nil, stopReason: .toolUse, hasContent: true))
for purpose in [AutomaticCodexResponsePurpose.title, .modelUse] {
    check("Auxiliary purpose is excluded: \(purpose)", !AutomaticCodexCompaction.shouldCountResponse(providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: nil, stopReason: .endTurn, hasContent: true, purpose: purpose))
}
check("Default threshold is 80", AutomaticCodexCompaction.defaultThreshold == 80)
check("Threshold range clamps to 10 through 95", AutomaticCodexCompaction.clampedThreshold(1) == 10 && AutomaticCodexCompaction.clampedThreshold(100) == 95)
check("No compaction before selected threshold", !AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 12, count: 11, lastAttemptedAt: nil))
check("Compaction triggers at selected threshold", AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 12, count: 12, lastAttemptedAt: nil))
check("Disabled setting prevents compaction", !AutomaticCodexCompaction.shouldAttempt(enabled: false, threshold: 12, count: 12, lastAttemptedAt: nil))
let attemptTime: TimeInterval = 1_000
check("Prior failure does not cause tight retry", !AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 12, count: 12, lastAttemptedAt: attemptTime, now: attemptTime))
check("Additional responses do not bypass cooldown", !AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 12, count: 100, lastAttemptedAt: attemptTime, now: attemptTime + 59))
check("Retry needs time, not another successful response", AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 12, count: 12, lastAttemptedAt: attemptTime, now: attemptTime + 60))
check("Clock rollback does not strand a due attempt", AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 12, count: 12, lastAttemptedAt: attemptTime, now: attemptTime - 1))
check("Legacy count-based attempt expires safely", AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 80, count: 80, lastAttemptedAt: 80, now: attemptTime))
check("Provider and model counters stay isolated", AutomaticCodexCompaction.count(for: first, defaults: defaults) == 0 && AutomaticCodexCompaction.count(for: otherModel, defaults: defaults) == 0 && AutomaticCodexCompaction.count(for: otherProvider, defaults: defaults) == 0 && AutomaticCodexCompaction.count(for: otherChat, defaults: defaults) == 0)
check("Response counter increments once", AutomaticCodexCompaction.recordResponse(for: first, defaults: defaults) == 1)
check("Response count persists after reopening defaults", AutomaticCodexCompaction.count(for: first, defaults: reopenedDefaults) == 1)
check("Other conversations remain isolated", AutomaticCodexCompaction.count(for: otherChat, defaults: reopenedDefaults) == 0)
AutomaticCodexCompaction.markAttempted(for: first, now: attemptTime, defaults: defaults)
check("Attempt timestamp persists after reopening defaults", AutomaticCodexCompaction.lastAttemptedAt(for: first, defaults: reopenedDefaults) == attemptTime)
AutomaticCodexCompaction.clearAttempt(for: first, defaults: defaults)
check("Cancellation clears only the attempt, not the due count", AutomaticCodexCompaction.count(for: first, defaults: reopenedDefaults) == 1 && AutomaticCodexCompaction.lastAttemptedAt(for: first, defaults: reopenedDefaults) == nil)
AutomaticCodexCompaction.reset(for: first, defaults: defaults)
check("Successful compaction clears count and attempt", AutomaticCodexCompaction.count(for: first, defaults: reopenedDefaults) == 0 && AutomaticCodexCompaction.lastAttemptedAt(for: first, defaults: reopenedDefaults) == nil)

AutomaticCodexCompaction.recordResponse(for: first, defaults: defaults)
AutomaticCodexCompaction.recordResponse(for: otherModel, defaults: defaults)
AutomaticCodexCompaction.recordResponse(for: otherProvider, defaults: defaults)
AutomaticCodexCompaction.recordResponse(for: otherChat, defaults: defaults)
AutomaticCodexCompaction.markAttempted(for: otherModel, now: attemptTime, defaults: defaults)
AutomaticCodexCompaction.markAttempted(for: otherChat, now: attemptTime, defaults: defaults)
AutomaticCodexCompaction.resetSession("chat-a", defaults: defaults)
check("A successful summary resets all models in that conversation", AutomaticCodexCompaction.count(for: first, defaults: reopenedDefaults) == 0 && AutomaticCodexCompaction.count(for: otherModel, defaults: reopenedDefaults) == 0 && AutomaticCodexCompaction.count(for: otherProvider, defaults: reopenedDefaults) == 0 && AutomaticCodexCompaction.lastAttemptedAt(for: otherModel, defaults: reopenedDefaults) == nil)
check("Compaction preserves other conversations", AutomaticCodexCompaction.count(for: otherChat, defaults: reopenedDefaults) == 1 && AutomaticCodexCompaction.lastAttemptedAt(for: otherChat, defaults: reopenedDefaults) == attemptTime)
for threshold in [80, 95] {
    AutomaticCodexCompaction.reset(for: first, defaults: defaults)
    for _ in 0..<threshold {
        AutomaticCodexCompaction.recordResponse(for: first, defaults: defaults)
    }
    AutomaticCodexCompaction.markAttempted(for: first, now: attemptTime, defaults: defaults)
    check("Failure retains the due count at \(threshold)", AutomaticCodexCompaction.count(for: first, defaults: reopenedDefaults) == threshold)
    check("Restart respects cooldown at \(threshold)", !AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: threshold, count: AutomaticCodexCompaction.count(for: first, defaults: reopenedDefaults), lastAttemptedAt: AutomaticCodexCompaction.lastAttemptedAt(for: first, defaults: reopenedDefaults), now: attemptTime + 59))
    check("Restart recovers without another success at \(threshold)", AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: threshold, count: AutomaticCodexCompaction.count(for: first, defaults: reopenedDefaults), lastAttemptedAt: AutomaticCodexCompaction.lastAttemptedAt(for: first, defaults: reopenedDefaults), now: attemptTime + 60))
    for _ in threshold..<100 {
        AutomaticCodexCompaction.recordResponse(for: first, defaults: defaults)
    }
    check("Provider ceiling does not strand compaction at \(threshold)", AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: threshold, count: 100, lastAttemptedAt: attemptTime, now: attemptTime + 60))
    AutomaticCodexCompaction.clearAttempt(for: first, defaults: defaults)
    check("Cancellation allows retry at unchanged count \(threshold)", AutomaticCodexCompaction.count(for: first, defaults: reopenedDefaults) == 100 && AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: threshold, count: 100, lastAttemptedAt: AutomaticCodexCompaction.lastAttemptedAt(for: first, defaults: reopenedDefaults), now: attemptTime))
}
let snapshot = AutomaticCodexCompactionRequest(scope: first, providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: "https://relay.example")
check("Request snapshot keeps its instance and model after a selection change", snapshot.scope == first && snapshot.scope != otherModel && snapshot.scope != otherProvider)
check("Counter keys cannot collide across separated components", first.storageKey != AutomaticCodexCompactionScope(sessionId: "chat-a", providerInstanceId: "xingchi", modelId: "a\u{0}codex-model").storageKey)

defaults.removePersistentDomain(forName: suite)
print("All automatic compaction policy checks passed.")
