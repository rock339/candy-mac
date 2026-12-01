import Foundation
import AppKit
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    @Published var status: DaemonStatus = .idle
    @Published var helperOnline = false
    @Published var helperInstalled = HelperInstaller.isInstalled
    @Published var helperRunning = false
    @Published var profiles: [CandyProfile] = []
    @Published var selectedProfileID: UUID?
    @Published var logs: [LogEntry] = []
    @Published var routes: [DaemonRoute] = []
    @Published var errorMessage: String?
    @Published var busy = false
    @Published var showInstallSheet = false
    @Published var autoConnectOnLaunch = true
    @Published var launchAtLogin = false

    private let client = ControlClient()
    private var retryTimer: Timer?
    private var didAutoConnect = false

    /// 退出应用时由 AppDelegate 取用，保证先断开隧道。
    static weak var current: AppModel?

    init() {
        autoConnectOnLaunch = UserDefaults.standard.object(forKey: "autoConnectOnLaunch") as? Bool ?? true
        profiles = ProfileStore.load()
        if profiles.isEmpty {
            profiles = [CandyProfile()]
        }
        // 记住上次使用的配置，开机自动连接才不会连错。
        let saved = UserDefaults.standard.string(forKey: "selectedProfileID")
            .flatMap(UUID.init(uuidString:))
        if let saved, profiles.contains(where: { $0.id == saved }) {
            selectedProfileID = saved
        } else {
            selectedProfileID = profiles.first?.id
        }
        refreshLoginItem()
        AppModel.current = self

        client.onEvent = { [weak self] name, data in
            self?.handleEvent(name: name, data: data)
        }
        client.onClose = { [weak self] in
            guard let self else { return }
            self.helperOnline = false
            self.helperRunning = false
            self.status = .idle
        }
        startRetryLoop()
    }

    var selectedProfile: CandyProfile? {
        profiles.first { $0.id == selectedProfileID }
    }

    var isOnline: Bool { status.isOnline }
    var isBusy: Bool { busy || status.isBusy }

    // MARK: - 辅助程序连接

    private func startRetryLoop() {
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        tick()
    }

    private func tick() {
        helperInstalled = HelperInstaller.isInstalled
        if helperOnline {
            helperRunning = true
            refreshStatus()
        } else {
            helperRunning = HelperInstaller.isRunning()
            connectHelper()
        }
    }

    func connectHelper() {
        guard !helperOnline else { return }
        do {
            try client.connect(path: HelperInstaller.socketPath)
            helperOnline = true
            helperRunning = true
            errorMessage = nil
            refreshStatus()
            subscribeLogs()
            autoConnectIfNeeded()
        } catch {
            helperOnline = false
        }
    }

    private func refreshStatus() {
        client.request(method: "status") { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                if case .success(let data) = result,
                   let value = try? JSONDecoder().decode(DaemonStatus.self, from: data) {
                    self.status = value
                    self.routes = value.routes
                }
            }
        }
    }

    private func subscribeLogs() {
        client.request(method: "logs.subscribe") { [weak self] result in
            Task { @MainActor in
                guard let self, case .success(let data) = result,
                      let decoded = try? JSONDecoder().decode(LogsResult.self, from: data) else { return }
                self.logs = decoded.entries
            }
        }
    }

    private func handleEvent(name: String, data: Data) {
        let decoder = JSONDecoder()
        switch name {
        case "state", "stats":
            if let value = try? decoder.decode(DaemonStatus.self, from: data) {
                status = value
                routes = value.routes
            }
        case "routes":
            if let value = try? decoder.decode([DaemonRoute].self, from: data) {
                routes = value
            }
        case "log":
            if let entry = try? decoder.decode(LogEntry.self, from: data) {
                appendLog(entry)
            }
        case "tunnel":
            refreshStatus()
        default:
            break
        }
    }

    private func appendLog(_ entry: LogEntry) {
        logs.append(entry)
        if logs.count > 1000 {
            logs.removeFirst(logs.count - 1000)
        }
    }

    // MARK: - 连接控制

    func toggleConnection() {
        if status.state == "online" || status.state == "connecting" || status.state == "reconnecting" {
            disconnect()
        } else {
            connect()
        }
    }

    func connect() {
        guard let profile = selectedProfile else { return }
        guard helperOnline else {
            showInstallSheet = true
            return
        }
        rememberSelection()
        let password = Keychain.password(for: profile.id)
        guard let params = try? JSONEncoder().encode(
            ConnectParams(profile: DaemonProfile(profile: profile, password: password))
        ) else {
            errorMessage = "配置编码失败"
            return
        }
        busy = true
        client.request(method: "connect", params: params) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.busy = false
                switch result {
                case .success:
                    self.errorMessage = nil
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func disconnect() {
        busy = true
        client.request(method: "disconnect") { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.busy = false
                if case .failure(let error) = result {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    /// 应用退出前的尽力而为断开：只发命令，不等响应，避免阻塞主线程。
    func shutdownForTermination() {
        guard helperOnline, status.state != "idle" else { return }
        client.sendAndForget(method: "disconnect")
    }

    private func autoConnectIfNeeded() {
        guard autoConnectOnLaunch, !didAutoConnect, helperOnline else { return }
        didAutoConnect = true
        if status.state == "idle" {
            connect()
        }
    }

    // MARK: - 配置管理

    func selectProfile(_ id: UUID) {
        selectedProfileID = id
        rememberSelection()
    }

    func addProfile() {
        let profile = CandyProfile(name: "配置 \(profiles.count + 1)")
        profiles.append(profile)
        selectedProfileID = profile.id
        rememberSelection()
        saveProfiles()
    }

    func updateProfile(_ profile: CandyProfile) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[index] = profile
        saveProfiles()
    }

    func deleteProfile(_ id: UUID) {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == id }
        Keychain.delete(for: id)
        if selectedProfileID == id {
            selectedProfileID = profiles.first?.id
        }
        rememberSelection()
        saveProfiles()
    }

    private func rememberSelection() {
        UserDefaults.standard.set(selectedProfileID?.uuidString, forKey: "selectedProfileID")
    }

    private func saveProfiles() {
        ProfileStore.save(profiles)
    }

    func password(for id: UUID) -> String {
        Keychain.password(for: id)
    }

    func setPassword(_ value: String, for id: UUID) {
        Keychain.setPassword(value, for: id)
    }

    // MARK: - 辅助程序安装

    func installHelper() {
        busy = true
        defer { busy = false }
        do {
            try HelperInstaller.install()
            helperInstalled = true
            showInstallSheet = false
            errorMessage = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.connectHelper()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func restartHelper() {
        busy = true
        defer { busy = false }
        do {
            try HelperInstaller.restart()
            errorMessage = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.connectHelper()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func uninstallHelper() {
        busy = true
        if helperOnline {
            client.request(method: "uninstall") { [weak self] result in
                Task { @MainActor in
                    guard let self else { return }
                    self.busy = false
                    switch result {
                    case .success:
                        self.helperOnline = false
                        self.helperInstalled = false
                        self.helperRunning = false
                        self.status = .idle
                        self.errorMessage = nil
                    case .failure(let error):
                        self.errorMessage = error.localizedDescription
                    }
                }
            }
            return
        }
        defer { busy = false }
        do {
            try HelperInstaller.uninstallOffline()
            helperInstalled = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - 诊断

    func copyDiagnostics() {
        client.request(method: "diagnose") { result in
            guard case .success(let data) = result,
                  let object = try? JSONSerialization.jsonObject(with: data),
                  let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
                  let text = String(data: pretty, encoding: .utf8) else { return }
            Task { @MainActor in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
    }

    func clearLogs() { logs.removeAll() }

    func openLogFolder() {
        let url = URL(fileURLWithPath: "/Library/Logs/CandyMac")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - 登录项

    func refreshLoginItem() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLoginItem()
        } catch {
            errorMessage = "设置开机启动失败：\(error.localizedDescription)"
            refreshLoginItem()
        }
    }

    func setAutoConnect(_ enabled: Bool) {
        autoConnectOnLaunch = enabled
        UserDefaults.standard.set(enabled, forKey: "autoConnectOnLaunch")
    }

    func dismissError() { errorMessage = nil }
}
