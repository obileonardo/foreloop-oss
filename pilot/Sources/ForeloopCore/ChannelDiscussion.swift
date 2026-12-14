import Foundation
import SQLite3

extension ChannelStore {
    package struct DiscussionItem: Identifiable, Equatable, Sendable {
        package enum Kind: String, Sendable { case task, run, handoff, note }
        package let id: String
        package let kind: Kind
        package let agent: UUID?
        package let text: String
        package let status: String?
        package let date: Date
        package let parent: String?
        package let quote: String?
    }

    // Stable source IDs keep replies attached even when a task changes state or is retried.
    // A single Send timestamps its tasks together. Use insertion order for ties in both directions.
    private static let discussionRows = """
        WITH target AS (SELECT id FROM channels WHERE id=?1 AND project=?2),
        events(key, kind, agent, body, status, stamp, parent, ordinal) AS (
            SELECT 'task/'||id,'task',agent,body,state,created,NULL,rowid
            FROM channel_tickets WHERE channel IN target
            UNION ALL
            SELECT 'run/'||id,'run',agent,COALESCE(reply,''),state,started,'task/'||ticket,0
            FROM channel_runs WHERE channel IN target
            UNION ALL
            SELECT 'handoff/'||id,'handoff',recipient,'',NULL,date,'run/'||subject,0
            FROM channel_inbox WHERE kind='update' AND channel IN target
            UNION ALL
            SELECT 'note/'||id,'note',NULL,body,NULL,created,parent,0
            FROM channel_notes WHERE channel IN target
        )
        """

    package func discussion(in channel: Channel, count: Int = 60) throws -> [DiscussionItem] {
        try withDatabase { db in
            let sql = Self.discussionRows + """
                SELECT e.key,e.kind,e.agent,e.body,e.status,e.stamp,e.parent,substr(p.body,1,200)
                FROM (SELECT * FROM events ORDER BY stamp DESC,ordinal DESC,key DESC LIMIT ?3) e
                LEFT JOIN events p ON p.key=e.parent ORDER BY e.stamp,e.ordinal,e.key
                """
            return try db.rows(sql, [.text(channel.id.uuidString), .text(channel.projectPath), .integer(max(1, min(500, count)))]) { row in
                guard let id = db.string(row, at: 0), let kind = db.string(row, at: 1).flatMap(DiscussionItem.Kind.init),
                      let body = db.string(row, at: 3) else { throw StoreError.unavailable }
                return DiscussionItem(id: id, kind: kind, agent: db.string(row, at: 2).flatMap(UUID.init(uuidString:)),
                                      text: body, status: db.string(row, at: 4),
                                      date: Date(timeIntervalSince1970: sqlite3_column_double(row, 5)),
                                      parent: db.string(row, at: 6), quote: db.string(row, at: 7))
            }
        }
    }

    /// Quote exactly one completed result from this Channel. Never parse its body as a new assignment.
    package func verifiedQuote(_ item: DiscussionItem, in channel: Channel) throws -> String {
        guard item.kind == .run, item.status == Run.State.completed.rawValue, let agent = item.agent,
              !item.text.isEmpty else { throw StoreError.invalidTask }
        return try withDatabase { db in
            let matched = try db.rows("""
                SELECT 1 FROM channel_runs r JOIN channels c ON c.id=r.channel
                WHERE c.id=? AND c.project=? AND 'run/'||r.id=? AND r.agent=? AND r.state=? AND r.reply=?
                """, [.text(channel.id.uuidString), .text(channel.projectPath), .text(item.id), .text(agent.uuidString),
                      .text(Run.State.completed.rawValue), .text(item.text)]) { _ in true }
            guard matched.count == 1 else { throw ChannelCommand.InputError.stale }
            return item.text
        }
    }

    /// A note is never parsed as a command or a task, even when it contains a mention or shell syntax.
    package func addNote(_ raw: String, replyingTo parent: String?, in channel: Channel) throws {
        let body = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.utf8.count <= 8192, !body.contains("\0"),
              SafetyGuards.redactSecrets(in: body) == body else { throw StoreError.invalidTask }
        try withDatabase { db in
            let sql = Self.discussionRows + """
                INSERT INTO channel_notes(id,channel,parent,body,created)
                SELECT ?3,id,?4,?5,?6 FROM target
                WHERE ?4 IS NULL OR EXISTS(SELECT 1 FROM events WHERE key=?4)
                """
            try db.execute(sql, [.text(channel.id.uuidString), .text(channel.projectPath), .text(UUID().uuidString),
                                 parent.map(Database.Value.text) ?? .empty, .text(body), .number(Date.now.timeIntervalSince1970)])
            guard sqlite3_changes(db.handle) == 1 else { throw StoreError.unavailable }
        }
    }
}
