import SwiftUI

struct TargetOption: Identifiable, Equatable {
    let id: String
    let label: String
    let bytes: Int64
}

private let targetOptions: [TargetOption] = [
    TargetOption(id: "unlimited", label: "不限", bytes: 0),
    TargetOption(id: "500m", label: "500 MB", bytes: 500 * 1024 * 1024),
    TargetOption(id: "1g", label: "1 GB", bytes: 1024 * 1024 * 1024),
    TargetOption(id: "5g", label: "5 GB", bytes: 5 * 1024 * 1024 * 1024),
    TargetOption(id: "10g", label: "10 GB", bytes: 10 * 1024 * 1024 * 1024),
    TargetOption(id: "50g", label: "50 GB", bytes: 50 * 1024 * 1024 * 1024)
]

// MARK: - 消耗页

struct ConsoleView: View {
    @ObservedObject var model: AppModel
    @State private var showNodePicker = false

    private var locked: Bool { model.state.active }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    header
                    MeterCard(state: model.state)
                    ActionRow(model: model)
                    NodeCard(model: model, locked: locked) { showNodePicker = true }
                    ParamsCard(model: model, locked: locked, targets: targetOptions)
                    NetworkCard(model: model)
                    if !model.recordList.isEmpty {
                        RecordsPreview(model: model)
                    }
                    Color.clear.frame(height: 28)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
            }
        }
        .sheet(isPresented: $showNodePicker) {
            NodePickerSheet(model: model)
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("流量消耗器")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text("选节点 · 设线程 · 开跑，实时看总流量与速度")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            ZStack {
                Circle()
                    .fill(Theme.accentGradient)
                    .frame(width: 42, height: 42)
                    .shadow(color: Theme.azure.opacity(0.3), radius: 8, x: 0, y: 4)
                Image(systemName: "bolt.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .padding(.top, 4)
    }
}

// MARK: - 总流量卡片

struct MeterCard: View {
    let state: ConsumeState

    var body: some View {
        let pair = splitBytes(state.totalBytes)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("总流量")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.82))
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(state.phase == .running ? Color(red: 0.45, green: 1.0, blue: 0.72) : Color.white.opacity(0.6))
                        .frame(width: 7, height: 7)
                    Text(phaseLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(.white.opacity(0.16)))
            }

            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(pair.0)
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.55)
                    .lineLimit(1)
                Text(pair.1)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.9))
            }

            if state.targetBytes > 0 {
                let progress = min(max(Double(state.totalBytes) / Double(state.targetBytes), 0), 1)
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.22))
                            Capsule()
                                .fill(.white)
                                .frame(width: max(geo.size.width * CGFloat(progress), progress > 0 ? 6 : 0))
                        }
                    }
                    .frame(height: 8)
                    Text("目标 \(formatBytes(state.targetBytes)) · 已完成 \(Int(progress * 100))%")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }

            HStack(spacing: 0) {
                MetricView(title: "平均速度", value: formatSpeed(state.avgMbps))
                MetricView(title: "实时速度", value: formatSpeed(state.currentMbps))
                MetricView(title: "峰值带宽", value: formatSpeed(state.peakMbps))
            }
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.white.opacity(0.14))
            )

            HStack {
                Text("已运行 \(formatDuration(state.elapsedMs))")
                Spacer()
                Text(statusText)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))

            if !state.message.isEmpty {
                Text(state.message)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Theme.heroGradient)
                Circle()
                    .fill(.white.opacity(0.10))
                    .frame(width: 230, height: 230)
                    .offset(x: 130, y: -90)
                Circle()
                    .fill(.white.opacity(0.07))
                    .frame(width: 160, height: 160)
                    .offset(x: -140, y: 120)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: Theme.blue.opacity(0.22), radius: 18, x: 0, y: 10)
        .animation(.easeInOut(duration: 0.2), value: state.phase)
    }

    private var phaseLabel: String {
        switch state.phase {
        case .running: return "运行中"
        case .paused: return "已暂停"
        case .done: return "已结束"
        case .idle: return "待机"
        }
    }

    private var statusText: String {
        switch state.phase {
        case .running: return "运行中 · \(state.activeThreads) 线程"
        case .paused: return "已暂停"
        case .done: return "已结束"
        case .idle: return "待机"
        }
    }
}

struct MetricView: View {
    let title: String
    let value: String

    var body: some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 动作按钮

struct ActionRow: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let phase = model.state.phase
        Group {
            switch phase {
            case .running:
                HStack(spacing: 12) {
                    Button { model.pause() } label: {
                        Label("暂停", systemImage: "pause.fill")
                    }
                    .buttonStyle(GradientButtonStyle(gradient: Theme.warmGradient))

                    Button { model.finish() } label: {
                        Text("结束")
                    }
                    .buttonStyle(SoftButtonStyle(tint: Theme.danger))
                    .frame(width: 104)
                }

            case .paused:
                HStack(spacing: 12) {
                    Button { model.resume() } label: {
                        Label("继续", systemImage: "play.fill")
                    }
                    .buttonStyle(GradientButtonStyle())

                    Button { model.finish() } label: {
                        Text("结束本轮")
                    }
                    .buttonStyle(SoftButtonStyle(tint: Theme.danger))
                    .frame(width: 124)
                }

            case .idle, .done:
                Button { model.start() } label: {
                    Label(phase == .done ? "再消耗一轮" : "开始消耗", systemImage: "bolt.fill")
                }
                .buttonStyle(GradientButtonStyle())
            }
        }
    }
}

// MARK: - 节点卡片

struct NodeCard: View {
    @ObservedObject var model: AppModel
    let locked: Bool
    let onSwitch: () -> Void

    var body: some View {
        let node = model.currentNode
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("消耗节点")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: onSwitch) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.left.arrow.right")
                        Text("切换")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.azure)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Theme.azure.opacity(0.10)))
                }
                .disabled(locked)
                .opacity(locked ? 0.4 : 1)
            }

            if let node {
                Text(node.name)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                Text(node.downloadUrl)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    TagView(text: node.group.label, tint: Theme.azure)
                    if !node.region.isEmpty {
                        TagView(text: node.region, tint: Theme.teal)
                    }
                    if (node.uploadUrl ?? "").isEmpty {
                        TagView(text: "仅下行", tint: Theme.amber)
                    }
                }
            } else {
                Text("未选择节点")
                    .font(.system(size: 17, weight: .semibold))
                Text("去「节点」页添加一个地址")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

// MARK: - 参数卡片

struct ParamsCard: View {
    @ObservedObject var model: AppModel
    let locked: Bool
    let targets: [TargetOption]

    var body: some View {
        let cfg = model.settingsState
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("线程数")
                        .font(.system(size: 15, weight: .medium))
                    Text("并发连接数，越高越吃性能")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    StepButton(icon: "minus", enabled: !locked && cfg.threads > 1) {
                        model.setThreads(cfg.threads - 1)
                    }
                    Text("\(cfg.threads)")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .frame(width: 34)
                    StepButton(icon: "plus", enabled: !locked && cfg.threads < 32) {
                        model.setThreads(cfg.threads + 1)
                    }
                }
            }

            Divider().opacity(0.5)

            VStack(alignment: .leading, spacing: 8) {
                Text("目标流量")
                    .font(.system(size: 15, weight: .medium))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(targets) { item in
                            let selected = cfg.targetBytes == item.bytes
                            Button {
                                model.setTargetBytes(item.bytes)
                            } label: {
                                Text(item.label)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(selected ? Color.white : Color.primary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(
                                        Capsule().fill(
                                            selected
                                                ? AnyShapeStyle(Theme.accentGradient)
                                                : AnyShapeStyle(Color(.tertiarySystemFill))
                                        )
                                    )
                            }
                            .disabled(locked)
                            .opacity(locked ? 0.5 : 1)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Divider().opacity(0.5)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("同时上行")
                        .font(.system(size: 15, weight: .medium))
                    Text("节点需配置上传地址，否则自动跳过")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { cfg.doUpload },
                    set: { model.setDoUpload($0) }
                ))
                .labelsHidden()
                .tint(Theme.teal)
                .disabled(locked)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

// MARK: - 网络信息卡片

struct NetworkCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let net = model.netUi
        let status = net.status
        let profile = net.profile

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("当前网络")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.refreshPublicIp()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text(net.loadingIp ? "获取中…" : "刷新 IP")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.azure)
                }
                .disabled(net.loadingIp)
            }

            VStack(spacing: 9) {
                InfoRow(label: "网络", value: status.typeLabel)
                if status.isCellular {
                    InfoRow(label: "SIM 运营商", value: status.cellularLabel.isEmpty ? "—" : status.cellularLabel)
                }
                InfoRow(label: status.isWifi ? "宽带运营商" : "出口运营商", value: egressText(net))
                InfoRow(label: "本机 IP", value: status.localIp ?? "—")
                InfoRow(label: "公网 IP", value: net.publicIp ?? (net.loadingIp ? "获取中…" : "—"))
                if let profile, !profile.locationLabel.isEmpty {
                    InfoRow(label: "归属地", value: profile.locationLabel)
                }
                if let profile, !profile.asLabel.isEmpty {
                    InfoRow(label: "线路", value: profile.asLabel)
                }
            }

            if status.isWifi && profile?.mobile == true {
                NoteText(text: "该出口属于移动网络，可能连接的是手机热点或随身 Wi-Fi")
            }
            if profile?.untrusted == true {
                NoteText(text: "出口地址取自服务端，可能被代理改写，运营商仅供参考", color: Theme.danger)
            }
            if net.operatorMismatch {
                NoteText(text: "SIM 运营商与出口运营商不一致，可能走了代理、VPN 或国际漫游", color: Theme.danger)
            }
            if let err = net.ipError, !err.isEmpty {
                NoteText(text: "探测失败：\(err)", color: Theme.danger)
            }
            if let profile, !profile.source.isEmpty, !profile.untrusted {
                Text("探测源 \(profile.source)")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func egressText(_ net: NetUi) -> String {
        if !net.egressOperator.isEmpty { return net.egressOperator }
        if net.loadingIp { return "获取中…" }
        if net.profile?.lookup == "private" { return "内网出口" }
        return "—"
    }
}

// MARK: - 最近记录

struct RecordsPreview: View {
    @ObservedObject var model: AppModel

    private var items: [ConsumeRecord] {
        Array(model.recordList.prefix(6))
    }

    var body: some View {
        let list = items
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("最近消耗记录")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("累计 \(formatBytes(model.totalConsumed))")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(list) { record in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.nodeName)
                                .font(.system(size: 14, weight: .medium))
                                .lineLimit(1)
                            Text("\(formatTimestamp(record.timestamp)) · \(formatDuration(record.durationMs))")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(formatBytes(record.bytes))
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.azure)
                            Text("均 \(formatSpeed(record.avgMbps))")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 9)
                    if record.id != list.last?.id {
                        Divider().opacity(0.5)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

// MARK: - 节点选择弹层

struct NodePickerSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let enabled = model.nodes.filter { $0.enabled }
        NavigationStack {
            List {
                if enabled.isEmpty {
                    Text("暂无可用节点，请到「节点」页添加或启用")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(enabled) { node in
                        Button {
                            model.selectNode(node.id)
                            dismiss()
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(node.name)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Text(node.group.label + (node.region.isEmpty ? "" : " · " + node.region))
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                if node.id == model.currentNode?.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Theme.azure)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("选择消耗节点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
