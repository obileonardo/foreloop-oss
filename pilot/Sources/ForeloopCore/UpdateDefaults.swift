// Keep the fallback paired with the distribution when bundle metadata is missing.
extension PrivateUpdateService {
    static let defaultRepository = "obileonardo/foreloop-oss"
    static let defaultChannel: PrivateUpdate.Channel = .public
}
