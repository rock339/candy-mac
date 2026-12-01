import SwiftUI
import AppKit

struct MenuBarView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if model.helperOnline {
                details
            } else {
                helperBlock
            }

            if let error = model.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }

            Divider()

            HStack(spacing: 8) {
                Button(primaryTitle) {
                    model.toggleConnection()
                }
                .disabled(model.busy || !model.helperOnline)
                .keyboardShortcut(.defaultAction)

                Button("主窗口") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }

                Spacer()

                Button("退出") {
                    NSApplication.shared.terminate(nil)
                }
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .frame(width: 300)
    }

    private var primaryTitle: String {
        if model.isOnline || model.status.state == "connecting" || model.status.state == "reconnecting" {
            return "断开"
        }
        return "连接"
    }

    private var header: some View {
        HStack(spacing: 9) {
            StatusDot(color: model.status.stateColor, size: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.status.stateLabel)
                    .font(.headline)
                Text(model.selectedProfile?.name ?? "未选择配置")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.helperOnline && !model.status.version.isEmpty {
                Text("v\(model.status.version)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            row("隧道地址", model.status.tunnelCidr.isEmpty ? "未分配" : model.status.tunnelCidr)
            row("接口", model.status.interfaceName.isEmpty ? "—" : model.status.interfaceName)
            row("对端", "\(model.status.connected)/\(model.status.peers) 已连接")
            row("转发", model.status.relay ? "服务端中继" : "P2P")
            row("流量", "↑ \(formatBytes(model.status.rxBytes))  ↓ \(formatBytes(model.status.txBytes))")
        }
        .font(.callout)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    private var helperBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("辅助程序未运行")
                .font(.callout.weight(.medium))
            Text(model.helperInstalled
                 ? "辅助程序已安装但未启动，请重新安装或重启服务。"
                 : "首次使用需要安装一次辅助程序，用于创建 utun 与配置路由。")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(model.helperInstalled ? "重新安装辅助程序" : "安装辅助程序") {
                model.installHelper()
            }
            .disabled(model.busy)
        }
    }
}
