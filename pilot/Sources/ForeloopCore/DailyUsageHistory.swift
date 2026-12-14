import Foundation
import SQLite3

extension ChannelStore {
    public struct DailyUsage: Sendable {
        public struct AgentTotal: Sendable {
            public let platform: String
            public let project: String
            public let agentID: UUID
            public let measuredRuns: Int
            public let unmeasuredRuns: Int
            public let input: Int64
            public let output: Int64
        }

        public struct AccountReading: Sendable {
            public let platform: String
            public let sample: UsageSample
        }

        public let agents: [AgentTotal]
        public let accounts: [AccountReading]
    }

    func createUsageTables(_ db: Database) throws {
        try db.execute("""
            CREATE TABLE IF NOT EXISTS account_usage_days (
                day REAL NOT NULL, platform TEXT NOT NULL, sampled REAL NOT NULL, sample TEXT NOT NULL,
                PRIMARY KEY(day, platform))
            """)
        try db.execute("CREATE INDEX IF NOT EXISTS channel_runs_started ON channel_runs(started)")
    }

    /// The most recent real observation for a provider on this local day. Re-reading it does not add usage.
    public func recordAccountUsage(_ reading: UsageSample, platform: String, calendar: Calendar = .current) throws {
        guard ["codex", "claude", "antigravity", "grok"].contains(platform),
              let sample = reading.currentWindows(at: reading.sampledAt) else { return }
        let day = calendar.startOfDay(for: sample.sampledAt).timeIntervalSince1970
        let payload = String(decoding: try JSONEncoder().encode(sample), as: UTF8.self)
        try withDatabase { db in
            try db.execute("""
                INSERT INTO account_usage_days(day,platform,sampled,sample) VALUES(?,?,?,?)
                ON CONFLICT(day,platform) DO UPDATE SET sampled=excluded.sampled,sample=excluded.sample
                WHERE excluded.sampled >= account_usage_days.sampled
                """, [.number(day), .text(platform), .number(sample.sampledAt.timeIntervalSince1970), .text(payload)])
        }
    }

    /// Managed turns are grouped by the local day of admission. Older rows retain their original timestamp.
    public func dailyUsage(on day: Date, calendar: Calendar = .current) throws -> DailyUsage {
        guard let interval = calendar.dateInterval(of: .day, for: day) else { throw StoreError.unavailable }
        let range: [Database.Value] = [.number(interval.start.timeIntervalSince1970), .number(interval.end.timeIntervalSince1970)]
        return try withDatabase { db in
            let agents = try db.rows("""
                SELECT c.project,r.agent,count(r.input_tokens),count(*)-count(r.input_tokens),
                       coalesce(sum(r.input_tokens),0),coalesce(sum(r.output_tokens),0),r.platform
                FROM channel_runs r JOIN channels c ON r.channel=c.id
                WHERE r.started>=? AND r.started<? AND (r.state IN (?,?,?) OR (r.state=? AND EXISTS(
                    SELECT 1 FROM channel_claims k WHERE k.run=r.id AND k.child_pid IS NOT NULL
                )))
                GROUP BY r.platform,c.project,r.agent ORDER BY r.platform,c.project,r.agent
                """, range + [.text(Run.State.completed.rawValue), .text(Run.State.failed.rawValue),
                              .text(Run.State.unconfirmed.rawValue), .text(Run.State.interrupted.rawValue)]) { row in
                guard let project = db.string(row, at: 0), let agent = db.string(row, at: 1).flatMap(UUID.init(uuidString:)),
                      let platform = db.string(row, at: 6)
                else { throw StoreError.unavailable }
                return DailyUsage.AgentTotal(platform: platform, project: project, agentID: agent,
                                             measuredRuns: Int(sqlite3_column_int64(row, 2)), unmeasuredRuns: Int(sqlite3_column_int64(row, 3)),
                                             input: sqlite3_column_int64(row, 4), output: sqlite3_column_int64(row, 5))
            }
            let readings = try db.rows("""
                SELECT platform,sample FROM account_usage_days WHERE sampled>=? AND sampled<? ORDER BY platform,sampled DESC
                """, range) { row in
                guard let platform = db.string(row, at: 0), let payload = db.string(row, at: 1) else { throw StoreError.unavailable }
                let sample = try JSONDecoder().decode(UsageSample.self, from: Data(payload.utf8))
                return DailyUsage.AccountReading(platform: platform, sample: sample)
            }
            var seen = Set<String>()
            return DailyUsage(agents: agents, accounts: readings.filter { seen.insert($0.platform).inserted })
        }
    }
}
