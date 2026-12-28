import Foundation
import CloudKit

/// The session list as one record in the user's own CloudKit *private* database. Only that
/// iCloud account can read it; nothing goes to a public database or any other server.
///
/// The Mac app writes it; the iPhone app and widget read it. The record lives in a custom zone so
/// the iPhone can use a database subscription (silent push on change), which the default zone
/// doesn't support.
///
/// Callers must make sure the process is entitled to `containerID` first: CloudKit traps
/// (crashes) when asked for a container that isn't in the code signature.
public enum CloudSnapshot {
    public static let containerID = "iCloud.local.claudetasksbar"
    public static let zoneID = CKRecordZone.ID(zoneName: "ClaudeTasks", ownerName: CKCurrentUserDefaultName)
    public static let recordID = CKRecord.ID(recordName: "current", zoneID: zoneID)
    public static let recordType = "Snapshot"

    public static var database: CKDatabase { CKContainer(identifier: containerID).privateCloudDatabase }

    /// Overwrites the one record with `snapshot`, creating the zone the first time.
    public static func upload(_ snapshot: Snapshot) async throws {
        let record = CKRecord(recordType: recordType, recordID: recordID)
        record["json"] = try JSONEncoder().encode(snapshot) as NSData
        record["updatedAt"] = (snapshot.updatedAt ?? Date()) as NSDate
        do {
            try await save(record)
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
            try await save(record)
        }
    }

    private static func save(_ record: CKRecord) async throws {
        // .allKeys doesn't compare change tags: the Mac is the only writer, its latest copy wins.
        let (results, _) = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
        if case .failure(let error)? = results[record.recordID] { throw error }
    }

    /// The latest snapshot, or nil if the Mac hasn't uploaded one yet.
    public static func fetch() async throws -> Snapshot? {
        do {
            let record = try await database.record(for: recordID)
            guard let data = record["json"] as? Data else { return nil }
            var snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
            snapshot.updatedAt = snapshot.updatedAt ?? (record["updatedAt"] as? Date) ?? record.modificationDate
            return snapshot
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            return nil
        }
    }
}
