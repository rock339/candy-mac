import SwiftUI

struct OverviewView: View {
    @EnvironmentObject var model: AppModel

    private let statColumns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                statusCard
                LazyVGrid(columns: statColumns, spacing: 12) {
                    StatTile(
                        title: "上传",
                        value: formatBytes(model.status.rxBytes),
                        detail: "本机 → 隧道",
                        icon: "arrow.up"
                    )
                    StatTile(
                        title: "下载",
                        value: formatBytes(model.status.txBytes),
                        detail: "隧道 → 本机",
                        icon: "arrow.down"
                    )
                    StatTile(
                        title: "对端",
                        value: "\(model.status.connected)/\(model.status.peers)",
                        detail: model.status.relay ? "服务端中继" : "P2P 直连",
                        icon: "network"
                    )
                    StatTile(
                        title: "子网路由",
                        value: "\(model.routes.count)",
                        detail: "由服务端下发",
                        icon: "arrow.triangle.branch"
                    )
                }
                if !model.helperOnline {
                    helperCard
                }
                detailsCard
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var statusCard: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                Circle()
                    .fill(model.status.stateColor.opacity(0.14))
                    .frame(width: 56, height: 56)
                Image(systemName: model.status.iconName)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(model.status.stateColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(model.status.stateLabel)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                    if model.isBusy {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                Text(statusDetail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 12)

            Toggle("", isOn: connectionBinding)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.large)
                .tint(.green)
                .disabled(model.busy || !model.helperOnline)
                .help(model.status.isActive ? "断开连接" : "连接")
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.primary.opacity(0.06))
        )
    }

    private var detailsCard: some View {
        SectionCard(title: "连接详情", subtitle: "当前会话使用的配置与网络参数") {
            VStack(spacing: 10) {
                InfoRow(title: "配置", value: model.selectedProfile?.name ?? "—")
                addressRow
                InfoRow(title: "接口", value: model.status.interfaceName.isEmpty ? "—" : model.status.interfaceName, mono: true)
                InfoRow(title: "服务器", value: model.selectedProfile?.websocket ?? "—", mono: true)
                InfoRow(title: "转发模式", value: model.status.relay ? "服务端中继" : "P2P 直连")
                InfoRow(title: "运行时长", value: uptimeText)
            }
        }
    }

    private var addressRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("隧道地址")
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            Text(model.status.tunnelCidr.isEmpty ? "未分配" : model.status.tunnelCidr)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
            Spacer(minLength: 0)
            if !model.status.tunnelCidr.isEmpty {
                Button {
                    model.copy(model.status.tunnelCidr)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("复制隧道地址")
            }
        }
    }

    private var helperCard: some View {
        SectionCard(
            title: "辅助程序未运行",
            subtitle: "创建 utun 与写入路由需要一次管理员授权"
        ) {
            Text(model.helperInstalled
                 ? "辅助程序已安装，但没有响应。可以尝试重启服务。"
                 : "首次使用需要安装一次辅助程序，之后由系统服务常驻。")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                if model.helperInstalled {
                    Button("重启辅助程序") { model.restartHelper() }
                        .disabled(model.busy)
                }
                Button(model.helperInstalled ? "重新安装" : "安装辅助程序") {
                    model.installHelper()
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.busy)
            }
        }
    }

    private var statusDetail: String {
        if model.status.isActive {
            if !model.status.detail.isEmpty {
                return model.status.detail
            }
            return model.status.tunnelCidr
        }
        if !model.helperOnline {
            return "辅助程序未运行，无法建立隧道"
        }
        return "打开开关即可加入虚拟网络"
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

    private var uptimeText: String {
        let seconds = model.status.uptimeSeconds
        if seconds < 60 { return "\(seconds) 秒" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) 分钟" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分钟"
    }
}
