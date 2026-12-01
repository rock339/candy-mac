import SwiftUI

struct DevicesView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionCard(title: "对端设备", subtitle: peersSubtitle) {
                    if model.peers.isEmpty {
                        emptyPeers
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(model.peers) { peer in
                                peerRow(peer)
                                if peer.id != model.peers.last?.id {
                                    Divider()
                                }
                            }
                        }
                    }
                    Text("状态依据心跳握手判定，数据面可用时也可能显示为未握手。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                SectionCard(title: "子网路由", subtitle: "由服务端下发并写入系统路由表") {
                    if model.routes.isEmpty {
                        Text("尚未下发路由")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(model.routes) { route in
                                HStack {
                                    Text(route.cidr)
                                        .font(.system(.callout, design: .monospaced))
                                    Spacer()
                                    Text("via \(route.next)")
                                        .font(.caption)
                                        .monospaced()
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 6)
                                if route.id != model.routes.last?.id {
                                    Divider()
                                }
                            }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { model.refreshPeers() }
    }

    private var peersSubtitle: String {
        if !model.status.isActive { return "连接后会自动发现同一网络的设备" }
        return "已发现 \(model.peers.count) 台设备"
    }

    private var emptyPeers: some View {
        VStack(spacing: 8) {
            Image(systemName: "network.slash")
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
            Text(model.status.isActive ? "暂时没有发现其他设备" : "连接后会自动发现同一网络的设备")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    private func peerRow(_ peer: DaemonPeer) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(peer.stateColor.opacity(0.12))
                    .frame(width: 36, height: 36)
                Image(systemName: "laptopcomputer")
                    .font(.system(size: 15))
                    .foregroundStyle(peer.stateColor)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(peer.address)
                    .font(.system(.body, design: .monospaced).weight(.medium))
                Text(peer.endpointText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Text(peer.latencyText)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .trailing)

            StatusPill(text: peer.stateLabel, color: peer.stateColor)
        }
        .padding(.vertical, 8)
    }
}
