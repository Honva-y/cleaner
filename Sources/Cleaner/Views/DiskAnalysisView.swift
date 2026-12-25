import CleanCore
import SwiftUI

@MainActor @Observable
final class DiskAnalysisModel {
    var report: DiskAnalysis?
    var volumes = [String: Int64]()
    var progress = ""
    var count = 0
    var error: String?
    var active = false
    private var worker: Task<Void, Never>?
    private var generation = 0

    func start() {
        guard !active else { return }
        generation += 1
        let token = generation
        active = true
        error = nil
        progress = "正在读取本机数据卷…"
        count = 0
        worker = Task(priority: .utility) {
            do {
                let result = try await DiskAnalyzer.scan(onVolumes: { [weak self] volumes in
                    Task { @MainActor in
                        guard let self, self.generation == token else { return }
                        self.volumes = volumes
                    }
                }) { [weak self] count, path in
                    Task { @MainActor in
                        guard let self, self.generation == token, self.active else { return }
                        self.count = count
                        self.progress = path
                    }
                }
                try Task.checkCancellation()
                report = result
            } catch is CancellationError { return }
            catch { self.error = error.localizedDescription }
            if generation == token { active = false; worker = nil }
        }
    }

    func stop() {
        generation += 1
        worker?.cancel()
        worker = nil
        active = false
    }
}

struct DiskAnalysisView: View {
    @Environment(AppModel.self) private var model
    @Binding var destination: Destination?
    @State private var tab = 0
    @State private var trail = [DiskEntry]()
    @State private var threshold: Int64 = DiskAnalyzer.largeMinimum
    @State private var expanded = Set<String>()
    @State private var query = ""
    private var analysis: DiskAnalysisModel { model.analysis }

    @Environment(\.colorScheme) private var scheme
    @State private var hovered: String?
    @State private var showDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DiskSummary(disk: analysis.active ? model.disk : analysis.report?.disk ?? model.disk,
                        volumes: analysis.active ? analysis.volumes : analysis.report?.volumes ?? [:])
            if let error = analysis.error {
                StatusNote(error, systemImage: "exclamationmark.triangle", tint: .orange).padding(.top)
            }
            if analysis.active || analysis.report == nil {
                scanState
            } else if let report = analysis.report {
                tabs(report)
                controls(report)
                GeometryReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            if tab == 2 { appList(report) }
                            else { fileList(report, compact: proxy.size.width < 650) }
                        }
                    }
                    .id(tab == 0 ? trail.last?.path ?? report.root : String(tab))
                }
                Divider()
                footer(report)
            }
        }
        .tint(scheme == .dark ? StorageStyle.lime : Color(red: 0.30, green: 0.52, blue: 0.24))
        .padding(.horizontal, 26).padding(.top, 26)
        .frame(maxWidth: 960)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .textBackgroundColor))
        .navigationTitle("磁盘空间分析")
        .navigationSubtitle(analysis.active ? "正在分析" : analysis.report.map { "分析于 " + $0.date.formatted(date: .abbreviated, time: .shortened) } ?? "")
        .toolbar {
            Button("重新分析", systemImage: "arrow.clockwise") { model.refreshDisk(); analysis.start() }
                .disabled(analysis.active).help("重新分析磁盘占用")
        }
        .onAppear {
            model.refreshDisk()
            if analysis.report == nil && !analysis.active { analysis.start() }
        }
        .onChange(of: analysis.report?.date) { trail = []; expanded = []; query = "" }
        .onChange(of: tab) { query = ""; hovered = nil }
    }

    private var scanState: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                tile("chart.pie.fill", .green)
                VStack(alignment: .leading, spacing: 4) {
                    Text(analysis.active ? "正在分析磁盘" : "分析已停止").font(.title3.bold())
                    Text("已检查 \(analysis.count.formatted()) 项").monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer()
                Button(analysis.active ? "停止分析" : "开始分析") {
                    if analysis.active { analysis.stop() } else { analysis.start() }
                }
            }
            if analysis.active {
                ProgressView().progressViewStyle(.linear).accessibilityLabel("扫描中")
                Text(analysis.progress).lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary)
                Divider()
                StatusNote("分析只读取文件信息。切换到其他页面后，扫描仍会继续。", systemImage: "lock.shield")
            }
        }
        .padding(.top, 26).frame(maxHeight: .infinity, alignment: .top)
    }

    private func tabs(_ report: DiskAnalysis) -> some View {
        HStack(spacing: 20) {
            section(0, "目录排行", "folder")
            section(1, "大文件", "doc", report.largeFiles.count)
            section(2, "应用占用", "square.grid.2x2", report.applications.count)
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) { Divider() }
        .padding(.top, 8)
    }

    private func section(_ index: Int, _ name: String, _ symbol: String, _ count: Int? = nil) -> some View {
        let selected = tab == index
        return Button { tab = index } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(name).fontWeight(selected ? .semibold : .regular)
                if let count {
                    Text(count.formatted()).font(.caption.monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.primary.opacity(0.065), in: Capsule())
                }
            }
            .foregroundStyle(selected ? Color.primary : .secondary)
            .padding(.vertical, 14)
            .overlay(alignment: .bottom) {
                if selected { Capsule().fill(.tint).frame(height: 3) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func controls(_ report: DiskAnalysis) -> some View {
        HStack(spacing: 10) {
            if tab == 0 {
                if !trail.isEmpty {
                    Button("返回", systemImage: "chevron.left") {
                        _ = trail.popLast()
                        query = ""
                    }.labelStyle(.iconOnly).buttonStyle(.borderless).help("返回上一级")
                    Button("数据卷") { trail.removeAll(); query = "" }.buttonStyle(.link)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    if let folder = trail.last {
                        Text(PathExpander.abbreviate(folder.displayPath)).lineLimit(1)
                            .truncationMode(.middle).help(folder.displayPath)
                    }
                } else {
                    Text("目录合计").font(.headline)
                    Text(report.measured.bytes).foregroundStyle(.secondary)
                    Button("我的资料库", systemImage: "books.vertical") {
                        var parent = report.root
                        for component in (PathExpander.home + "/Library").split(separator: "/") {
                            guard let entry = report.folders[parent]?.first(where: { $0.name == component }) else { break }
                            trail.append(entry)
                            parent = entry.path
                        }
                        query = ""
                    }.buttonStyle(.link)
                }
            } else if tab == 1 {
                Picker("至少", selection: $threshold) {
                    ForEach([DiskAnalyzer.largeMinimum, 500_000_000, 1_000_000_000, 5_000_000_000], id: \.self) { value in
                        Text(value.bytes).tag(value)
                    }
                }.fixedSize()
            } else {
                Text("应用本体及匹配的设置、缓存和数据").font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(tab == 2 ? "搜索应用" : "搜索当前列表", text: $query).textFieldStyle(.plain)
                if !query.isEmpty {
                    Button("清除搜索", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 9).frame(width: 164, height: 28)
                .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
        }.padding(.vertical, 12)
    }

    @ViewBuilder private func fileList(_ report: DiskAnalysis, compact: Bool) -> some View {
        let parent = trail.last?.path ?? report.root
        let entries = tab == 0 ? report.folders[parent] ?? [] : report.largeFiles.filter { $0.bytes >= threshold }
        let visible = entries.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        let total = trail.last?.bytes ?? report.measured
        let remainder = total - entries.reduce(Int64(0)) { $0 + $1.bytes }
        ForEach(visible) { entry in
            HStack(spacing: 12) {
                Button {
                    if entry.directory {
                        trail.append(entry)
                        query = ""
                    } else { model.reveal([entry.url]) }
                } label: {
                    HStack(spacing: 12) {
                        entryIcon(entry)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.name).font(.headline).lineLimit(1).truncationMode(.middle)
                            if tab == 1 {
                                Text(PathExpander.abbreviate(entry.displayPath)).font(.caption)
                                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                        }
                        Spacer(minLength: 0)
                        badge(entry)
                        if tab == 0 { share(entry.bytes, of: total, compact: compact) }
                        size(entry.bytes)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            .opacity(entry.directory ? 1 : 0)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(entry.displayPath)
                reveal(entry)
            }
            .padding(8).background(hoverFill(entry.id)).onHover { hovered = $0 ? entry.id : nil }
        }
        if tab == 0 && query.isEmpty && remainder > 0 {
            HStack {
                Text("小于 1 MB 的项目及目录本身")
                Spacer()
                size(remainder)
            }.foregroundStyle(.secondary).padding(10)
        } else if visible.isEmpty {
            emptyResults
        }
    }

    @ViewBuilder private func appList(_ report: DiskAnalysis) -> some View {
        let apps = report.applications.filter { query.isEmpty || $0.bundle.name.localizedCaseInsensitiveContains(query) }
        if apps.isEmpty { emptyResults }
        ForEach(apps) { app in
            let open = expanded.contains(app.id)
            Button {
                if open { expanded.remove(app.id) } else { expanded.insert(app.id) }
            } label: {
                HStack(spacing: 12) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundle.displayPath))
                        .resizable().frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(app.bundle.name.dropLast(4))).font(.headline).lineLimit(1)
                        Text("本体 \(app.bundle.bytes.bytes) · 关联数据 \((app.bytes - app.bundle.bytes).bytes)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    size(app.bytes)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }.padding(8).contentShape(Rectangle()).background(hoverFill(app.id))
            }.buttonStyle(.plain).onHover { hovered = $0 ? app.id : nil }
                .accessibilityHint(open ? "收起明细" : "展开明细")
            if open {
                VStack(spacing: 12) {
                    ForEach([app.bundle] + app.components) { entry in
                        HStack {
                            Text(PathExpander.abbreviate(entry.displayPath)).lineLimit(1).truncationMode(.middle)
                                .help(entry.displayPath)
                            Spacer()
                            Text(entry.bytes.bytes).monospacedDigit()
                            reveal(entry)
                        }.font(.callout)
                    }
                }.padding(14).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                    .padding(.leading, 52).padding(.bottom, 8)
            }
        }
    }

    private var emptyResults: some View {
        ContentUnavailableView("没有符合条件的项目", systemImage: "magnifyingglass")
    }

    private func size(_ bytes: Int64) -> some View {
        Text(bytes.bytes).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
            .frame(width: 90, alignment: .trailing)
    }

    private func share(_ bytes: Int64, of total: Int64, compact: Bool) -> some View {
        let ratio = min(1, Double(bytes) / Double(max(1, total)))
        return HStack(spacing: 6) {
            if !compact {
                GeometryReader { proxy in
                    Capsule().fill(.primary.opacity(0.08))
                    Capsule().fill(.tint).frame(width: proxy.size.width * ratio)
                }.frame(width: 58, height: 5)
            }
            Text(ratio, format: .percent.precision(.fractionLength(1)))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 49, alignment: .trailing)
        }.help("占当前目录的比例")
    }

    private func hoverFill(_ id: String) -> some View {
        RoundedRectangle(cornerRadius: 10).fill(.primary.opacity(hovered == id ? 0.055 : 0))
    }

    @ViewBuilder private func entryIcon(_ entry: DiskEntry) -> some View {
        if !entry.directory { tile("doc.fill", .teal) }
        else {
            switch entry.name {
            case "Users": tile("person.2.fill", .blue)
            case "Applications": tile("square.grid.2x2.fill", .purple)
            case "Library": tile("books.vertical.fill", .orange)
            case "System", "private", "usr": tile("gearshape.fill", .secondary)
            case "opt", "Developer": tile("chevron.left.forwardslash.chevron.right", .indigo)
            case "Caches": tile("externaldrive.fill", .green)
            default: tile("folder.fill", .blue)
            }
        }
    }

    private func tile(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(color)
            .frame(width: 34, height: 34).background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }

    private func footer(_ report: DiskAnalysis) -> some View {
        HStack {
            Button("统计说明", systemImage: "info.circle") { showDetails.toggle() }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .popover(isPresented: $showDetails) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("统计说明").font(.headline)
                        if let data = report.volumes["Data"] {
                            Text("目录合计 \(report.measured.bytes)，与数据卷用量相差 \(abs(data - report.measured).bytes)。")
                        }
                        Text("仅统计本机数据卷。权限限制、文件系统元数据、快照和 APFS 共享块都可能造成差异。统计值不代表可释放空间。")
                    }.fixedSize(horizontal: false, vertical: true).padding(18).frame(width: 300)
                }
            Text("·  \(report.unreadable) 项无法读取").font(.caption).foregroundStyle(.secondary)
            if !model.hasFullDiskAccess {
                Button("权限设置") { model.openFullDiskAccessSettings() }.buttonStyle(.link)
            }
            Spacer()
            Button("分类清理", systemImage: "arrow.right.circle") { destination = .overview }.buttonStyle(.link)
        }.padding(.vertical, 14)
    }

    private func reveal(_ item: DiskEntry) -> some View {
        Button("在访达中显示", systemImage: "folder") { model.reveal([item.url]) }
            .labelStyle(.iconOnly).buttonStyle(.borderless).help("在访达中显示")
    }

    private func badge(_ entry: DiskEntry) -> some View {
        let path = entry.displayPath
        let system = entry.protected || ["/System", "/private", "/usr", "/Library", "/cores"].contains {
            path == $0 || path.hasPrefix($0 + "/")
        }
        let blocked = model.settings.protectedPaths.map(PathExpander.expandTokens).contains {
            path == $0 || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/")
        }
        let cache = BuiltinRules.all.first { $0.id == "system.user-caches" }
        let matches = (path as NSString).deletingLastPathComponent == PathExpander.home + "/Library/Caches" && (cache.map { rule in
            rule.paths.contains { PathExpander.matches(path, pattern: $0) } &&
                !rule.exclude.contains { PathExpander.matches(path, pattern: $0) }
        } ?? false)
        let label = blocked ? "已保护" : system ? "系统 / 只读" : matches ? "可清理缓存" : "需确认"
        let tint: Color = blocked || system ? .secondary : matches ? .green :
            (scheme == .dark ? .orange : Color(red: 0.65, green: 0.34, blue: 0.04))
        return Text(label).font(.caption).foregroundStyle(tint)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(tint.opacity(0.09), in: Capsule()).frame(width: 78)
    }
}

private struct DiskSummary: View {
    let disk: DiskSpace?
    let volumes: [String: Int64]
    private let systemColor = Color(red: 0.44, green: 0.83, blue: 0.78)
    private let swapColor = Color(red: 1, green: 0.78, blue: 0.47)

    var body: some View {
        if let disk {
            let used = max(0, disk.used)
            let data = min(used, volumes["Data"] ?? used)
            let swap = min(used - data, volumes["VM"] ?? 0)
            let system = used - data - swap
            let total = Double(max(1, disk.total))
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Label(FileManager.default.displayName(atPath: "/") + "  ·  已用空间", systemImage: "internaldrive")
                        .font(.headline).foregroundStyle(.white.opacity(0.84))
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(used.bytes).font(.system(size: 36, weight: .semibold)).fixedSize()
                        Text("/ \(disk.total.bytes)").font(.title3).foregroundStyle(.white.opacity(0.7))
                    }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.68)
                    HStack(spacing: 16) {
                        legend(volumes["Data"] == nil ? "已用" : "数据卷", data, StorageStyle.lime)
                        if system > 0 { legend("系统及其他卷", system, systemColor) }
                        if swap > 0 { legend("交换空间", swap, swapColor) }
                    }.padding(.top, 6)
                }
                Spacer(minLength: 0)
                ZStack {
                    Circle().stroke(.white.opacity(0.16), lineWidth: 11)
                    segment(0, data, total, StorageStyle.lime)
                    segment(data, data + system, total, systemColor)
                    segment(data + system, used, total, swapColor)
                    VStack(spacing: 3) {
                        Text(Double(used) / total, format: .percent.precision(.fractionLength(0)))
                            .font(.system(size: 25, weight: .semibold)).monospacedDigit()
                        Text("可用 \(disk.available.bytes)").font(.caption).foregroundStyle(.white.opacity(0.8))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(width: 90)
                }.frame(width: 116, height: 116).padding(.horizontal, 10)
            }.foregroundStyle(.white).padding(24).storageBanner()
        }
    }

    private func segment(_ start: Int64, _ end: Int64, _ total: Double, _ tint: Color) -> some View {
        let gap = min(0.003, Double(end - start) / total / 4)
        return Circle().trim(from: Double(start) / total + gap, to: Double(end) / total - gap)
            .stroke(tint, lineWidth: 11).rotationEffect(.degrees(-90))
    }

    private func legend(_ name: String, _ bytes: Int64, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(name).font(.caption).foregroundStyle(.white.opacity(0.8))
            }
            Text(bytes.bytes).font(.headline.monospacedDigit())
        }.lineLimit(1).fixedSize()
    }
}
