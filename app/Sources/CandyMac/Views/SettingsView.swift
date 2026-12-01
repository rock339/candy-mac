import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmUninstall = false

    var body: some View {
        Form {
            Section("启动") {
                Toggle("开机后自动连接上次配置", isOn: Binding(
                    get: { model.autoConnectOnLaunch },
                    set: { model.setAutoConnect($0) }
                ))
                Toggle("登录时启动 candy", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                Text("未签名的开发版可能无法注册登录项，正式安装包不受影响。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("辅助程序") {
                HStack {
                    Text("状态")
                    Spacer()
                    Text(model.helperRunning ? "运行中"
                         : (model.helperInstalled ? "已安装，未运行" : "未安装"))
                        .foregroundStyle(model.helperRunning ? .green : .secondary)
                }
                Text("/Library/PrivilegedHelperTools/\(HelperInstaller.label)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                HStack {
                    Button("安装 / 重新安装") { model.installHelper() }
                        .disabled(model.busy)
                    Button("重启服务") { model.restartHelper() }
                        .disabled(model.busy || !model.helperInstalled)
                    Button("卸载辅助程序") { confirmUninstall = true }
                        .disabled(model.busy)
                }
            }

            Section("关于") {
                HStack {
                    Text("界面版本")
                    Spacer()
                    Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("协议核心")
                    Spacer()
                    Text(model.status.version.isEmpty ? "candy-go 0.2.1" : "candy-go \(model.status.version)")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Text("许可证")
                    Spacer()
                    Text("GPL-3.0")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding(.vertical, 8)
        .alert("卸载辅助程序？", isPresented: $confirmUninstall) {
            Button("卸载", role: .destructive) { model.uninstallHelper() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将停止服务并删除 /Library 下的守护进程、launchd 配置与运行状态。已保存的配置不受影响。")
        }
    }
}
