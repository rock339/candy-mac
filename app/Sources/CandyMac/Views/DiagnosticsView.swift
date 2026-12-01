import SwiftUI

struct DiagnosticsView: View {
    @EnvironmentObject var model: AppModel
    @State private var filter: LogFilter = .all

    enum LogFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case info = "信息"
        case warning = "警告"
        case error = "错误"

        var id: String { rawValue }
    }

    private var filteredLogs: [LogEntry] {
        switch filter {
        case .all: return model.logs
        case .info: return model.logs.filter { $0.level == "info" }
        case .warning: return model.logs.filter { $0.level == "warning" }
        case .error: return model.logs.filter { $0.level == "error" || $0.level == "fatal" }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionCard(title: "运行状态") {
                HStack(spacing: 12) {
                    StatTile(title: "状态", value: model.status.stateLabel, detail: model.status.detail)
                    StatTile(title: "隧道", value: model.status.tunnelCidr.isEmpty ? "—" : model.status.tunnelCidr, detail: model.status.interfaceName)
                    StatTile(title: "对端", value: "\(model.status.connected)/\(model.status.peers)", detail: model.status.relay ? "中继" : "P2P")
                    StatTile(title: "守护进程", value: model.helperOnline ? "在线" : "离线", detail: model.status.version.isEmpty ? "—" : "v\(model.status.version)")
                }
            }

            SectionCard(title: "系统路由（\(model.routes.count)）") {
                if model.routes.isEmpty {
                    Text("服务端尚未下发路由")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Table(model.routes) {
                        TableColumn("目标网段", value: \.cidr)
                        TableColumn("下一跳", value: \.next)
                    }
                    .frame(height: min(CGFloat(model.routes.count) * 24 + 28, 150))
                }
            }

            logSection
        }
        .padding(20)
    }

    private var logSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("实时日志")
                    .font(.headline)
                Picker("", selection: $filter) {
                    ForEach(LogFilter.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
                Spacer()
                Button("复制诊断") { model.copyDiagnostics() }
                Button("打开日志目录") { model.openLogFolder() }
                Button("清空") { model.clearLogs() }
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(filteredLogs.enumerated()), id: \.offset) { index, entry in
                            Text(entry.line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(entry.levelColor)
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
                        .stroke(.quaternary)
                )
                .frame(minHeight: 240)
                .onChange(of: filteredLogs.count) { _ in
                    if let last = filteredLogs.indices.last {
                        proxy.scrollTo(last, anchor: .bottom)
                    }
                }
            }
        }
    }
}
