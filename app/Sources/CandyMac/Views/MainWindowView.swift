import SwiftUI

struct MainWindowView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        TabView {
            OverviewView()
                .tabItem { Label("连接", systemImage: "bolt.horizontal.circle") }
            ProfilesView()
                .tabItem { Label("配置", systemImage: "slider.horizontal.3") }
            DiagnosticsView()
                .tabItem { Label("诊断", systemImage: "stethoscope") }
        }
        .frame(minWidth: 860, minHeight: 580)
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

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil && !model.showInstallSheet },
            set: { if !$0 { model.dismissError() } }
        )
    }
}
