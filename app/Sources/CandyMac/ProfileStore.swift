import Foundation

/// 非敏感配置的本地持久化。密码单独放钥匙串。
enum ProfileStore {
    static var directory: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CandyMac", isDirectory: true)
    }

    static var fileURL: URL {
        directory.appendingPathComponent("profiles.json")
    }

    static func load() -> [CandyProfile] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([CandyProfile].self, from: data)) ?? []
    }

    static func save(_ profiles: [CandyProfile]) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(profiles)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("save profiles failed: \(error)")
        }
    }
}
