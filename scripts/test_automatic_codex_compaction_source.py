from pathlib import Path

root = Path(__file__).resolve().parents[1]
policy = (root / "src/ios/Agent/Chat/AutomaticCodexCompaction.swift").read_text()
loop = (root / "src/ios/Agent/Chat/AIChatViewModel+AgentLoop.swift").read_text()
compact = (root / "src/ios/Agent/Chat/AIChatViewModel+Compaction.swift").read_text()
settings = (root / "src/ios/Views/Settings/SettingsSheet.swift").read_text()
messages = (root / "src/ios/Agent/Chat/ChatStoreModels.swift").read_text()
slash = (root / "src/ios/Agent/Chat/AIChatViewModel+SlashCommands.swift").read_text()
pbx = (root / "src/ios/Minis.xcodeproj/project.pbxproj").read_text()
workflow = (root / ".github/workflows/automatic-codex-compaction-ipa.yml").read_text()
markers = (root / "src/ios/Agent/Chat/ChatStore+CompactMarkers.swift").read_text()
fallback = (root / "src/ios/Agent/Chat/AIChatViewModel+Fallback.swift").read_text()
background = (root / "src/ios/Agent/Chat/AIChatViewModel+BackgroundTask.swift").read_text()
compact_wrapper = compact.split("func compactBefore(", 1)[1].split("private func performCompactBefore", 1)[0]
marker_insert = markers.split("func insertCompactMarker", 1)[1].split("    /// Rewrite", 1)[0]

checks = {
    "response counters scope session, provider instance, and model": all(
        token in policy for token in ("sessionId", "providerInstanceId", "modelId")
    ),
    "counters persist through UserDefaults": "defaults.set(next, forKey: counterKey(for: scope))" in policy,
    "Codex Responses and official OAuth are distinguished": all(
        token in policy for token in ('providerType == "openAIResponses"', 'credentialType == "oauth"', "customBaseURL == nil")
    ),
    "responses from other providers are excluded": 'providerType == "openAI" && credentialType == "oauth"' in policy,
    "terminal success, content, interruption and purpose checks are wired": all(
        token in policy for token in ("stopReason == .endTurn || stopReason == .toolUse", "completed && hasContent && !interrupted && !synthetic", "purpose == .mainAgent")
    ) and "result: streamResult" in loop,
    "one accepted logical loop result is counted after retries": loop.count("recordAutomaticCodexResponse(") == 1 and loop.index("let streamResult: StreamResult") < loop.index("recordAutomaticCodexResponse("),
    "local preset tool streams are marked synthetic": "let usedSyntheticToolStream = presetToolStream != nil" in loop,
    "due compaction uses the existing safe boundary and bubble rotation": loop.index("if pendingModelSwitch") < loop.index("await runAutomaticCodexCompaction(for: scope)") < loop.index("let fresh = ChatMessage(role: .assistant") < loop.index("let stream: AsyncThrowingStream"),
    "automatic attempt is persisted before compaction": compact.index("markAttempted(for: scope") < compact.index("let outcome = await compactBefore(anchor.id, allowDuringProcessing: true, historyBoundaryId: boundaryId)"),
    "automatic count resets only when compaction succeeds": compact_wrapper.index("guard sessionId == compactSessionId") < compact_wrapper.index("AutomaticCodexCompaction.resetSession(compactSessionId)") and "cachedLatestMarker?.id != previousMarkerId" in compact_wrapper,
    "failed compaction retains a time-based due state": "static let retryCooldown: TimeInterval = 60" in policy and "now - lastAttemptedAt >= retryCooldown" in policy and "retryIntervalAfterFailure" not in policy,
    "cancellation clears the automatic attempt without clearing counts": "if outcome == .cancelled || Task.isCancelled || userDidCancel {\n            AutomaticCodexCompaction.clearAttempt(for: scope" in compact and "throw CancellationError()" in compact,
    "retry switches on provider-entry identity even with the same model": "entry.id != checkedEntryId || entry.model.id != currentProvider.model.id" in fallback and fallback.index("currentProvider = newProvider") < fallback.index("onRequestStart?(checkedEntryId)"),
    "clearing history resets only that session's automatic state": "if let sessionId {\n            AutomaticCodexCompaction.resetSession(sessionId)" in background,
    "marker persistence reports SQLite failures before sync success": "-> Bool" in marker_insert and marker_insert.index("guard sqlite3_step(stmt) == SQLITE_DONE") < marker_insert.index('markDirty(recordType: "CompactMarker"') and "defer { sqlite3_finalize(stmt) }" in marker_insert,
    "failed marker storage cannot update the cached marker": compact.index("guard await ChatStore.shared.insertCompactMarker(marker) else {") < compact.index("self.cachedLatestMarker = marker") and "Compaction failed: could not save the summary." in compact,
    "selected model reaches the existing splitting summary path": all(
        token in compact for token in ("modelOverride: selected", "modelOverride: modelOverride", "generateCompactSummaryOnce(")
    ),
    "selected compaction model does not adopt fallback as chat model": "if idx > 0, modelOverride == nil {\n                    noteEffectiveEntry" in compact,
    "deleted or unavailable selection falls back safely": "let selectedUnavailable = !selectedId.isEmpty && selected == nil" in compact and "falling back to the conversation model." in compact,
    "summary generation is awaited before returning the summary": "let summary = try await generateCompactSummaryOnce(" in compact,
    "request identity is captured at dispatch, not after a mutable selection": "request: automaticCodexRequestSnapshot" in loop and loop.count("onRequestStart: recordRequestStart") == 6 and "providerType: request.providerType" in compact,
    "successful compaction resets all scopes in the same session": "AutomaticCodexCompaction.resetSession(compactSessionId)" in compact,
    "pending user prompts remain outside an explicit persisted boundary": "historyBoundaryId: boundaryId" in compact and "var firstKeptMessageId: String? = historyBoundaryId" in compact and "$0.role == .assistant && !$0.isCompactedHistory" in compact,
    "manual compact slash command remains wired": 'case "compact":\n            compactAll()' in slash,
    "settings and source are included in the Xcode app target": "AutomaticCodexCompaction.swift in Sources" in pbx,
    "Stop forwards cancellation to the unstructured summary consumer": "responseText = try await withTaskCancellationHandler {" in compact and "} onCancel: {\n                consumeTask.cancel()\n                watchdog.cancel()" in compact,
    "summary consumer cancellation is checked before accepting output": "let text = try await consumeTask.value\n                try Task.checkCancellation()\n                return text" in compact,
    "summary watchdog retires on every exit without losing timeout classification": "defer { watchdog.cancel() }" in compact and compact.index("await progress.recordBreach(breach)") < compact.index("await MainActor.run { consumeTask.cancel() }") and "if let breach = await progress.breachReason()" in compact,
    "CI provisions the separate ELF linker without replacing Apple clang": "brew install ninja llvm lld libarchive" in workflow and 'echo "$LLD_BIN" >> "$GITHUB_PATH"' in workflow and "ld.lld --version" in workflow,
    "feature branch workflow runs policy tests and packages an IPA": "feature/automatic-codex-compaction" in workflow and "test_automatic_codex_compaction.sh" in workflow and "Minis-unsigned.ipa" in workflow,
}

failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(f"{'PASS' if passed else 'FAIL'}: {name}")
if failed:
    raise SystemExit(f"{len(failed)} source integration checks failed")
print(f"All {len(checks)} source integration checks passed.")
