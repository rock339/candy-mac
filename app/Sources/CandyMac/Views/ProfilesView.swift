import SwiftUI

struct ProfilesView: View {
    @EnvironmentObject var model: AppModel
    @State private var draft: CandyProfile?
    @State private var password = ""
    @State private var savedPassword = ""
    @State private var showPassword = false
    @State private var confirmDelete = false

    var body: some View {
        HStack(spacing: 0) {
            profileList
                .frame(width: 220)
            Divider()
            editorPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { loadDraft() }
        .onChange(of: model.selectedProfileID) { _ in loadDraft() }
        .alert("删除配置？", isPresented: $confirmDelete) {
            Button("删除", role: .destructive) {
                guard let id = model.selectedProfileID else { return }
                model.deleteProfile(id)
                loadDraft()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除“\(model.selectedProfile?.name ?? "")”及其保存在钥匙串中的密码。")
        }
    }

    private var profileList: some View {
        List(selection: Binding(
            get: { model.selectedProfileID },
            set: { value in
                if let value {
                    model.selectProfile(value)
                }
            }
        )) {
            ForEach(model.profiles) { profile in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(profile.name)
                            .lineLimit(1)
                        if model.selectedProfileID == profile.id {
                            Text("当前")
                                .font(.caption2)
                                .foregroundStyle(.tint)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                    }
                    Text(profile.displayAddress)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.vertical, 3)
                .tag(profile.id)
                .contextMenu {
                    Button("设为当前") { model.selectProfile(profile.id) }
                    Divider()
                    Button("删除", role: .destructive) {
                        model.selectProfile(profile.id)
                        confirmDelete = true
                    }
                    .disabled(model.profiles.count <= 1)
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 6) {
                    Button {
                        model.addProfile()
                        loadDraft()
                    } label: {
                        Image(systemName: "plus")
                    }
                    .help("新增配置")

                    Button {
                        confirmDelete = true
                    } label: {
                        Image(systemName: "minus")
                    }
                    .disabled(model.profiles.count <= 1)
                    .help("删除配置")

                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }
            .background(.bar)
        }
    }

    @ViewBuilder
    private var editorPane: some View {
        if let profile = draft {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    summary(profile)

                    SectionCard(title: "服务器", subtitle: "cacao 服务端与账号信息") {
                        VStack(spacing: 10) {
                            field("名称", binding(\.name))
                            field("服务器地址", binding(\.host), placeholder: "wss://canets.org")
                            field("用户名", binding(\.username))
                            field("网络名（可选）", binding(\.network))
                        }
                        HStack(spacing: 8) {
                            Text("最终地址")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(profile.websocket)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .lineLimit(1)
                            Button {
                                model.copy(profile.websocket)
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.borderless)
                            .help("复制地址")
                        }
                    }

                    SectionCard(title: "认证") {
                        HStack(spacing: 8) {
                            if showPassword {
                                TextField("网络密码", text: $password)
                                    .textFieldStyle(.roundedBorder)
                            } else {
                                SecureField("网络密码", text: $password)
                                    .textFieldStyle(.roundedBorder)
                            }
                            Button {
                                showPassword.toggle()
                            } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                            }
                            .buttonStyle(.borderless)
                            .help(showPassword ? "隐藏密码" : "显示密码")
                        }
                        Text("密码保存在登录钥匙串，只在本机使用。")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }

                    SectionCard(title: "网络参数") {
                        VStack(spacing: 10) {
                            field("静态隧道地址", binding(\.tun), placeholder: "留空自动分配")
                            HStack(spacing: 12) {
                                numberField("MTU", bindingInt(\.mtu))
                                numberField("WebSocket 连接数", bindingInt(\.connections))
                            }
                            field("STUN 地址（可选）", binding(\.stun), placeholder: "stun://stun.example.com")
                            field("本机 IPv4（可选）", binding(\.localhost), placeholder: "留空自动探测")
                            HStack(spacing: 12) {
                                numberField("UDP 端口（0=自动）", bindingInt(\.port))
                                numberField("发现间隔（秒）", bindingInt(\.discovery))
                            }
                            numberField("中继开销", bindingInt(\.routeCost))
                        }
                    }

                    SectionCard(title: "安全与调试") {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("跳过证书校验（仅调试）", isOn: bindingBool(\.insecure))
                            Toggle("输出调试日志", isOn: bindingBool(\.debug))
                            Text("自定义 CA（PEM，可选）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextEditor(text: binding(\.caPEM))
                                .font(.system(.caption, design: .monospaced))
                                .frame(minHeight: 90)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .strokeBorder(.quaternary)
                                )
                        }
                    }

                    if let warning = validationWarning(profile) {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }

                    HStack(spacing: 10) {
                        Button("保存配置") { save(profile) }
                            .buttonStyle(.borderedProminent)
                            .disabled(validationWarning(profile) != nil)
                        Button("还原") { loadDraft() }
                            .disabled(draft == model.selectedProfile && password == savedPassword)
                        Spacer()
                    }
                }
                .padding(24)
                .frame(maxWidth: 680, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        } else {
            Text("选择或新建一个配置")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func summary(_ profile: CandyProfile) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: "network")
                    .font(.system(size: 18))
                    .foregroundStyle(.tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.title3.weight(.semibold))
                Text(profile.displayAddress)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(1)
            }
            Spacer()
            if model.selectedProfileID == profile.id {
                StatusPill(text: "当前配置", color: .accentColor)
            } else {
                Button("设为当前") { model.selectProfile(profile.id) }
            }
        }
    }

    private func loadDraft() {
        guard let profile = model.selectedProfile else {
            draft = nil
            password = ""
            savedPassword = ""
            return
        }
        draft = profile
        password = ""
        savedPassword = ""
        showPassword = false
        // 钥匙串读取放到后台，切换配置时界面不会被授权框卡住。
        model.loadPassword(for: profile.id) { value in
            guard draft?.id == profile.id, password.isEmpty else { return }
            password = value
            savedPassword = value
        }
    }

    private func save(_ profile: CandyProfile) {
        model.updateProfile(profile)
        model.setPassword(password, for: profile.id)
        savedPassword = password
    }

    private func validationWarning(_ profile: CandyProfile) -> String? {
        let host = profile.host.trimmingCharacters(in: .whitespaces)
        if !host.hasPrefix("ws://") && !host.hasPrefix("wss://") {
            return "服务器地址必须以 ws:// 或 wss:// 开头"
        }
        if profile.username.trimmingCharacters(in: .whitespaces).isEmpty {
            return "用户名不能为空"
        }
        if !profile.tun.isEmpty {
            let parts = profile.tun.split(separator: "/")
            if parts.count != 2 || Int(parts[1]) == nil {
                return "静态隧道地址格式应为 192.168.202.10/24"
            }
        }
        if profile.mtu < 576 || profile.mtu > 9000 {
            return "MTU 应在 576 到 9000 之间"
        }
        if !profile.localhost.isEmpty {
            let parts = profile.localhost.split(separator: ".")
            if parts.count != 4 || parts.contains(where: { part in
                guard let value = Int(part) else { return true }
                return value < 0 || value > 255
            }) {
                return "本机 IPv4 格式应为 192.168.1.20"
            }
        }
        if profile.port < 0 || profile.port > 65535 {
            return "UDP 端口应在 0 到 65535 之间"
        }
        if profile.connections < 1 || profile.connections > 8 {
            return "WebSocket 连接数应在 1 到 8 之间"
        }
        return nil
    }

    private func field(_ title: String, _ text: Binding<String>, placeholder: String = "") -> some View {
        HStack(spacing: 10) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 120, alignment: .leading)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
        }
    }

    private func numberField(_ title: String, _ value: Binding<Int>) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 120, alignment: .leading)
            TextField("", value: value, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
            Spacer(minLength: 0)
        }
    }

    private func binding(_ keyPath: WritableKeyPath<CandyProfile, String>) -> Binding<String> {
        Binding(
            get: { draft?[keyPath: keyPath] ?? "" },
            set: { draft?[keyPath: keyPath] = $0 }
        )
    }

    private func bindingInt(_ keyPath: WritableKeyPath<CandyProfile, Int>) -> Binding<Int> {
        Binding(
            get: { draft?[keyPath: keyPath] ?? 0 },
            set: { draft?[keyPath: keyPath] = $0 }
        )
    }

    private func bindingBool(_ keyPath: WritableKeyPath<CandyProfile, Bool>) -> Binding<Bool> {
        Binding(
            get: { draft?[keyPath: keyPath] ?? false },
            set: { draft?[keyPath: keyPath] = $0 }
        )
    }
}
