#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
python3 - "$ROOT" "$TMP/main.swift" <<'PY'
from pathlib import Path
import sys
root, output = Path(sys.argv[1]), Path(sys.argv[2])
source = (root / "src/ios/Providers/AgentProvider.swift").read_text()
# Compile the production terminal-reason enum, not a test-only duplicate.
stop_reason = "enum AgentStopReason" + source.split("enum AgentStopReason", 1)[1].split("\n}", 1)[0] + "\n}\n"
policy = (root / "src/ios/Agent/Chat/AutomaticCodexCompaction.swift").read_text()
tests = (root / "scripts/test_automatic_codex_compaction.swift").read_text()
models = (root / "src/ios/Agent/Chat/ChatStoreModels.swift").read_text()
marker = "struct CompactMarker" + models.split("struct CompactMarker", 1)[1].split("\n}", 1)[0] + "\n}\n"
marker_source = (root / "src/ios/Agent/Chat/ChatStore+CompactMarkers.swift").read_text()
insert = "    @discardableResult\n    func insertCompactMarker" + marker_source.split("    func insertCompactMarker", 1)[1].split("\n    /// Rewrite", 1)[0]
harness = """
final class MarkerPersistenceHarness {
    var db: OpaquePointer?
    var dirtyIds: Set<String> = []
    func markDirty(recordType: String, recordId: String) { dirtyIds.insert(recordId) }
""" + insert + "\n}\n"
marker_tests = (root / "scripts/test_compact_marker_persistence.swift").read_text()
compaction_source = (root / "src/ios/Agent/Chat/AIChatViewModel+Compaction.swift").read_text()
boundary = "let historyBoundary = agentHistory.last { message in" + compaction_source.split("let historyBoundary = agentHistory.last { message in", 1)[1].split("\n        guard let anchor", 1)[0]
boundary_function = "\nfunc selectedAutomaticBoundary(_ agentHistory: [BoundaryTestMessage]) -> String? {\n" + boundary + "\nreturn historyBoundary?.dbMessageId\n}\n"
boundary_tests = (root / "scripts/test_automatic_codex_boundary.swift").read_text()
output.write_text(stop_reason + policy + tests + marker + harness + marker_tests + boundary_function + boundary_tests)
PY
swift -swift-version 5 "$TMP/main.swift"
python3 "$ROOT/scripts/test_automatic_codex_compaction_source.py"
