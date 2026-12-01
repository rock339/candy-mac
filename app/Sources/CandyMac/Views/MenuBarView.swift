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

                Spacer()

                Button {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    Image(systemName: "macwindow")
                }
                .help("主窗口")

                settingsButton

                Button {
                    model.shutdownForTermination()
                    NSApplication.shared.terminate(nil)
                } label: {
                    Image(systemName: "power")
                }
                .help("退出")
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
        .frame(width: 300)
    }

    @ViewBuilder
    private var settingsButton: some View {
        if #available(macOS 14.0, *) {
            SettingsLink {
                Image(systemName: "gearshape")
            }
            .help("设置")
        } else {
            Button {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            } label: {
                Image(systemName: "gearshape")
            }
            .help("设置")
        }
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
                 ? "辅助程序已安装但没有响应，可先尝试重启服务。"
                 : "首次使用需要安装一次辅助程序，用于创建 utun 与配置路由。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                if model.helperInstalled {
                    Button("重启辅助程序") { model.restartHelper() }
                        .disabled(model.busy)
                }
                Button(model.helperInstalled ? "重新安装" : "安装辅助程序") {
                    model.installHelper()
                }
                .disabled(model.busy)
            }
        }
    }
}
