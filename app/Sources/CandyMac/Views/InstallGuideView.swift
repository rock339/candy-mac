import SwiftUI

struct InstallGuideView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 26))
                    .foregroundStyle(.tint)
                Text("安装辅助程序")
                    .font(.title2.weight(.semibold))
            }

            Text("candy 需要创建 utun 并修改路由表，这两项在 macOS 上都要求 root 权限。辅助程序以系统服务方式常驻，界面通过本地 socket 与它通信，不开放任何 shell 能力。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 6) {
                bullet("安装位置：\(HelperInstaller.helperPath)")
                bullet("系统服务：\(HelperInstaller.plistPath)")
                bullet("运行状态：/Library/Application Support/candy-mac/state")
                bullet("安装需要一次管理员授权；可随时在设置里卸载")
            }

            HStack {
                Button("稍后") { dismiss() }
                Spacer()
                Button(model.helperInstalled ? "重新安装" : "安装") {
                    model.installHelper()
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.busy)
            }
        }
        .padding(24)
        .frame(width: 480)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•").foregroundStyle(.secondary)
            Text(text)
                .font(.callout)
                .textSelection(.enabled)
        }
    }
}
