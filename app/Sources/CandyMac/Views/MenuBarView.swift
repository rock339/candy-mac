import SwiftUI
import AppKit

struct MenuBarView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            statusCard

            if model.status.isActive {
                details
            } else if !model.helperOnline {
                helperBlock
            }

            if let error = model.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }

            Divider()
            footer
        }
        .padding(14)
        .frame(width: 320)
    }

    private var header: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7)
                    .fill(Color.accentColor.opacity(0.14))
                    .frame(width: 26, height: 26)
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.tint)
            }
            Text("candy")
                .font(.headline)
            Spacer()
            if model.helperOnline && !model.status.version.isEmpty {
                Text("核心 v\(model.status.version)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var statusCard: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle()
                    .fill(model.status.stateColor.opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: model.status.iconName)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(model.status.stateColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(model.status.stateLabel)
                        .font(.system(.body, design: .rounded).weight(.semibold))
                    if model.isBusy {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }
                Text(statusSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Toggle("", isOn: connectionBinding)
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(.green)
                .disabled(model.busy || !model.helperOnline)
                .help(model.status.isActive ? "断开连接" : "连接")
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
    }

    private var details: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Text("隧道地址")
                    .foregroundStyle(.secondary)
                Spacer()
                Text(model.status.tunnelCidr.isEmpty ? "未分配" : model.status.tunnelCidr)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                Button {
                    model.copy(model.status.tunnelCidr)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .disabled(model.status.tunnelCidr.isEmpty)
                .help("复制地址")
            }
            row("对端", "\(model.status.connected)/\(model.status.peers) 已连接")
            row("转发", model.status.relay ? "服务端中继" : "P2P 直连")
            HStack {
                Text("流量")
                    .foregroundStyle(.secondary)
                Spacer()
                Text("↑ \(formatBytes(model.status.rxBytes))  ↓ \(formatBytes(model.status.txBytes))")
                    .monospacedDigit()
            }
        }
        .font(.callout)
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
                .fixedSize(horizontal: false, vertical: true)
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
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 11))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Label("打开主窗口", systemImage: "macwindow")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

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

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .monospacedDigit()
        }
    }

    private var statusSubtitle: String {
        if model.status.isActive {
            if !model.status.detail.isEmpty { return model.status.detail }
            return model.selectedProfile?.name ?? "—"
        }
        if !model.helperOnline {
            return model.helperInstalled ? "辅助程序未响应" : "辅助程序未安装"
        }
        return model.selectedProfile?.name ?? "未选择配置"
    }

    private var connectionBinding: Binding<Bool> {
        Binding(
            get: { model.status.isActive },
            set: { enabled in
                if enabled {
                    model.connect()
                } else {
                    model.disconnect()
                }
            }
        )
    }
}
