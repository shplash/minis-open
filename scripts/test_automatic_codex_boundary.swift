import Foundation

enum BoundaryTestRole { case user, assistant }
enum BoundaryTestPart { case text(String), toolResult }
struct BoundaryTestMessage {
    let dbMessageId: String?
    let role: BoundaryTestRole
    let parts: [BoundaryTestPart]
}

let completedUser = BoundaryTestMessage(dbMessageId: "old-user", role: .user, parts: [.text("Earlier instruction")])
let completedAssistant = BoundaryTestMessage(dbMessageId: "old-assistant", role: .assistant, parts: [.text("Completed reply")])
let pendingPrompt = BoundaryTestMessage(dbMessageId: "pending-prompt", role: .user, parts: [.text("DISTINCTIVE UNSENT INSTRUCTION")])
let pendingNudge = BoundaryTestMessage(dbMessageId: "pending-nudge", role: .user, parts: [.text("Follow-up instruction")])
let pendingHistory = [completedUser, completedAssistant, pendingPrompt, pendingNudge]
check("Next-send boundary is the completed assistant, not the new prompt", selectedAutomaticBoundary(pendingHistory) == "old-assistant")
let boundaryIndex = pendingHistory.firstIndex { $0.dbMessageId == selectedAutomaticBoundary(pendingHistory) }!
let summarizedPrefix = Array(pendingHistory[...boundaryIndex])
let protectedSuffix = Array(pendingHistory.dropFirst(boundaryIndex + 1))
check("Pending prompts stay strictly after the inclusive marker", protectedSuffix.map(\.dbMessageId) == ["pending-prompt", "pending-nudge"])
check("Pending instructions never enter the summary prefix", !summarizedPrefix.contains { $0.dbMessageId == "pending-prompt" || $0.dbMessageId == "pending-nudge" })
let requestWithoutWarmup = ["SUMMARY"] + protectedSuffix.flatMap { message in
    message.parts.compactMap { part -> String? in
        if case .text(let text) = part { return text }
        return nil
    }
}
check("Dropping every optional prefix row still keeps the pending prompt verbatim", requestWithoutWarmup == ["SUMMARY", "DISTINCTIVE UNSENT INSTRUCTION", "Follow-up instruction"])
let pairedToolResult = BoundaryTestMessage(dbMessageId: "tool-results", role: .user, parts: [.toolResult])
check("Completed tool batch boundary includes its persisted result carrier", selectedAutomaticBoundary([completedUser, completedAssistant, pairedToolResult, pendingPrompt]) == "tool-results")
check("A conversation with no completed prefix skips automatic compaction", selectedAutomaticBoundary([pendingPrompt, pendingNudge]) == nil)
check("Empty history has no automatic boundary", selectedAutomaticBoundary([]) == nil)
let unpersistedAssistant = BoundaryTestMessage(dbMessageId: nil, role: .assistant, parts: [.text("Not stored yet")])
check("An unpersisted latest response cannot fall back to a pending prompt", selectedAutomaticBoundary([completedAssistant, unpersistedAssistant, pendingPrompt]) == nil)
print("All automatic compaction boundary-selection checks passed.")
