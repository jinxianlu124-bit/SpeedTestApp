import SwiftUI

// MARK: - 节点管理页

struct NodesView: View {
    @ObservedObject var model: AppModel
    @State private var showAdd = false

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    header

                    HStack(spacing: 10) {
                        Button {
                            model.refreshRemoteNodes()
                        } label: {
                            Label("同步云端", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(SoftButtonStyle())

                        Button {
                            showAdd = true
                        } label: {
                            Label("添加节点", systemImage: "plus")
                        }
                        .buttonStyle(GradientButtonStyle())
                    }

                    if !model.lastSync.isEmpty {
                        Text("上次同步：\(model.lastSync)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    ForEach(OperatorGroup.allCases) { op in
                        let group = model.nodes.filter { $0.group == op }
                        if !group.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("\(op.label) · \(group.count)")
                                    .font(.system(size: 14, weight: .semibold))
                                    .padding(.top, 6)
                                ForEach(group) { node in
                                    NodeRow(
                                        node: node,
                                        onToggle: { model.toggleNode(node.id, enabled: $0) },
                                        onRemove: { model.removeNode(node.id) }
                                    )
                                }
                            }
                        }
                    }

                    if model.nodes.isEmpty {
                        Text("暂无节点。请先同步云端配置或手动添加。")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .padding(.top, 12)
                    }

                    Color.clear.frame(height: 28)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
            }
        }
        .sheet(isPresented: $showAdd) {
            AddNodeSheet(model: model)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("节点管理")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("内置节点是公共下载源，运营商分组只是推荐映射。消耗量准不准，取决于地址本身是否按量计费，建议换成你自己的资源地址。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }
}

// MARK: - 节点行

struct NodeRow: View {
    let node: Node
    let onToggle: (Bool) -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(node.name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    if !node.builtin {
                        Text("自建")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.amber)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.amber.opacity(0.14)))
                    }
                }
                Text([node.region, node.downloadUrl].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if (node.uploadUrl ?? "").isEmpty {
                    Text("未配置上行地址")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 4)

            Toggle("", isOn: Binding(get: { node.enabled }, set: { onToggle($0) }))
                .labelsHidden()
                .tint(Theme.teal)
                .scaleEffect(0.85)
                .frame(width: 46)

            if !node.builtin {
                Button(action: onRemove) {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.danger.opacity(0.9))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Theme.danger.opacity(0.10)))
                }
                .buttonStyle(.plain)
            }
        }
        .cardStyle(padding: 12)
    }
}

// MARK: - 添加节点弹层

struct AddNodeSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var group: OperatorGroup = .other
    @State private var region = ""
    @State private var downloadUrl = ""
    @State private var uploadUrl = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("节点名称", text: $name)
                    Picker("运营商分组", selection: $group) {
                        ForEach(OperatorGroup.allCases) { op in
                            Text(op.label).tag(op)
                        }
                    }
                    TextField("地区（可选）", text: $region)
                }

                Section("地址") {
                    TextField("消耗地址（必填，http/https）", text: $downloadUrl)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("上传地址（可空）", text: $uploadUrl)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                if let error {
                    Section {
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.danger)
                    }
                }

                Section {
                    Text("消耗地址建议支持 Range 请求；上传地址需接受 POST 大文件。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("添加自建节点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
        }
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = downloadUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty || d.isEmpty {
            error = "名称与消耗地址不能为空"
            return
        }
        if !d.hasPrefix("http://") && !d.hasPrefix("https://") {
            error = "地址需以 http:// 或 https:// 开头"
            return
        }
        error = nil
        let up = uploadUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let node = Node(
            id: "custom-\(Int(Date().timeIntervalSince1970 * 1000))",
            name: n,
            op: group,
            region: region.trimmingCharacters(in: .whitespacesAndNewlines),
            downloadUrl: d,
            uploadUrl: up.isEmpty ? nil : up,
            builtin: false,
            enabled: true
        )
        model.addCustomNode(node)
        dismiss()
    }
}
