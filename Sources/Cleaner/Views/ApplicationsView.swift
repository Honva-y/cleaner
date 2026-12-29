import CleanCore
import SwiftUI

struct ApplicationsView: View {
    let showResidues: () -> Void
    @Environment(AppModel.self) private var model
    @State private var apps: [InstalledApp] = []
    @State private var running = RunningAppsSnapshot()
    @State private var query = ""
    @State private var largestFirst = true
    @State private var refreshID = UUID()
    @State private var loading = true
    @State private var pending: UninstallBatch?
    @State private var selection = Set<URL>()
    @State private var message: String?
    @State private var failure: String?
    private let uninstaller = AppUninstaller()

    private var results: [InstalledApp] {
        apps.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                || $0.url.lastPathComponent.localizedCaseInsensitiveContains(query)
                || $0.bundleID.localizedCaseInsensitiveContains(query)
        }.sorted {
            if largestFirst && $0.size != $1.size { return $0.size > $1.size }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    var body: some View {
        let visible = results
        let eligible = Set(visible.filter { !$0.isRunning(in: running) }.map(\.id))
        let selected = apps.filter { selection.contains($0.id) }
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Toggle("全选当前", isOn: Binding(
                    get: { !eligible.isEmpty && eligible.isSubset(of: selection) },
                    set: { select in
                        if select { selection.formUnion(eligible) }
                        else { selection.subtract(eligible) }
                    }
                ))
                .toggleStyle(.checkbox).fixedSize()
                .disabled(eligible.isEmpty || loading)
                .help("只影响当前搜索结果中未运行的应用")
                PanelSearch(placeholder: "搜索应用名称或标识符", query: $query)
                Menu {
                    Picker("排序", selection: $largestFirst) {
                        Text("占用从大到小").tag(true)
                        Text("按名称").tag(false)
                    }.pickerStyle(.inline)
                } label: {
                    Label(largestFirst ? "占用从大到小" : "按名称", systemImage: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton).fixedSize().tint(.primary)
                .help("排序")
                Button("检测卸载残留", systemImage: "archivebox", action: showResidues)
                    .buttonStyle(PanelButtonStyle()).fixedSize()
            }
            .font(.system(size: 12)).padding(.horizontal, 16).padding(.vertical, 14)
            Divider()
            if loading {
                ProgressView("正在统计应用大小…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visible.isEmpty {
                ContentUnavailableView(query.isEmpty ? "没有可卸载的应用" : "没有匹配的应用",
                                       systemImage: "square.grid.2x2")
            } else {
                List(visible) { app in
                    row(app)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
            Divider()
            HStack(spacing: 12) {
                if selected.isEmpty {
                    Text(message ?? "勾选多个应用可批量卸载，默认保留设置和缓存。")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("打开废纸篓", systemImage: "trash") { NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash")) }
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("已选 \(selected.count) 个应用 · \(selected.reduce(Int64(0)) { $0 + $1.size }.bytes)")
                            .font(.headline.monospacedDigit())
                        let hidden = selection.subtracting(eligible).count
                        if hidden > 0 {
                            Text("含当前搜索结果之外的 \(hidden) 个应用").font(.caption).foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    Button("清空选择") { selection.removeAll() }
                    Button("卸载所选…") { pending = UninstallBatch(selected) }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                }
            }
            .font(.system(size: 12)).buttonStyle(PanelButtonStyle())
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .panelCard()
        .padding(.horizontal, 24).padding(.vertical, 18)
        .background(Color.primary.opacity(0.035))
        .navigationTitle("应用卸载")
        .navigationSubtitle(loading ? "" : "\(visible.count) 个应用 · 占用 \(visible.reduce(Int64(0)) { $0 + $1.size }.bytes)")
        .toolbar {
            Button("刷新应用列表", systemImage: "arrow.clockwise") { refreshID = UUID() }
                .disabled(loading)
        }
        .task(id: refreshID) {
            selection.removeAll()
            loading = true
            message = nil
            do {
                let scanned = try await uninstaller.scan(protectedPaths: model.settings.protectedPaths)
                try Task.checkCancellation()
                apps = scanned
                running = .current()
            } catch is CancellationError { return }
            catch {
                apps = []
                failure = error.localizedDescription
            }
            loading = false
        }
        .onChange(of: model.settings.protectedPaths) { refreshID = UUID() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in running = .current() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in running = .current() }
        .onChange(of: running.bundleIDs) { pruneSelection() }
        .onChange(of: running.names) { pruneSelection() }
        .sheet(item: $pending) { batch in
            UninstallSheet(batch: batch) { result in
                apps.removeAll { result.removed.contains($0.id) }
                selection.subtract(result.removed)
                message = "已将 \(result.removed.count) 个应用移到废纸篓。"
                model.refreshDisk()
                running = .current()
            }
        }
        .alert("操作未完成", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) { Button("好") {} } message: { Text(failure ?? "") }
    }

    private func pruneSelection() {
        selection.subtract(apps.filter { $0.isRunning(in: running) }.map(\.id))
    }

    private func row(_ app: InstalledApp) -> some View {
        HStack(spacing: 12) {
            Toggle("选择\(app.name)", isOn: Binding(
                get: { selection.contains(app.id) },
                set: { checked in
                    if checked { selection.insert(app.id) } else { selection.remove(app.id) }
                }
            )).labelsHidden().toggleStyle(.checkbox).disabled(app.isRunning(in: running))
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                .resizable().frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.headline).lineLimit(1)
                Text(PathExpander.abbreviate(app.url.path)).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Text(app.size.bytes).monospacedDigit()
            Button("在访达中显示", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([app.url])
            }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).help("在访达中显示")
            Group {
                if app.isRunning(in: running) {
                    Text("运行中").font(.callout).foregroundStyle(.secondary).help("退出应用后即可卸载")
                } else {
                    Button("卸载…") { pending = UninstallBatch([app]) }
                        .buttonStyle(PanelButtonStyle(compact: true))
                }
            }.frame(width: 72)
        }.padding(.vertical, 5).help(app.bundleID)
    }
}

private struct UninstallSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    let batch: UninstallBatch
    let complete: (UninstallBatch.Result) -> Void
    private enum Mode: String, CaseIterable { case app = "仅应用", basic = "设置和缓存", deep = "深度卸载" }
    @State private var mode: Mode = .app
    @State private var loadedMode: Mode?
    @State private var excluded = Set<URL>()
    @State private var items: [URL: [AppDataItem]]?
    @State private var current: InstalledApp?
    @State private var completed = 0
    @State private var result: UninstallBatch.Result?
    private let service = AppUninstaller()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let result {
                Text("已移除 \(result.removed.count) 个应用").font(.title2.bold())
                Text("以下项目未移除").foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(result.failures) { failure in
                            Text(PathExpander.abbreviate(failure.path)).textSelection(.enabled)
                            Text(failure.reason).foregroundStyle(.secondary)
                            Divider()
                        }
                    }
                }.frame(maxHeight: 280)
                HStack { Spacer(); Button("完成") { dismiss() }.keyboardShortcut(.defaultAction) }
            } else if let current {
                Text("正在卸载 \(current.name)").font(.headline)
                ProgressView(value: Double(completed), total: Double(batch.apps.count))
                Text("已处理 \(completed) / \(batch.apps.count)").foregroundStyle(.secondary)
            } else {
                confirmation
            }
        }
        .padding(24).frame(width: 530)
        .interactiveDismissDisabled(current != nil)
        .task(id: mode) {
            loadedMode = nil
            excluded.removeAll()
            items = nil
            guard mode != .app else { return }
            var found = [URL: [AppDataItem]]()
            var seen = Set<URL>()
            for app in batch.apps {
                guard !Task.isCancelled else { return }
                let data = await service.relatedData(for: app, protectedPaths: model.settings.protectedPaths, deep: mode == .deep)
                found[app.id] = data.filter { seen.insert($0.id).inserted }
            }
            if !Task.isCancelled { items = found; loadedMode = mode }
        }
    }

    @ViewBuilder private var confirmation: some View {
        let found = mode != .app && mode == loadedMode ? (items ?? [:]) : [:]
        let data = found.mapValues { $0.filter { !excluded.contains($0.id) } }
        let total = batch.apps.reduce(Int64(0)) { $0 + $1.size } + data.values.joined().reduce(Int64(0)) { $0 + $1.size }
        Text(batch.apps.count == 1 ? "卸载“\(batch.apps[0].name)”？" : "卸载所选的 \(batch.apps.count) 个应用？")
            .font(.title2.weight(.semibold))
        Picker("卸载方式", selection: $mode) {
            ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden()
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(batch.apps) { app in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                            .resizable().frame(width: 36, height: 36)
                        VStack(alignment: .leading) {
                            Text(app.name).font(.headline)
                            Text(app.url.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        Spacer()
                        Text(app.size.bytes).monospacedDigit()
                    }
                    ForEach(found[app.id] ?? []) { item in
                        HStack {
                            Toggle("移除" + item.url.lastPathComponent, isOn: Binding(
                                get: { !excluded.contains(item.id) },
                                set: { if $0 { excluded.remove(item.id) } else { excluded.insert(item.id) } }
                            )).labelsHidden().toggleStyle(.checkbox)
                            Text(PathExpander.abbreviate(item.url.path)).textSelection(.enabled)
                            Spacer()
                            Text(item.size.bytes).monospacedDigit()
                            Button("在访达中显示", systemImage: "magnifyingglass") { model.reveal([item.url]) }
                                .labelStyle(.iconOnly).buttonStyle(.borderless)
                        }.font(.callout).foregroundStyle(.secondary).padding(.leading, 12)
                    }
                    Divider()
                }
            }
        }.frame(maxHeight: 290).fixedSize(horizontal: false, vertical: true)
        if mode != .app && loadedMode != mode {
            HStack { ProgressView().controlSize(.small); Text("正在统计关联文件…") }
        } else if mode != .app && found.values.allSatisfy({ $0.isEmpty }) {
            Text("未找到可安全移除的关联文件，本次仅移除应用。").foregroundStyle(.secondary)
        }
        if mode == .deep {
            Label("会移除勾选的应用数据、插件、配置、缓存和日志，可能包含聊天记录、工作区历史或本地数据库。请逐项核对。", systemImage: "exclamationmark.triangle.fill")
                .font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        } else {
            Text(mode == .basic ? "同时移除勾选的设置和缓存，保留其他应用数据。" : "保留应用数据和设置。清空废纸篓前可在访达中恢复应用。")
                .font(.callout).foregroundStyle(.secondary)
        }
        HStack {
            Text("合计 \(total.bytes)").font(.headline)
            Spacer()
            Button("取消", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button("移到废纸篓", role: .destructive) { execute(data) }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(mode != .app && loadedMode != mode)
        }.controlSize(.large)
    }

    private func execute(_ data: [URL: [AppDataItem]]) {
        guard current == nil else { return }
        current = batch.apps.first
        Task {
            let outcome = await batch.run { app in
                current = app
                defer { completed += 1 }
                return try await service.uninstall(app, protectedPaths: model.settings.protectedPaths, data: data[app.id] ?? [])
            }
            complete(outcome)
            current = nil
            if outcome.failures.isEmpty { dismiss() } else { result = outcome }
        }
    }
}
