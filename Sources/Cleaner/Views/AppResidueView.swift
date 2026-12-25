import CleanCore
import SwiftUI

struct AppResidueView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var expanded = Set<String>()
    @State private var groups = [AppResidue]()
    @State private var selected = Set<String>()
    @State private var refreshID = UUID()
    @State private var scanning = true
    @State private var confirming = false
    @State private var removing = false
    @State private var message: String?
    @State private var failure: String?
    private let service = AppUninstaller()

    private var chosen: [AppDataItem] {
        groups.flatMap(\.items).filter { selected.contains($0.url.path) }
    }

    private var results: [AppResidue] {
        groups.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
            || $0.id.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        let visible = results
        let scope = ResidueSelectionScope(visible.flatMap { $0.items.map(\.url.path) })
        VStack(spacing: 0) {
            if scanning {
                ProgressView("正在检查已卸载应用的关联文件…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if groups.isEmpty {
                ContentUnavailableView("未发现疑似卸载残留", systemImage: "checkmark.seal",
                    description: Text("已检查卸载记录、应用规则及可访问的用户资源库目录。"))
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("疑似残留 · \(groups.count) 个应用 · \(groups.reduce(Int64(0)) { $0 + $1.size }.bytes)")
                            .font(.title3.bold())
                        Spacer()
                        TextField("搜索应用或标识符", text: $query)
                            .textFieldStyle(.roundedBorder).frame(maxWidth: 210)
                    }
                    Text("全选包含待核实项，可能涉及其他应用仍在使用的数据。清理前请核对路径。")
                        .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).card().padding()
                List(visible) { group in
                    DisclosureGroup(isExpanded: Binding(
                        get: { expanded.contains(group.id) },
                        set: { if $0 { expanded.insert(group.id) } else { expanded.remove(group.id) } }
                    )) {
                        ForEach(group.items) { item in
                            itemRow(item)
                        }
                    } label: {
                        groupHeader(group)
                    }
                }.listStyle(.inset)
                    .overlay { if visible.isEmpty { ContentUnavailableView.search(text: query) } }
            }
            Divider()
            HStack {
                Text(selected.isEmpty ? (message ?? "默认不选中任何残留") :
                     "已选 \(chosen.count) 项 · \(chosen.reduce(Int64(0)) { $0 + $1.size }.bytes)")
                    .font(.headline)
                Spacer()
                if !selected.isEmpty && selected != scope.paths {
                    Button("清空选择") { selected.removeAll() }
                        .help("同时取消搜索结果之外的选择")
                }
                Button(scope.isAllSelected(in: selected)
                       ? (query.isEmpty ? "取消全选" : "取消全选当前")
                       : (query.isEmpty ? "全选" : "全选当前")) {
                    scope.toggle(&selected)
                }
                .disabled(scope.paths.isEmpty || scanning || removing)
                .help("仅切换当前列表中的所有残留，包括待核实项和折叠的分组")
                Button("清理所选…") { confirming = true }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(selected.isEmpty || scanning)
            }.padding().background(.bar)
        }
        .navigationTitle("卸载残留")
        .toolbar {
            Button("重新扫描残留", systemImage: "arrow.clockwise") {
                message = nil
                refreshID = UUID()
            }.disabled(scanning || removing)
        }
        .task(id: refreshID) {
            scanning = true
            selected.removeAll()
            do {
                let results = try await service.residues(protectedPaths: model.settings.protectedPaths)
                try Task.checkCancellation()
                groups = results
                expanded = []
                query = ""
            } catch is CancellationError { return }
            catch { failure = error.localizedDescription }
            scanning = false
        }
        .onChange(of: model.settings.protectedPaths) { if !removing { refreshID = UUID() } }
        .sheet(isPresented: $confirming) {
            if removing {
                ProgressView("正在移到废纸篓…").padding(44).interactiveDismissDisabled()
            } else {
                confirmation
            }
        }
        .alert("部分项目未处理", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) { Button("好") {} } message: { Text(failure ?? "") }
    }

    private func groupHeader(_ group: AppResidue) -> some View {
        let scope = ResidueSelectionScope(group.items.map(\.url.path))
        let inferred = group.source == .inferred
        return HStack(spacing: 12) {
            Image(systemName: inferred ? "questionmark.folder" : "archivebox")
                .foregroundStyle(inferred ? Color.orange : Color.accentColor)
                .font(.title2).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(group.name).font(.headline).lineLimit(1)
                    Text(group.source.rawValue).font(.caption).foregroundStyle(.secondary)
                }
                Text(group.id).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(group.id)
            }
            Spacer()
            Text("\(scope.paths.count) 项").foregroundStyle(.secondary)
            Text(group.size.bytes).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
            Button(scope.isAllSelected(in: selected) ? "取消选择" : "选择这组") {
                scope.toggle(&selected)
                if inferred && scope.isAllSelected(in: selected) { expanded.insert(group.id) }
            }.buttonStyle(.link)
        }.padding(.vertical, 8)
    }

    private func itemRow(_ item: AppDataItem) -> some View {
        let path = item.url.path
        return HStack(spacing: 10) {
            Toggle("选择" + path, isOn: Binding(
                get: { selected.contains(path) },
                set: { if $0 { selected.insert(path) } else { selected.remove(path) } }
            )).labelsHidden().toggleStyle(.checkbox)
            Text(PathExpander.abbreviate(path)).lineLimit(2).truncationMode(.middle).help(path)
            Spacer()
            Text(item.size.bytes).monospacedDigit()
            Button("在访达中显示", systemImage: "magnifyingglass") { model.reveal([item.url]) }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("在访达中显示")
        }.padding(.vertical, 5)
    }

    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("将 \(chosen.count) 项残留移到废纸篓？").font(.title2.bold())
            Text("请核对以下路径。清空废纸篓后，相关历史和本地数据将无法从废纸篓恢复。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            let uncertain = groups.filter { $0.source == .inferred }
                .flatMap(\.items).filter { selected.contains($0.url.path) }
            if !uncertain.isEmpty {
                Label("含 \(uncertain.count) 项待核实数据，可能包含账号和工作区。请确认已不再使用。", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            List(chosen) { item in
                HStack {
                    if uncertain.contains(where: { $0.id == item.id }) {
                        Text("待核实").font(.caption).foregroundStyle(.orange).fixedSize()
                    }
                    Text(PathExpander.abbreviate(item.url.path)).textSelection(.enabled)
                    Spacer()
                    Text(item.size.bytes).monospacedDigit()
                }.padding(.vertical, 4)
            }.frame(height: 225)
            HStack {
                Text("合计 \(chosen.reduce(Int64(0)) { $0 + $1.size }.bytes)").font(.headline)
                Spacer()
                Button("取消", role: .cancel) { confirming = false }.keyboardShortcut(.cancelAction)
                Button("移到废纸篓", role: .destructive) { remove() }
                    .buttonStyle(.borderedProminent).tint(.red).disabled(chosen.isEmpty)
            }.controlSize(.large)
        }.padding(24).frame(width: 530)
    }

    private func remove() {
        guard !removing else { return }
        removing = true
        Task {
            let report = await service.removeResidues(groups, selected: selected, protectedPaths: model.settings.protectedPaths)
            confirming = false
            removing = false
            message = "已将 \(report.cleanedItems) 项移到废纸篓 · \(report.trashedBytes.bytes)"
            if !report.failures.isEmpty {
                failure = report.failures.map { PathExpander.abbreviate($0.path) + " · " + $0.reason }.joined(separator: "\n")
            }
            model.refreshDisk()
            refreshID = UUID()
        }
    }
}
