import Foundation

enum AutomaticCodexResponsePurpose {
    case mainAgent
    case compaction
    case title
    case modelUse
}

struct AutomaticCodexCompactionScope: Hashable {
    let sessionId: String
    let providerInstanceId: String
    let modelId: String

    var sessionStorageKey: String {
        Data(sessionId.utf8).base64EncodedString()
    }

    var storageKey: String {
        Data("\(sessionId)\u{0}\(providerInstanceId)\u{0}\(modelId)".utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

struct AutomaticCodexCompactionRequest {
    let scope: AutomaticCodexCompactionScope
    let providerType: String
    let credentialType: String
    let customBaseURL: String?
}

enum AutomaticCodexCompaction {
    static let enabledKey = "automaticCodexCompaction.enabled"
    static let thresholdKey = "automaticCodexCompaction.threshold"
    static let modelEntryIdKey = "automaticCodexCompaction.modelEntryId"
    static let defaultThreshold = 80
    static let minimumThreshold = 10
    static let maximumThreshold = 95
    static let retryCooldown: TimeInterval = 60

    static func clampedThreshold(_ value: Int) -> Int {
        min(max(value, minimumThreshold), maximumThreshold)
    }

    static func isCodexResponseProvider(providerType: String, credentialType: String, customBaseURL: String?) -> Bool {
        if providerType == "openAIResponses" { return true }
        return providerType == "openAI" && credentialType == "oauth" && customBaseURL == nil
    }

    static func shouldCountResponse(providerType: String, credentialType: String, customBaseURL: String?, stopReason: AgentStopReason?, hasContent: Bool, interrupted: Bool = false, synthetic: Bool = false, purpose: AutomaticCodexResponsePurpose = .mainAgent) -> Bool {
        let completed = stopReason == .endTurn || stopReason == .toolUse
        return completed && hasContent && !interrupted && !synthetic && purpose == .mainAgent && isCodexResponseProvider(
            providerType: providerType,
            credentialType: credentialType,
            customBaseURL: customBaseURL
        )
    }

    static func count(for scope: AutomaticCodexCompactionScope, defaults: UserDefaults = .standard) -> Int {
        max(0, defaults.integer(forKey: counterKey(for: scope)))
    }

    @discardableResult
    static func recordResponse(for scope: AutomaticCodexCompactionScope, defaults: UserDefaults = .standard) -> Int {
        let next = count(for: scope, defaults: defaults) + 1
        defaults.set(next, forKey: counterKey(for: scope))
        return next
    }

    static func lastAttemptedAt(for scope: AutomaticCodexCompactionScope, defaults: UserDefaults = .standard) -> TimeInterval? {
        let key = attemptKey(for: scope)
        guard defaults.object(forKey: key) != nil else { return nil }
        return defaults.double(forKey: key)
    }

    static func markAttempted(for scope: AutomaticCodexCompactionScope, now: TimeInterval = Date().timeIntervalSince1970, defaults: UserDefaults = .standard) {
        defaults.set(now, forKey: attemptKey(for: scope))
    }

    static func clearAttempt(for scope: AutomaticCodexCompactionScope, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: attemptKey(for: scope))
    }

    static func shouldAttempt(enabled: Bool, threshold: Int, count: Int, lastAttemptedAt: TimeInterval?, now: TimeInterval = Date().timeIntervalSince1970) -> Bool {
        guard enabled, count >= clampedThreshold(threshold) else { return false }
        guard let lastAttemptedAt else { return true }
        return now < lastAttemptedAt || now - lastAttemptedAt >= retryCooldown
    }

    static func reset(for scope: AutomaticCodexCompactionScope, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: counterKey(for: scope))
        defaults.removeObject(forKey: attemptKey(for: scope))
    }

    /// A summary replaces the conversation history for every model, not only
    /// the model that happened to trigger it. Other conversations are untouched.
    static func resetSession(_ sessionId: String, defaults: UserDefaults = .standard) {
        let key = Data(sessionId.utf8).base64EncodedString()
        let prefixes = ["automaticCodexCompaction.count.\(key).", "automaticCodexCompaction.attempt.\(key)."]
        for storedKey in defaults.dictionaryRepresentation().keys
            where prefixes.contains(where: { storedKey.hasPrefix($0) }) {
            defaults.removeObject(forKey: storedKey)
        }
    }

    private static func counterKey(for scope: AutomaticCodexCompactionScope) -> String {
        "automaticCodexCompaction.count.\(scope.sessionStorageKey).\(scope.storageKey)"
    }

    private static func attemptKey(for scope: AutomaticCodexCompactionScope) -> String {
        "automaticCodexCompaction.attempt.\(scope.sessionStorageKey).\(scope.storageKey)"
    }
}
