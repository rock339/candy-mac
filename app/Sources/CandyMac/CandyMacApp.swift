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
        .defaultSize(width: 900, height: 620)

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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            for window in NSApp.windows where window.isVisible && window.title == "candy" {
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

    var body: some View {
        Image(systemName: model.status.iconName)
    }
}
