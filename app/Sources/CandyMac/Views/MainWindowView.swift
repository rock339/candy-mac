import SwiftUI
import AppKit

enum SidebarItem: String, CaseIterable, Identifiable {
    case overview
    case devices
    case profiles
    case logs

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "本机"
        case .devices: return "设备"
        case .profiles: return "配置"
        case .logs: return "日志"
        }
    }

    var icon: String {
        switch self {
        case .overview: return "desktopcomputer"
        case .devices: return "network"
        case .profiles: return "slider.horizontal.3"
        case .logs: return "text.alignleft"
        }
    }
}

struct MainWindowView: View {
    @EnvironmentObject var model: AppModel
    @SceneStorage("mainSelection") private var selectionRaw = SidebarItem.overview.rawValue

    private var selection: Binding<SidebarItem> {
        Binding(
            get: { SidebarItem(rawValue: selectionRaw) ?? .overview },
            set: { selectionRaw = $0.rawValue }
        )
    }

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                Section("连接") {
                    sidebarRow(.overview)
                }
                Section("网络") {
                    sidebarRow(.devices)
                }
                Section("设置") {
                    sidebarRow(.profiles)
                    sidebarRow(.logs)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 250)
            .safeAreaInset(edge: .bottom) { sidebarFooter }
        } detail: {
            detail
                .navigationTitle(selection.wrappedValue.title)
        }
        .frame(minWidth: 900, minHeight: 600)
        .sheet(isPresented: $model.showInstallSheet) {
            InstallGuideView()
                .environmentObject(model)
        }
        .alert("提示", isPresented: errorBinding) {
            Button("好") { model.dismissError() }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection.wrappedValue {
        case .overview: OverviewView()
        case .devices: DevicesView()
        case .profiles: ProfilesView()
        case .logs: LogsView()
        }
    }

    private func sidebarRow(_ item: SidebarItem) -> some View {
        Label(item.title, systemImage: item.icon)
            .tag(item)
    }

    private var sidebarFooter: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 8) {
                StatusDot(color: helperColor, size: 7)
                Text(helperText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                settingsButton
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .background(.bar)
    }

    @ViewBuilder
    private var settingsButton: some View {
        if #available(macOS 14.0, *) {
            SettingsLink {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("设置")
        } else {
            Button {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("设置")
        }
    }

    private var helperColor: Color {
        if model.helperOnline { return .green }
        return model.helperInstalled ? .orange : .secondary
    }

    private var helperText: String {
        if model.helperOnline { return "辅助程序在线" }
        return model.helperInstalled ? "辅助程序未响应" : "辅助程序未安装"
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil && !model.showInstallSheet },
            set: { if !$0 { model.dismissError() } }
        )
    }
}
