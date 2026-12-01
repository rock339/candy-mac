import SwiftUI
import AppKit

@main
struct CandyMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Window("candy", id: "main") {
            MainWindowView()
                .environmentObject(model)
        }
        .defaultSize(width: 960, height: 640)
        .windowResizability(.contentMinSize)

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}

/// 菜单栏工具不应在启动时弹出主窗口：Surface 把 Window 场景建好后立即关闭，
/// 之后仍可通过菜单栏的“主窗口”按钮重新打开。
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // 调试时设置 CANDY_SHOW_WINDOW=1 可保留启动窗口，便于截图与检查界面。
        if ProcessInfo.processInfo.environment["CANDY_SHOW_WINDOW"] == "1" {
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            // 菜单栏工具默认只保留状态图标，启动时不弹主窗口。
            for window in NSApp.windows where window.isVisible {
                window.close()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.current?.shutdownForTermination()
    }
}

private struct MenuBarLabel: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: model.status.iconName)
            .accessibilityLabel("candy \(model.status.stateLabel)")
            .onAppear {
                // 调试时 CANDY_SHOW_WINDOW=1 会在启动后自动打开主窗口。
                guard ProcessInfo.processInfo.environment["CANDY_SHOW_WINDOW"] == "1" else { return }
                DispatchQueue.main.async {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
    }
}
