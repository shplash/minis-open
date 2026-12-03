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
output.write_text(stop_reason + policy + tests)
PY
swift -swift-version 5 "$TMP/main.swift"
python3 "$ROOT/scripts/test_automatic_codex_compaction_source.py"
