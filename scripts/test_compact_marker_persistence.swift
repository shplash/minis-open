import Foundation
import SQLite3

struct MarkerTestLogger {
    func error(_ message: String) {}
}

let iCloudLogger = MarkerTestLogger()

func markerFixture(_ id: String) -> CompactMarker {
    CompactMarker(id: id, sessionId: "chat-a", summary: "SUMMARY", firstKeptSortOrder: 3,
                  compactedCount: 2, createdAt: Date(timeIntervalSince1970: 1_000),
                  uiBoundarySortOrder: 3, boundaryMessageId: nil, firstKeptMessageId: nil,
                  lastCompactedMessageId: "old-assistant", version: 2)
}

let markerDBPath = (NSTemporaryDirectory() as NSString).appendingPathComponent("CompactMarkerTests-\(UUID().uuidString).sqlite")
let markerStore = MarkerPersistenceHarness()
check("Marker database opens", sqlite3_open(markerDBPath, &markerStore.db) == SQLITE_OK)
check("Marker schema creates", sqlite3_exec(markerStore.db, "CREATE TABLE compact_markers (id TEXT PRIMARY KEY, session_id TEXT, summary TEXT, first_kept_sort_order INTEGER, compacted_count INTEGER, created_at REAL, ui_boundary_sort_order INTEGER, boundary_message_id TEXT, first_kept_message_id TEXT, last_compacted_message_id TEXT, version INTEGER)", nil, nil, nil) == SQLITE_OK)
check("Marker insertion confirms a completed SQLite write", markerStore.insertCompactMarker(markerFixture("marker-ok")))
check("Successful marker is queued for synchronization", markerStore.dirtyIds == ["marker-ok"])
check("Duplicate marker insertion reports failure", !markerStore.insertCompactMarker(markerFixture("marker-ok")))
check("Rejected marker does not add dirty records", markerStore.dirtyIds == ["marker-ok"])
check("Marker database closes without leaked statements", sqlite3_close(markerStore.db) == SQLITE_OK)
markerStore.db = nil
markerStore.dirtyIds.removeAll()
check("Marker database reopens", sqlite3_open(markerDBPath, &markerStore.db) == SQLITE_OK)
var markerStmt: OpaquePointer?
check("Persisted marker query prepares", sqlite3_prepare_v2(markerStore.db, "SELECT summary, last_compacted_message_id, version FROM compact_markers WHERE id = 'marker-ok'", -1, &markerStmt, nil) == SQLITE_OK)
check("Marker survives reopening", sqlite3_step(markerStmt) == SQLITE_ROW)
check("Marker summary and boundary survive reopening", String(cString: sqlite3_column_text(markerStmt, 0)!) == "SUMMARY" && String(cString: sqlite3_column_text(markerStmt, 1)!) == "old-assistant" && sqlite3_column_int(markerStmt, 2) == 2)
sqlite3_finalize(markerStmt)
check("Read-only failure injection enables", sqlite3_exec(markerStore.db, "PRAGMA query_only = ON", nil, nil, nil) == SQLITE_OK)
check("Read-only marker write reports failure", !markerStore.insertCompactMarker(markerFixture("marker-readonly")))
check("Read-only failure is not queued for synchronization", markerStore.dirtyIds.isEmpty)
check("Writable database restores", sqlite3_exec(markerStore.db, "PRAGMA query_only = OFF", nil, nil, nil) == SQLITE_OK)
check("Recovery after rejected marker write succeeds", markerStore.insertCompactMarker(markerFixture("marker-recovered")))
check("Schema removal for prepare failure succeeds", sqlite3_exec(markerStore.db, "DROP TABLE compact_markers", nil, nil, nil) == SQLITE_OK)
check("Missing-schema marker preparation reports failure", !markerStore.insertCompactMarker(markerFixture("marker-no-schema")))
check("Failed prepare does not mark a nonexistent record dirty", markerStore.dirtyIds == ["marker-recovered"])
check("All failed insertion statements finalize", sqlite3_close(markerStore.db) == SQLITE_OK)
markerStore.db = nil
try FileManager.default.removeItem(atPath: markerDBPath)
print("All compact marker persistence checks passed.")
