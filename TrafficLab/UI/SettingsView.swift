import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel

    @State private var nodesUrl = ""
    @State private var updateUrl = ""
    @State private var loaded = false

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("设置")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .padding(.top, 4)
                    cloudCard
                    versionCard
                    keepAliveCard
                    recordCard
                    footnotes
                    Color.clear.frame(height: 28)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
            }
        }
        .onAppear {
            if !loaded {
                nodesUrl = model.settingsState.remoteNodesUrl
                updateUrl = model.settingsState.updateUrl
                loaded = true
            }
        }
        .sheet(isPresented: Binding(
            get: { model.updateUi.showSheet },
            set: { if !$0 { model.dismissUpdate() } }
        )) {
            if let info = model.updateUi.info {
                UpdateSheet(info: info)
            }
        }
    }

    // MARK: 云端配置

    private var cloudCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("云端配置")
                .font(.system(size: 15, weight: .semibold))

            VStack(alignment: .leading, spacing: 6) {
                Text("节点配置地址 nodes.json")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("https://cdn.example.com/trafficlab/nodes.json", text: $nodesUrl)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.system(size: 14))
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(.tertiarySystemFill))
                    )
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("升级检查地址 version.json")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("恢复内置") {
                        updateUrl = SettingsStore.defaultUpdateURL
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .disabled(!SettingsStore.hasBuiltinEndpoints)
                    .opacity(SettingsStore.hasBuiltinEndpoints ? 1 : 0.4)
                }
                TextField(SettingsStore.hasBuiltinEndpoints ? SettingsStore.defaultUpdateURL : "https://example.com/version.json", text: $updateUrl)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.system(size: 14))
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(.tertiarySystemFill))
                    )
                Text(updateUrl.trimmingCharacters(in: .whitespaces).isEmpty
                     ? (SettingsStore.hasBuiltinEndpoints ? "留空即使用内置升级源" : "当前构建未注入内置密钥，请填写自己的升级检查地址")
                     : "内置源已预填，改了就要自己保证可访问")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Button {
                model.saveSettings(remoteNodesUrl: nodesUrl, updateUrl: updateUrl)
            } label: {
                Text("保存配置")
            }
            .buttonStyle(GradientButtonStyle(height: 50))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    // MARK: 版本升级

    private var versionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("版本升级")
                        .font(.system(size: 15, weight: .semibold))
                    Text("当前版本 v\(model.currentVersion) · iOS Build \(model.currentBuildNumber)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    model.checkUpdate()
                } label: {
                    HStack(spacing: 5) {
                        if model.updateUi.checking {
                            ProgressView().controlSize(.small)
                        }
                        Text(model.updateUi.checking ? "检查中…" : "检查更新")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.azure)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Theme.azure.opacity(0.10)))
                }
                .disabled(model.updateUi.checking)
            }

            if let msg = model.updateUi.message {
                Text(msg)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.teal)
            }
            if let err = model.updateUi.error {
                Text(err)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.danger)
            }

            Text("iOS 不允许应用静默覆盖安装：检测到新版本后会展示更新日志并打开下载页，需在 Mac 上重新构建或经分发渠道安装。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    // MARK: 后台保活

    private var keepAliveCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { model.settingsState.backgroundKeepAlive },
                set: { model.setBackgroundKeepAlive($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("后台保活")
                        .font(.system(size: 15, weight: .semibold))
                    Text("锁屏/切后台时用静音音频避免应用被系统挂起，息屏后继续跑流量。仅自用安装有效。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.teal)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    // MARK: 记录

    private var recordCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("消耗记录")
                    .font(.system(size: 15, weight: .semibold))
                Text("清空本地保存的历史记录")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                model.clearRecords()
            } label: {
                Text("清空")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.danger)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Theme.danger.opacity(0.10)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    // MARK: 说明

    private var footnotes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("提示：消耗会产生真实流量，开跑前先确认套餐余量。长时间运行建议插电并保持前台，或开启后台保活。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("本工具仅用于自有网络与自有套餐的自测，请勿用于伪造流量或对第三方服务施压。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - 更新详情弹层

struct UpdateSheet: View {
    let info: UpdateInfo

    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.accentGradient)
                        .frame(width: 50, height: 50)
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("发现新版本 v\(info.versionName)")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                    Text("iOS")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            ScrollView {
                Text(info.changelog.isEmpty ? "本次更新包含若干优化与修复。" : info.changelog)
                    .font(.system(size: 14))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 240)

            Button {
                if let url = URL(string: info.landingUrl) {
                    _ = openURL(url)
                }
                dismiss()
            } label: {
                Text("打开下载页")
            }
            .buttonStyle(GradientButtonStyle())

            Button("稍后再说") {
                dismiss()
            }
            .font(.system(size: 14, weight: .medium))
            .frame(maxWidth: .infinity)
        }
        .padding(24)
        .presentationDetents([.medium, .large])
    }
}
