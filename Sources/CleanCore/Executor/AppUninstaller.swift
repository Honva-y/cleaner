import Foundation

public struct InstalledApp: Identifiable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let bundleID: String
    public let size: Int64
    let device: dev_t
    let inode: ino_t

    public func isRunning(in snapshot: RunningAppsSnapshot) -> Bool {
        snapshot.bundleIDs.contains(bundleID) ||
            snapshot.names.contains(url.deletingPathExtension().lastPathComponent.lowercased())
    }
}

public struct AppDataItem: Identifiable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let size: Int64
    let device: dev_t
    let inode: ino_t
}

public struct AppUninstaller: Sendable {
    let home: String
    let roots: [String]
    let journal: Journal?

    public init() {
        self.init(roots: ["/Applications", PathExpander.home + "/Applications"], journal: .shared)
    }

    init(roots: [String], journal: Journal? = nil, home: String = PathExpander.home) {
        self.home = home
        self.roots = roots
        self.journal = journal
    }

    // 只接受应用目录的直接子项。重新读取 plist，避免 Bundle 缓存掩盖应用替换。
    private func inspect(_ url: URL, guardrail: SafetyGuard, measure: Bool) -> InstalledApp? {
        var st = stat()
        guard roots.contains(url.deletingLastPathComponent().path),
              url.pathExtension.lowercased() == "app",
              PathExpander.realPath(url.path) == url.path,
              lstat(url.path, &st) == 0, st.st_mode & S_IFMT == S_IFDIR,
              !FileInfo.isProtected(url), guardrail.checkProtection(url.path) == .allowed,
              let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["CFBundlePackageType"] as? String == "APPL",
              let id = plist["CFBundleIdentifier"] as? String, !id.isEmpty,
              !id.lowercased().hasPrefix("com.apple."), id.lowercased() != "com.cleaner.app",
              id != Bundle.main.bundleIdentifier else { return nil }
        let display = FileManager.default.displayName(atPath: url.path)
        return InstalledApp(url: url, name: display.hasSuffix(".app") ? String(display.dropLast(4)) : display,
                            bundleID: id, size: measure ? SizeCalculator.measure(url, tracker: SharingTracker()).allocated : 0,
                            device: st.st_dev, inode: st.st_ino)
    }

    public func scan(protectedPaths: [String]) async throws -> [InstalledApp] {
        let guardrail = SafetyGuard(protectedPaths: protectedPaths)
        var apps = [InstalledApp]()
        for root in roots {
            guard FileInfo.exists(root), PathExpander.realPath(root) == root else { continue }
            let urls = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: root),
                includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            for url in urls {
                try Task.checkCancellation()
                if let app = inspect(url, guardrail: guardrail, measure: true) { apps.append(app) }
            }
        }
        return apps
    }

    func dataItem(_ url: URL, guardrail: SafetyGuard, measure: Bool) -> AppDataItem? {
        var st = stat()
        let isPreference = url.deletingLastPathComponent().lastPathComponent == "Preferences"
        guard PathExpander.realPath(url.path) == url.path,
              lstat(url.path, &st) == 0, st.st_uid == getuid(),
              st.st_mode & S_IFMT == (isPreference ? S_IFREG : S_IFDIR),
              guardrail.check(url) == .allowed else { return nil }
        let size = measure ? SizeCalculator.measure(url, tracker: SharingTracker()).allocated : 0
        return AppDataItem(url: url, size: size, device: st.st_dev, inode: st.st_ino)
    }

    public func relatedData(for app: InstalledApp, protectedPaths: [String], deep: Bool = false) async -> [AppDataItem] {
        let guardrail = SafetyGuard(protectedPaths: protectedPaths, allowedRoots: [home], home: home)
        let owner = AppDataOwner(app)
        return owner.paths(home: home, deep: deep).compactMap {
            Task.isCancelled ? nil : dataItem($0, guardrail: guardrail, measure: true)
        }
    }

    @discardableResult
    public func uninstall(_ app: InstalledApp, protectedPaths: [String], data: [AppDataItem] = []) async throws -> CleanReport {
        let running = await RunningAppsSnapshot.current()
        return try uninstall(app, protectedPaths: protectedPaths, running: running, data: data) {
            try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
        }
    }

    struct Refusal: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    @discardableResult
    func uninstall(_ app: InstalledApp, protectedPaths: [String], running: RunningAppsSnapshot,
                   data: [AppDataItem] = [], trash: (URL) throws -> Void) throws -> CleanReport {
        let rule = Rule(id: "applications.uninstall", name: "卸载 " + app.name, category: .system,
                        risk: .manual, action: .trash, summary: "", paths: [app.url.path])
        var report = CleanReport()
        defer { journal?.recordSession(report) }

        func record(_ url: URL, size: Int64, error: Error? = nil) {
            if let error {
                report.failures.append(CleanFailure(path: url.path, reason: error.localizedDescription))
            } else {
                report.cleanedItems += 1
                report.trashedBytes += size
            }
            var entry = Journal.Entry(rule: rule, path: url.path, action: .trash,
                                      result: error == nil ? "ok" : "failed", message: error?.localizedDescription)
            if url == app.url { entry.bundleID = app.bundleID }
            journal?.append(entry)
        }

        let guardrail = SafetyGuard(protectedPaths: protectedPaths, allowedRoots: [home], home: home)
        do {
            guard let current = inspect(app.url, guardrail: guardrail, measure: false),
                  current.inode == app.inode, current.device == app.device, current.bundleID == app.bundleID else {
                throw Refusal(reason: "应用已变更、受保护或无法访问，请刷新列表后重试。")
            }
            guard !app.isRunning(in: running) else {
                throw Refusal(reason: "请先退出“\(app.name)”，再试一次。")
            }
            try trash(app.url)
            record(app.url, size: app.size)
        } catch {
            record(app.url, size: app.size, error: error)
            throw error
        }

        // 应用移动成功后，逐项复核用户确认过的文件，失败时仍报告已完成的部分。
        let owner = AppDataOwner(app)
        let allowed = Set((owner.paths(home: home, deep: true) + owner.paths(home: home, deep: false)).map(\.path))
        for item in data {
            do {
                guard !isPresent(owner, running: running, ignoring: app.url) else {
                    throw Refusal(reason: "检测到其他安装副本或运行中的应用，已保留相关数据")
                }
                guard allowed.contains(item.url.path),
                      let current = dataItem(item.url, guardrail: guardrail, measure: false),
                      current.device == item.device, current.inode == item.inode else {
                    throw Refusal(reason: "文件已变化、受保护或无法访问")
                }
                try trash(item.url)
                record(item.url, size: item.size)
            } catch {
                record(item.url, size: item.size, error: error)
            }
        }
        return report
    }
}
