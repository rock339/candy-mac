import SwiftUI

extension DaemonStatus {
    var stateLabel: String {
        switch state {
        case "online": return "已连接"
        case "connecting": return "连接中"
        case "reconnecting": return "重连中"
        case "stopping": return "断开中"
        case "idle": return "未连接"
        default: return state
        }
    }

    var stateColor: Color {
        switch state {
        case "online": return .green
        case "connecting", "reconnecting": return .orange
        case "stopping": return .yellow
        default: return .secondary
        }
    }

    var iconName: String {
        switch state {
        case "online": return "shield.lefthalf.filled"
        case "connecting", "reconnecting": return "arrow.triangle.2.circlepath"
        default: return "shield.slash"
        }
    }
}

extension DaemonPeer {
    var stateLabel: String {
        switch state.uppercased() {
        case "CONNECTED": return "已连接"
        case "PREPARING", "SYNCHRONIZING", "CONNECTING": return "握手中"
        case "WAITING": return "等待重试"
        case "FAILED": return "未握手"
        case "INIT": return "空闲"
        default: return state
        }
    }

    var stateColor: Color {
        switch state.uppercased() {
        case "CONNECTED": return .green
        case "PREPARING", "SYNCHRONIZING", "CONNECTING": return .orange
        case "WAITING": return .yellow
        case "FAILED": return .red
        default: return .secondary
        }
    }

    var latencyText: String {
        connected ? "\(rttMillis) ms" : "—"
    }

    var endpointText: String {
        endpoint.isEmpty ? "未建立直连" : endpoint
    }
}

extension LogEntry {
    /// 守护进程用 RFC3339 记录时间，这里只保留秒级时间用于列表展示。
    var shortTime: String {
        guard let separator = time.firstIndex(of: "T") else { return time }
        return String(time[time.index(after: separator)...].prefix(8))
    }

    var levelColor: Color {
        switch level {
        case "error", "fatal": return .red
        case "warning": return .orange
        case "debug": return .secondary
        default: return .primary
        }
    }
}

private let byteCountFormatter: ByteCountFormatter = {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .binary
    formatter.allowedUnits = [.useKB, .useMB, .useGB]
    return formatter
}()

/// ByteCountFormatter 创建开销较大，全局复用一份。
func formatBytes(_ value: UInt64) -> String {
    byteCountFormatter.string(fromByteCount: Int64(value))
}

struct StatusDot: View {
    let color: Color
    var size: CGFloat = 9

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }
}

struct InfoRow: View {
    let title: String
    let value: String
    var mono = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(mono ? .system(.callout, design: .monospaced) : .callout)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var detail: String? = nil
    var icon: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct SectionCard<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.primary.opacity(0.06))
        )
    }
}
