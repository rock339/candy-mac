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

func formatBytes(_ value: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .binary)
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

struct StatTile: View {
    let title: String
    let value: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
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
        .padding(10)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct SectionCard<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
    }
}

extension LogEntry {
    var levelColor: Color {
        switch level {
        case "error", "fatal": return .red
        case "warning": return .orange
        case "debug": return .secondary
        default: return .primary
        }
    }
}
