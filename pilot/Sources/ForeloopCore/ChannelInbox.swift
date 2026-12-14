import Foundation
import SQLite3

extension ChannelStore {
    public struct InboxEntry: Identifiable, Equatable, Sendable {
        public enum Kind: String, Sendable { case assignment, update }
        public let id: Int64
        public let kind: Kind
        public let text: String
        public let date: Date
        public let acknowledged: Bool
    }

    func createInboxTable(_ db: Database) throws {
        let exists = try db.rows("SELECT 1 FROM sqlite_master WHERE type='table' AND name='channel_inbox'", []) { _ in true }
        guard exists.isEmpty else { return }
        try db.execute("BEGIN IMMEDIATE")
        do {
            try db.execute("""
                CREATE TABLE IF NOT EXISTS channel_inbox (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, channel TEXT NOT NULL REFERENCES channels(id),
                    recipient TEXT NOT NULL, kind TEXT NOT NULL, subject TEXT NOT NULL, date REAL NOT NULL,
                    acknowledged INTEGER NOT NULL DEFAULT 0, UNIQUE(channel,recipient,kind,subject))
                """)
            // Bring existing open assignments into their owners' inboxes once, in the same schema transaction.
            try db.execute("""
                INSERT OR IGNORE INTO channel_inbox(channel,recipient,kind,subject,date)
                SELECT t.channel,t.agent,'assignment',t.id,t.created FROM channel_tickets t
                JOIN channel_members m ON m.channel=t.channel AND m.agent=t.agent WHERE t.state != ? ORDER BY t.created,t.rowid
                """, [.text(Ticket.State.done.rawValue)])
            try db.execute("COMMIT")
        } catch { try? db.execute("ROLLBACK"); throw error }
    }

    func deliverAssignment(_ ticket: String, recipient: UUID, channel: Channel, db: Database) throws {
        try db.execute("""
            INSERT INTO channel_inbox(channel,recipient,kind,subject,date)
            SELECT channel,agent,'assignment',id,created FROM channel_tickets WHERE id=? AND agent=? AND channel=?
            """, [.text(ticket), .text(recipient.uuidString), .text(channel.id.uuidString)])
        guard sqlite3_changes(db.handle) == 1 else { throw StoreError.unavailable }
    }

    /// Send an existing completed result as data to the member chosen by the user. Its text is never parsed for mentions.
    public func sendRunResult(_ runID: UUID, to recipient: UUID, in channel: Channel) throws {
        try withDatabase { db in
            let keys: [Database.Value] = [.text(recipient.uuidString), .text(runID.uuidString), .text(channel.id.uuidString), .text(channel.projectPath)]
            let sql = """
                FROM channel_runs r JOIN channels c ON c.id=r.channel JOIN channel_members m ON m.channel=c.id
                WHERE m.agent=? AND r.id=? AND c.id=? AND c.project=? AND r.state='Completed' AND length(r.reply)>0
                """
            try db.execute("BEGIN IMMEDIATE")
            do {
                guard !(try db.rows("SELECT 1 " + sql, keys) { _ in true }).isEmpty else { throw StoreError.unavailable }
                try db.execute("INSERT OR IGNORE INTO channel_inbox(channel,recipient,kind,subject,date) SELECT r.channel,m.agent,'update',r.id,? " + sql,
                               [.number(Date.now.timeIntervalSince1970)] + keys)
                try db.execute("COMMIT")
            } catch { try? db.execute("ROLLBACK"); throw error }
        }
    }

    public func inbox(for recipient: UUID, in channel: Channel, after cursor: Int64 = 0, unreadOnly: Bool = true,
                      assignment ticket: UUID? = nil) throws -> [InboxEntry] {
        try withDatabase { db in
            try db.rows("""
                SELECT i.id,i.kind,CASE i.kind WHEN 'assignment' THEN t.body ELSE r.reply END,i.date,i.acknowledged
                FROM channel_inbox i JOIN channels c ON c.id=i.channel JOIN channel_members m ON m.channel=i.channel AND m.agent=i.recipient
                LEFT JOIN channel_tickets t ON i.kind='assignment' AND t.id=i.subject AND t.channel=i.channel
                LEFT JOIN channel_runs r ON i.kind='update' AND r.id=i.subject AND r.channel=i.channel
                WHERE c.id=? AND c.project=? AND i.recipient=? AND i.id>? AND (?=0 OR i.acknowledged=0)
                    AND (? IS NULL OR i.kind='update' OR i.subject=?) ORDER BY i.id LIMIT 100
                """, [.text(channel.id.uuidString), .text(channel.projectPath), .text(recipient.uuidString), .integer(Int(cursor)), .integer(unreadOnly ? 1 : 0),
                      ticket.map { .text($0.uuidString) } ?? .empty, ticket.map { .text($0.uuidString) } ?? .empty]) { row in
                guard let key = db.string(row, at: 1), let kind = InboxEntry.Kind(rawValue: key), let text = db.string(row, at: 2) else { throw StoreError.unavailable }
                return InboxEntry(id: sqlite3_column_int64(row, 0), kind: kind, text: text,
                                  date: Date(timeIntervalSince1970: sqlite3_column_double(row, 3)), acknowledged: sqlite3_column_int(row, 4) != 0)
            }
        }
    }

    /// No SQLite transaction or run slot is held while the adapter is asleep. Cancellation ends the wait.
    @concurrent public func waitForInbox(for recipient: UUID, in channel: Channel, after cursor: Int64 = 0) async throws -> [InboxEntry] {
        while true {
            try Task.checkCancellation()
            guard try members(in: channel).contains(recipient) else { throw StoreError.unavailable }
            let entries = try inbox(for: recipient, in: channel, after: cursor)
            if !entries.isEmpty { return entries }
            try await Task.sleep(for: .milliseconds(500))
        }
    }

    public func acknowledgeInbox(_ entry: Int64, for recipient: UUID, in channel: Channel) throws {
        try withDatabase { db in try acknowledgeDeliveredInbox([entry], recipient: recipient, channel: channel, requireMembership: true, db: db) }
    }

    func acknowledgeDeliveredInbox(_ entries: [Int64], recipient: UUID, channel: Channel, requireMembership: Bool = false, db: Database) throws {
        for entry in entries {
            try db.execute("""
                UPDATE channel_inbox SET acknowledged=1 WHERE id=? AND channel=? AND recipient=?
                AND EXISTS (SELECT 1 FROM channels c WHERE c.id=channel_inbox.channel AND c.project=?)
                AND (?=0 OR EXISTS (SELECT 1 FROM channel_members m WHERE m.channel=channel_inbox.channel AND m.agent=channel_inbox.recipient))
                """, [.integer(Int(entry)), .text(channel.id.uuidString), .text(recipient.uuidString), .text(channel.projectPath), .integer(requireMembership ? 1 : 0)])
            guard sqlite3_changes(db.handle) == 1 else { throw StoreError.unavailable }
        }
    }
}
