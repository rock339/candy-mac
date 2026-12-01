import Foundation
import AppKit

enum HelperError: LocalizedError {
    case missingBundle
    case authorization(String)

    var errorDescription: String? {
        switch self {
        case .missingBundle: return "安装包内缺少辅助程序，请使用正式 pkg 安装"
        case .authorization(let message): return message
        }
    }
}

/// 安装/卸载 root 守护进程。需要在应用内弹出一次管理员授权。
enum HelperInstaller {
    static let label = "com.rock339.candy.helper"
    static let helperPath = "/Library/PrivilegedHelperTools/\(label)"
    static let plistPath = "/Library/LaunchDaemons/\(label).plist"
    static let socketPath = "/var/run/\(label).sock"

    /// 二进制与 launchd plist 同时存在才算已安装，避免半安装状态被误判。
    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: helperPath)
            && FileManager.default.fileExists(atPath: plistPath)
    }

    static var socketExists: Bool {
        FileManager.default.fileExists(atPath: socketPath)
    }

    private static var cachedRunning: (value: Bool, at: Date)?

    /// 运行状态优先看控制 socket，其次询问 launchd。
    static func isRunning() -> Bool {
        if socketExists {
            return true
        }
        if let cached = cachedRunning, Date().timeIntervalSince(cached.at) < 3 {
            return cached.value
        }
        let running = launchdJobRunning()
        cachedRunning = (running, Date())
        return running
    }

    private static func launchdJobRunning() -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["print", "system/\(label)"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return false
        }
        // 先读后等，避免输出超过管道缓冲时互相阻塞。
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let text = String(data: data, encoding: .utf8) else {
            return false
        }
        return text.contains("state = running")
    }

    private static var bundledHelper: URL? {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/Helper/\(label)")
    }

    private static var bundledPlist: URL? {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/Helper/\(label).plist")
    }

    static func install() throws {
        guard let helper = bundledHelper, let plist = bundledPlist else {
            throw HelperError.missingBundle
        }
        let script = [
            "/bin/mkdir -p /Library/PrivilegedHelperTools /Library/Logs/CandyMac",
            "/usr/bin/install -m 0755 -o root -g wheel \(quote(helper.path)) \(quote(helperPath))",
            "/usr/bin/install -m 0644 -o root -g wheel \(quote(plist.path)) \(quote(plistPath))",
            "/bin/launchctl bootout system/\(label) >/dev/null 2>&1 || true",
            "/bin/sleep 0.3",
            "/bin/launchctl bootstrap system \(quote(plistPath))"
        ].joined(separator: " ; ")
        try runAdmin(script)
    }

    /// 辅助程序已安装但未响应时，让 launchd 重新拉起。
    static func restart() throws {
        try runAdmin("/bin/launchctl kickstart -k system/\(label)")
    }

    /// 守护进程未运行时，用管理员权限直接清理安装文件。
    static func uninstallOffline() throws {
        let script = [
            "/bin/launchctl bootout system/\(label) >/dev/null 2>&1 || true",
            "/bin/rm -f \(quote(helperPath)) \(quote(plistPath))",
            "/bin/rm -f \(quote(socketPath))"
        ].joined(separator: " ; ")
        try runAdmin(script)
    }

    private static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func runAdmin(_ script: String) throws {
        let escaped = script
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = "do shell script \"\(escaped)\" with administrator privileges"
        guard let appleScript = NSAppleScript(source: source) else {
            throw HelperError.authorization("无法创建授权脚本")
        }
        var error: NSDictionary?
        appleScript.executeAndReturnError(&error)
        if let error {
            let message = error[NSAppleScript.errorMessage] as? String ?? "管理员授权失败"
            throw HelperError.authorization(message)
        }
    }
}
