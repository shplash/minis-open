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
check("No compaction before selected threshold", !AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 12, count: 11, lastAttemptedCount: nil))
check("Compaction triggers at selected threshold", AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 12, count: 12, lastAttemptedCount: nil))
check("Disabled setting prevents compaction", !AutomaticCodexCompaction.shouldAttempt(enabled: false, threshold: 12, count: 12, lastAttemptedCount: nil))
check("Prior failure does not cause tight retry", !AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 12, count: 12, lastAttemptedCount: 12))
check("Failure backoff defers retries", !AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 12, count: 21, lastAttemptedCount: 12))
check("A later response permits a new attempt after backoff", AutomaticCodexCompaction.shouldAttempt(enabled: true, threshold: 12, count: 22, lastAttemptedCount: 12))
check("Provider and model counters stay isolated", AutomaticCodexCompaction.count(for: first, defaults: defaults) == 0 && AutomaticCodexCompaction.count(for: otherModel, defaults: defaults) == 0 && AutomaticCodexCompaction.count(for: otherProvider, defaults: defaults) == 0 && AutomaticCodexCompaction.count(for: otherChat, defaults: defaults) == 0)
check("Response counter increments once", AutomaticCodexCompaction.recordResponse(for: first, defaults: defaults) == 1)
check("Response count persists after reopening defaults", AutomaticCodexCompaction.count(for: first, defaults: reopenedDefaults) == 1)
check("Other conversations remain isolated", AutomaticCodexCompaction.count(for: otherChat, defaults: reopenedDefaults) == 0)
AutomaticCodexCompaction.markAttempted(for: first, count: 1, defaults: defaults)
check("Attempt marker persists after reopening defaults", AutomaticCodexCompaction.lastAttemptedCount(for: first, defaults: reopenedDefaults) == 1)
AutomaticCodexCompaction.reset(for: first, defaults: defaults)
check("Successful compaction clears count and attempt", AutomaticCodexCompaction.count(for: first, defaults: reopenedDefaults) == 0 && AutomaticCodexCompaction.lastAttemptedCount(for: first, defaults: reopenedDefaults) == nil)

AutomaticCodexCompaction.recordResponse(for: first, defaults: defaults)
AutomaticCodexCompaction.recordResponse(for: otherModel, defaults: defaults)
AutomaticCodexCompaction.recordResponse(for: otherProvider, defaults: defaults)
AutomaticCodexCompaction.recordResponse(for: otherChat, defaults: defaults)
AutomaticCodexCompaction.markAttempted(for: otherModel, count: 1, defaults: defaults)
AutomaticCodexCompaction.resetSession("chat-a", defaults: defaults)
check("A successful summary resets all models in that conversation", AutomaticCodexCompaction.count(for: first, defaults: reopenedDefaults) == 0 && AutomaticCodexCompaction.count(for: otherModel, defaults: reopenedDefaults) == 0 && AutomaticCodexCompaction.count(for: otherProvider, defaults: reopenedDefaults) == 0 && AutomaticCodexCompaction.lastAttemptedCount(for: otherModel, defaults: reopenedDefaults) == nil)
check("Compaction preserves other conversations", AutomaticCodexCompaction.count(for: otherChat, defaults: reopenedDefaults) == 1)
let snapshot = AutomaticCodexCompactionRequest(scope: first, providerType: "openAIResponses", credentialType: "apiKey", customBaseURL: "https://relay.example")
check("Request snapshot keeps its instance and model after a selection change", snapshot.scope == first && snapshot.scope != otherModel && snapshot.scope != otherProvider)
check("Counter keys cannot collide across separated components", first.storageKey != AutomaticCodexCompactionScope(sessionId: "chat-a", providerInstanceId: "xingchi", modelId: "a\u{0}codex-model").storageKey)

defaults.removePersistentDomain(forName: suite)
print("All automatic compaction policy checks passed.")
