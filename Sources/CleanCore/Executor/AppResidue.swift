import AppKit
import Foundation

// 路径只来自完整标识符、已知的产品目录和明确的版本规则，不按任意名称模糊匹配。
struct AppDataOwner: Sendable {
    let id: String
    let name: String
    let support: String?
    let extensions: String?
    let jetBrains: String?

    init(_ id: String, _ name: String, support: String? = nil, extensions: String? = nil, jetBrains: String? = nil) {
        self.id = id
        self.name = name
        self.support = support
        self.extensions = extensions
        self.jetBrains = jetBrains
    }

    init(_ app: InstalledApp) {
        self = Self.known.first { $0.id == app.bundleID } ?? Self(app.bundleID, app.name)
    }

    static let known: [Self] = [
        Self("com.todesktop.230313mzl4w4u92", "Cursor", support: "Cursor", extensions: ".cursor"),
        Self("com.adspower.global", "AdsPower", support: "adspower_global"),
        Self("com.tencent.mac.marvis", "Marvis", support: "marvis"),
        Self("com.trae.app", "Trae", support: "Trae", extensions: ".trae"),
        Self("cn.trae.app", "Trae CN", support: "Trae CN", extensions: ".trae-cn"),
        Self("com.microsoft.VSCode", "Visual Studio Code", support: "Code", extensions: ".vscode"),
        Self("com.jetbrains.intellij", "IntelliJ IDEA", jetBrains: "IntelliJIdea"),
        Self("com.jetbrains.intellij.ce", "IntelliJ IDEA CE", jetBrains: "IdeaIC"),
        Self("com.jetbrains.datagrip", "DataGrip", jetBrains: "DataGrip"),
        Self("com.jetbrains.pycharm", "PyCharm", jetBrains: "PyCharm"),
        Self("com.jetbrains.goland", "GoLand", jetBrains: "GoLand"),
        Self("com.jetbrains.WebStorm", "WebStorm", jetBrains: "WebStorm"),
        Self("com.jetbrains.CLion", "CLion", jetBrains: "CLion"),
        Self("com.jetbrains.PhpStorm", "PhpStorm", jetBrains: "PhpStorm"),
        Self("com.jetbrains.rider", "Rider", jetBrains: "Rider"),
        Self("com.anthropic.claudefordesktop", "Claude", support: "Claude"),
        Self("com.electron.lark", "飞书", support: "LarkShell"),
        Self("com.google.Chrome", "Google Chrome", support: "Google/Chrome"),
        Self("com.citrolabs.ego.lite", "ego lite", support: "Citro Labs/ego lite"),
        Self("com.openai.codex", "Codex", support: "Codex"),
        Self("com.t3tools.t3code", "T3 Code", support: "t3code-v2"),
        Self("com.google.antigravity", "Antigravity", support: "Antigravity"),
        Self("com.hnc.Discord", "Discord", support: "discord"),
        Self("cn.apifox.app", "Apifox", support: "Apifox"),
    ]

    func paths(home: String, deep: Bool) -> [URL] {
        guard id.range(of: #"^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+\z"#, options: .regularExpression) != nil,
              !id.lowercased().hasPrefix("com.apple."), id.lowercased() != "com.cleaner.app" else { return [] }
        let lib = home + "/Library"
        let sandbox = lib + "/Containers/" + id + "/Data/Library"
        var paths = [String]()
        for base in [lib, sandbox] {
            paths.append(base + "/Preferences/" + id + ".plist")
            if deep && base == sandbox {
                // 仅限独立沙盒内的三个数据目录，排除 Documents 和共享容器。
                paths += [base + "/Application Support", base + "/Caches", base + "/Logs"]
            } else {
                paths.append(base + "/Caches/" + id)
                if deep { paths += [base + "/Application Support/" + id, base + "/Logs/" + id] }
            }
        }
        if deep {
            paths += [lib + "/HTTPStorages/" + id, lib + "/WebKit/" + id,
                      lib + "/Saved Application State/" + id + ".savedState"]
            if let support {
                paths.append(lib + "/Application Support/" + support)
                if !support.contains("/") {
                    paths += [lib + "/Logs/" + support, lib + "/Caches/" + support]
                }
            }
            if let extensions { paths.append(home + "/" + extensions + "/extensions") }
            if let jetBrains {
                for category in ["Application Support", "Caches", "Logs"] {
                    let parent = lib + "/" + category + "/JetBrains"
                    guard PathExpander.realPath(parent) == parent,
                          let names = try? FileManager.default.contentsOfDirectory(atPath: parent) else { continue }
                    for version in names where version.hasPrefix(jetBrains) {
                        let suffix = String(version.dropFirst(jetBrains.count))
                        if suffix.range(of: #"^20[0-9]{2}\.[0-9]+(?:\.[0-9]+)?\z"#, options: .regularExpression) != nil {
                            paths.append(parent + "/" + version)
                        }
                    }
                }
            }
        }
        return paths.map { URL(fileURLWithPath: $0) }
    }
}

public struct AppResidue: Identifiable, Sendable {
    public enum Source: String, Sendable {
        case history = "卸载记录"
        case known = "应用规则"
        case inferred = "待核实"
    }
    let owner: AppDataOwner
    public let source: Source
    public var id: String { owner.id }
    public var name: String { owner.name }
    public let items: [AppDataItem]
    public var size: Int64 { items.reduce(0) { $0 + $1.size } }
}

extension AppUninstaller {
    // 同时检查安装目录、系统登记的其他副本及正在运行的进程。受保护的应用也视为已安装。
    func isPresent(_ owner: AppDataOwner, running: RunningAppsSnapshot, ignoring: URL? = nil) -> Bool {
        if running.bundleIDs.contains(where: { $0.caseInsensitiveCompare(owner.id) == .orderedSame })
            || running.names.contains(owner.name.lowercased()) { return true }
        if home == PathExpander.home {
            let urls = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: owner.id)
            if urls.contains(where: { url in
                url.path != ignoring?.path && !url.pathComponents.contains(".Trash")
                    && !url.pathComponents.contains(".Trashes") && FileInfo.exists(url.path)
            }) { return true }
        }
        for root in roots where FileInfo.exists(root) {
            guard let apps = try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: root),
                includingPropertiesForKeys: nil) else { return true }
            for url in apps where url.pathExtension.lowercased() == "app" && url.path != ignoring?.path {
                if url.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(owner.name) == .orderedSame { return true }
                if let id = Bundle(url: url)?.bundleIdentifier, id.caseInsensitiveCompare(owner.id) == .orderedSame { return true }
            }
        }
        return false
    }

    public func residues(protectedPaths: [String]) async throws -> [AppResidue] {
        let running = await RunningAppsSnapshot.current()
        return try findResidues(protectedPaths: protectedPaths, running: running)
    }

    func findResidues(protectedPaths: [String], running: RunningAppsSnapshot) throws -> [AppResidue] {
        var owners = AppDataOwner.known
        let history = journal?.uninstalledApps() ?? [:]
        let recorded = Set(history.keys.map { $0.lowercased() })
        for (id, name) in history where !owners.contains(where: { $0.id.lowercased() == id.lowercased() }) {
            owners.append(AppDataOwner(id, name))
        }
        let guardrail = SafetyGuard(protectedPaths: protectedPaths, allowedRoots: [home], home: home)
        var groups = [AppResidue]()
        var seen = Set<String>()
        for owner in owners {
            try Task.checkCancellation()
            guard !isPresent(owner, running: running) else { continue }
            var items = [AppDataItem]()
            for path in owner.paths(home: home, deep: true) {
                try Task.checkCancellation()
                if let item = dataItem(path, guardrail: guardrail, measure: true),
                   seen.insert(path.path).inserted { items.append(item) }
            }
            if !items.isEmpty {
                let source: AppResidue.Source = recorded.contains(owner.id.lowercased()) ? .history : .known
                groups.append(AppResidue(owner: owner, source: source, items: items.sorted { $0.size > $1.size }))
            }
        }
        groups += try discoverResidues(excluding: Set(owners.map { $0.id.lowercased() }),
                                      guardrail: guardrail, running: running)
        return groups.sorted { $0.size == $1.size ? $0.id < $1.id : $0.size > $1.size }
    }

    public func removeResidues(_ groups: [AppResidue], selected: Set<String>, protectedPaths: [String]) async -> CleanReport {
        var report = CleanReport()
        for group in groups where group.items.contains(where: { selected.contains($0.url.path) }) {
            let running = await RunningAppsSnapshot.current()
            remove(group, selected: selected, protectedPaths: protectedPaths, running: running, report: &report) {
                try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
            }
        }
        if report.cleanedItems > 0 || !report.failures.isEmpty { journal?.recordSession(report) }
        return report
    }

    func remove(_ group: AppResidue, selected: Set<String>, protectedPaths: [String],
                running: RunningAppsSnapshot, report: inout CleanReport, trash: (URL) throws -> Void) {
        let guardrail = SafetyGuard(protectedPaths: protectedPaths, allowedRoots: [home], home: home)
        let allowed = Set(group.owner.paths(home: home, deep: true).map(\.path))
        let rule = Rule(id: "applications.residue", name: "卸载残留 · " + group.name, category: .system,
                        risk: .manual, action: .trash, summary: "", paths: [])
        for item in group.items where selected.contains(item.url.path) {
            let url = item.url
            do {
                guard !isPresent(group.owner, running: running),
                      group.source != .inferred || !hasInstalledParent(group.id, running: running) else {
                    throw Refusal(reason: "应用已安装或正在运行，已保留数据")
                }
                guard allowed.contains(url.path), let current = dataItem(url, guardrail: guardrail, measure: false),
                      current.device == item.device, current.inode == item.inode else {
                    throw Refusal(reason: "路径受保护、已变更或无法访问")
                }
                try trash(url)
                report.cleanedItems += 1
                report.trashedBytes += item.size
                journal?.append(.init(rule: rule, path: url.path, action: .trash, result: "ok", message: nil))
            } catch {
                report.failures.append(CleanFailure(path: url.path, reason: error.localizedDescription))
                journal?.append(.init(rule: rule, path: url.path, action: .trash, result: "failed", message: error.localizedDescription))
            }
        }
    }
}

/// 全选和整组选择只修改当前范围，保留搜索隐藏的选择。
public struct ResidueSelectionScope {
    public let paths: Set<String>

    public init(_ paths: [String]) {
        self.paths = Set(paths)
    }

    public func isAllSelected(in selection: Set<String>) -> Bool {
        !paths.isEmpty && paths.isSubset(of: selection)
    }

    public func toggle(_ selection: inout Set<String>) {
        if isAllSelected(in: selection) { selection.subtract(paths) }
        else { selection.formUnion(paths) }
    }
}
