import SwiftUI

struct LogsView: View {
    @EnvironmentObject var model: AppModel
    @State private var filter: LogFilter = .all
    @State private var search = ""
    @State private var autoScroll = true

    enum LogFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case info = "信息"
        case warning = "警告"
        case error = "错误"

        var id: String { rawValue }
    }

    private var filteredLogs: [LogEntry] {
        var entries = model.logs
        switch filter {
        case .all: break
        case .info: entries = entries.filter { $0.level == "info" }
        case .warning: entries = entries.filter { $0.level == "warning" }
        case .error: entries = entries.filter { $0.level == "error" || $0.level == "fatal" }
        }
        let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !keyword.isEmpty {
            entries = entries.filter { $0.line.localizedCaseInsensitiveContains(keyword) }
        }
        return entries
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            statusStrip
            console
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var statusStrip: some View {
        SectionCard(title: "运行状态", subtitle: "守护进程实时上报的会话信息") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                StatTile(
                    title: "状态",
                    value: model.status.stateLabel,
                    detail: model.status.detail.isEmpty ? "—" : model.status.detail,
                    icon: "circle.fill"
                )
                StatTile(
                    title: "隧道",
                    value: model.status.tunnelCidr.isEmpty ? "—" : model.status.tunnelCidr,
                    detail: model.status.interfaceName.isEmpty ? "未分配接口" : model.status.interfaceName,
                    icon: "point.topleft.down.curvedto.point.bottomright.up"
                )
                StatTile(
                    title: "对端",
                    value: "\(model.status.connected)/\(model.status.peers)",
                    detail: model.status.relay ? "服务端中继" : "P2P 直连",
                    icon: "network"
                )
                StatTile(
                    title: "守护进程",
                    value: model.helperOnline ? "在线" : "离线",
                    detail: model.status.version.isEmpty ? "—" : "candy-go \(model.status.version)",
                    icon: "gearshape.2"
                )
            }
        }
    }

    private var console: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("实时日志")
                    .font(.headline)
                Picker("", selection: $filter) {
                    ForEach(LogFilter.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)

                Spacer()

                Toggle("自动滚动", isOn: $autoScroll)
                    .toggleStyle(.checkbox)
                Button("复制诊断") { model.copyDiagnostics() }
                Button("打开目录") { model.openLogFolder() }
                Button("清空") { model.clearLogs() }
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("筛选关键字", text: $search)
                    .textFieldStyle(.plain)
                if !search.isEmpty {
                    Button {
                        search = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if filteredLogs.isEmpty {
                            Text("暂无日志")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(8)
                        }
                        ForEach(Array(filteredLogs.enumerated()), id: \.offset) { index, entry in
                            HStack(alignment: .top, spacing: 8) {
                                Text(entry.shortTime)
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 56, alignment: .leading)
                                Text(entry.line)
                                    .foregroundStyle(entry.levelColor)
                            }
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .id(index)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.primary.opacity(0.08))
                )
                .frame(minHeight: 260, maxHeight: .infinity)
                .onChange(of: filteredLogs.count) { _ in
                    guard autoScroll, let last = filteredLogs.indices.last else { return }
                    withAnimation(.easeOut(duration: 0.12)) {
                        proxy.scrollTo(last, anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}
