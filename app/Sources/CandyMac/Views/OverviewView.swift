import SwiftUI

struct OverviewView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero

                HStack(spacing: 12) {
                    StatTile(title: "下载", value: formatBytes(model.status.txBytes), detail: "隧道 → 本机")
                    StatTile(title: "上传", value: formatBytes(model.status.rxBytes), detail: "本机 → 隧道")
                    StatTile(title: "对端", value: "\(model.status.connected)/\(model.status.peers)", detail: "已连接 / 已知")
                    StatTile(title: "系统路由", value: "\(model.routes.count)", detail: "服务端下发")
                }

                SectionCard(title: "当前会话") {
                    VStack(spacing: 8) {
                        row("配置", model.selectedProfile?.name ?? "—")
                        row("服务器", model.selectedProfile?.websocket ?? "—")
                        row("隧道地址", model.status.tunnelCidr.isEmpty ? "未分配" : model.status.tunnelCidr)
                        row("接口", model.status.interfaceName.isEmpty ? "—" : model.status.interfaceName)
                        row("转发模式", model.status.relay ? "服务端中继" : "P2P 直连")
                        row("运行时长", uptimeText)
                    }
                }

                if !model.routes.isEmpty {
                    SectionCard(title: "已下发的路由") {
                        VStack(spacing: 6) {
                            ForEach(model.routes) { route in
                                HStack {
                                    Text(route.cidr).monospaced()
                                    Spacer()
                                    Text("via \(route.next)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                if !model.helperOnline {
                    SectionCard(title: "辅助程序") {
                        Text("辅助程序未运行，当前只能查看界面。安装后才能连接 cacao 服务端。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button("安装辅助程序") { model.installHelper() }
                            .disabled(model.busy)
                    }
                }
            }
            .padding(20)
        }
    }

    private var hero: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(systemName: model.status.iconName)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(model.status.stateColor)
                .frame(width: 56)

            VStack(alignment: .leading, spacing: 4) {
                Text(model.status.stateLabel)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                Text(heroDetail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: { model.toggleConnection() }) {
                Label(model.isOnline || model.isBusy ? "断开" : "连接", systemImage: "power")
                    .frame(minWidth: 88)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .tint(model.isOnline ? .red : .accentColor)
            .disabled(model.busy || !model.helperOnline)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var heroDetail: String {
        if model.status.state == "online" {
            return model.status.tunnelCidr
        }
        if !model.status.detail.isEmpty {
            return model.status.detail
        }
        return model.helperOnline ? "点击连接开始组网" : "辅助程序未运行"
    }

    private var uptimeText: String {
        let seconds = model.status.uptimeSeconds
        if seconds < 60 { return "\(seconds) 秒" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) 分钟" }
        return "\(minutes / 60) 小时 \(minutes % 60) 分钟"
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 88, alignment: .leading)
            Text(value)
                .textSelection(.enabled)
            Spacer()
        }
    }
}
