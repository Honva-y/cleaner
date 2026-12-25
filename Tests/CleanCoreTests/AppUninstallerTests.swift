import Foundation
import Testing
@testable import CleanCore

@Suite struct AppUninstallerTests {
    private func makeApp(_ box: Sandbox, _ name: String, id: String = "test.example.app") throws -> URL {
        let contents = try box.dir(name + ".app/Contents")
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": id, "CFBundlePackageType": "APPL"
        ], format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return contents.deletingLastPathComponent()
    }

    @Test func filtersUnsafeEntries() async throws {
        let box = try Sandbox()
        let good = try makeApp(box, "Example")
        _ = try makeApp(box, "Apple", id: "com.apple.test")
        _ = try makeApp(box, "Self", id: "com.cleaner.app")
        _ = try makeApp(box, "Example.app/Contents/Helper")
        _ = try box.dir("Empty.app")
        try FileManager.default.createSymbolicLink(at: box.root.appendingPathComponent("Alias.app"), withDestinationURL: good)
        let service = AppUninstaller(roots: [box.root.path])
        let apps = try await service.scan(protectedPaths: [])
        #expect(apps.map(\.url.path) == [good.path])
        let hidden = try await service.scan(protectedPaths: [good.path + "/Contents"])
        #expect(hidden.isEmpty)
    }

    @Test func rechecksBeforeTrash() async throws {
        let box = try Sandbox()
        let url = try makeApp(box, "Example")
        let service = AppUninstaller(roots: [box.root.path])
        let apps = try await service.scan(protectedPaths: [])
        let app = try #require(apps.first)
        var moved = [URL]()
        func attempt(_ protected: [String] = [], running: RunningAppsSnapshot = .init()) throws {
            try service.uninstall(app, protectedPaths: protected, running: running) { moved.append($0) }
        }
        #expect(throws: AppUninstaller.Refusal.self) { try attempt([url.path]) }
        #expect(throws: AppUninstaller.Refusal.self) { try attempt(running: .init(bundleIDs: [app.bundleID])) }
        try FileManager.default.moveItem(at: url, to: box.root.appendingPathComponent("Old.app"))
        _ = try makeApp(box, "Example")
        #expect(throws: AppUninstaller.Refusal.self) { try attempt() }
        #expect(moved.isEmpty)
    }

    @Test func movesOnlyAppAndRecordsHistory() async throws {
        let box = try Sandbox()
        let url = try makeApp(box, "Example")
        let doc = try box.file("document")
        let journal = Journal(logURL: box.root.appendingPathComponent("log"), historyURL: box.root.appendingPathComponent("history"))
        let service = AppUninstaller(roots: [box.root.path], journal: journal)
        let apps = try await service.scan(protectedPaths: [])
        let app = try #require(apps.first)
        let trash = box.root.appendingPathComponent("Trash")
        try service.uninstall(app, protectedPaths: [], running: .init()) { target in
            #expect(target.path == url.path)
            try FileManager.default.moveItem(at: target, to: trash)
        }
        #expect(FileManager.default.fileExists(atPath: doc.path))
        #expect(FileManager.default.fileExists(atPath: trash.path))
        #expect(journal.history().first?.trashedBytes == app.size)
        #expect(journal.history().first?.cleanedItems == 1)
    }

    @Test func optionalDataUsesOnlyExactPaths() async throws {
        let box = try Sandbox()
        let url = try makeApp(box, "Example")
        let service = AppUninstaller(roots: [box.root.path], home: box.root.path)
        let prefs = try box.file("Library/Preferences/test.example.app.plist")
        let cache = try box.dir("Library/Caches/test.example.app")
        let container = "Library/Containers/test.example.app/Data/Library/"
        let sandboxPrefs = try box.file(container + "Preferences/test.example.app.plist")
        let sandboxCache = try box.dir(container + "Caches/test.example.app")
        _ = try box.file("Library/Preferences/test.example.app.helper.plist")
        _ = try box.file(container + "Application Support/Documents/file")
        _ = try box.dir("Library/Caches/test.example.app.beta")
        let apps = try await service.scan(protectedPaths: [])
        let app = try #require(apps.first)
        let data = await service.relatedData(for: app, protectedPaths: [])
        #expect(Set(data.map(\.url.path)) == Set([prefs, cache, sandboxPrefs, sandboxCache].map(\.path)))
        var moved: [String] = []
        try service.uninstall(app, protectedPaths: [], running: .init()) { moved.append($0.path) }
        #expect(moved == [url.path])
        moved.removeAll()
        let report = try service.uninstall(app, protectedPaths: [], running: .init(), data: data) { moved.append($0.path) }
        #expect(moved == [url.path] + data.map(\.url.path))
        #expect(report.trashedBytes == app.size + data.reduce(0) { $0 + $1.size })
        #expect(report.failures.isEmpty)
    }

    @Test func changedOrProtectedDataIsNotMoved() async throws {
        let box = try Sandbox()
        _ = try makeApp(box, "Example")
        let service = AppUninstaller(roots: [box.root.path], home: box.root.path)
        let prefs = try box.file("Library/Preferences/test.example.app.plist")
        let cache = try box.dir("Library/Caches/test.example.app")
        let apps = try await service.scan(protectedPaths: [])
        let app = try #require(apps.first)
        let data = await service.relatedData(for: app, protectedPaths: [])
        #expect(data.count == 2)
        let old = box.root.appendingPathComponent("Old")
        try FileManager.default.moveItem(at: cache, to: old)
        try FileManager.default.createSymbolicLink(at: cache, withDestinationURL: old)
        let protected = [prefs.path]
        let filtered = await service.relatedData(for: app, protectedPaths: protected)
        #expect(filtered.isEmpty)
        var moved = [URL]()
        let report = try service.uninstall(app, protectedPaths: protected, running: .init(), data: data) { moved.append($0) }
        #expect(moved == [app.url])
        #expect(report.failures.count == 2)
        #expect(report.cleanedItems == 1)
    }

    @Test func failedUninstallLeavesDataIntact() async throws {
        let box = try Sandbox()
        _ = try makeApp(box, "Example")
        let service = AppUninstaller(roots: [box.root.path], home: box.root.path)
        _ = try box.file("Library/Preferences/test.example.app.plist")
        let apps = try await service.scan(protectedPaths: [])
        let app = try #require(apps.first)
        let data = await service.relatedData(for: app, protectedPaths: [])
        #expect(data.count == 1)
        var attempts = [URL]()
        #expect(throws: CocoaError.self) {
            try service.uninstall(app, protectedPaths: [], running: .init(), data: data) {
                attempts.append($0)
                throw CocoaError(.fileWriteNoPermission)
            }
        }
        #expect(attempts == [app.url])
    }

    @Test @MainActor func batchSkipsDuplicatesAndContinuesAfterFailure() async throws {
        let box = try Sandbox()
        _ = try makeApp(box, "A", id: "test.batch.a")
        _ = try makeApp(box, "B", id: "test.batch.b")
        _ = try makeApp(box, "C", id: "test.batch.c")
        let service = AppUninstaller(roots: [box.root.path], home: box.root.path)
        let apps = try await service.scan(protectedPaths: []).sorted { $0.name < $1.name }
        try #require(apps.count == 3)
        let batch = UninstallBatch([apps[0], apps[1], apps[0], apps[2]])
        var moved = [URL]()
        let result = await batch.run { app in
            try service.uninstall(app, protectedPaths: [], running: .init(bundleIDs: [apps[1].bundleID])) {
                moved.append($0)
            }
        }
        #expect(moved == [apps[0].url, apps[2].url])
        #expect(result.removed == Set(moved))
        #expect(result.failures.map(\.path) == [apps[1].url.path])
    }

    @Test @MainActor func batchReportsDataFailureSeparately() async throws {
        let box = try Sandbox()
        _ = try makeApp(box, "A", id: "test.batch.a")
        _ = try makeApp(box, "B", id: "test.batch.b")
        let preference = try box.file("Library/Preferences/test.batch.a.plist")
        let service = AppUninstaller(roots: [box.root.path], home: box.root.path)
        let apps = try await service.scan(protectedPaths: [])
        let result = await UninstallBatch(apps).run { app in
            let data = await service.relatedData(for: app, protectedPaths: [])
            return try service.uninstall(app, protectedPaths: [], running: .init(), data: data) { url in
                if url.path == preference.path { throw CocoaError(.fileWriteNoPermission) }
            }
        }
        #expect(result.removed == Set(apps.map(\.id)))
        #expect(result.failures.map(\.path) == [preference.path])
    }

    @Test func residueSeparatesProductsAndChecksReinstall() throws {
        let box = try Sandbox()
        let service = AppUninstaller(roots: [box.root.path], home: box.root.path)
        _ = try makeApp(box, "DataGrip", id: "com.jetbrains.datagrip")
        let base = "Library/Application Support/JetBrains/"
        let idea = try box.dir(base + "IntelliJIdea2025.3")
        _ = try box.dir(base + "IntelliJIdea2025.3-backup")
        _ = try box.dir(base + "DataGrip2024.2")
        _ = try box.dir(base + "PrivacyPolicy")
        let cache = try box.dir("Library/Caches/JetBrains/IntelliJIdea2025.3")
        let groups = try service.findResidues(protectedPaths: [], running: .init())
        #expect(groups.map(\.name) == ["IntelliJ IDEA"])
        let group = try #require(groups.first)
        #expect(Set(group.items.map(\.url.path)) == Set([idea.path, cache.path]))
        var moved = [URL]()
        var report = CleanReport()
        service.remove(group, selected: [cache.path], protectedPaths: [], running: .init(), report: &report) { moved.append($0) }
        #expect(moved.map(\.path) == [cache.path])
        _ = try makeApp(box, "Renamed", id: "com.jetbrains.intellij")
        service.remove(group, selected: [idea.path], protectedPaths: [], running: .init(), report: &report) { moved.append($0) }
        #expect(report.failures.count == 1)
        #expect(moved.count == 1)
    }

    @Test func residueHonorsRunningProtectionAndReplacement() throws {
        let box = try Sandbox()
        let service = AppUninstaller(roots: [box.root.path], home: box.root.path)
        let data = try box.dir("Library/Application Support/Cursor")
        let plugins = try box.dir(".cursor/extensions")
        let running = RunningAppsSnapshot(bundleIDs: ["com.todesktop.230313mzl4w4u92"])
        #expect(try service.findResidues(protectedPaths: [], running: running).isEmpty)
        let groups = try service.findResidues(protectedPaths: [], running: .init())
        let group = try #require(groups.first)
        try FileManager.default.moveItem(at: plugins, to: box.root.appendingPathComponent("Old"))
        try FileManager.default.createSymbolicLink(at: plugins, withDestinationURL: data)
        var report = CleanReport()
        service.remove(group, selected: Set(group.items.map(\.url.path)), protectedPaths: [data.path + "/User"],
                       running: .init(), report: &report) { _ in Issue.record("不应移动受保护的项目或符号链接") }
        #expect(report.failures.count == 2)
        #expect(try service.findResidues(protectedPaths: [data.path], running: .init()).isEmpty)
    }

    @Test func deepUninstallMovesOnlyConfirmedData() async throws {
        let box = try Sandbox()
        let service = AppUninstaller(roots: [box.root.path], home: box.root.path)
        let appURL = try makeApp(box, "Trae", id: "com.trae.app")
        let support = try box.dir("Library/Application Support/Trae")
        let log = try box.dir("Library/Logs/Trae")
        let plugin = try box.dir(".trae/extensions")
        _ = try box.dir("Library/Application Support/Trae CN")
        _ = try box.dir("Library/Containers/com.trae.app/Data/Documents")
        _ = try box.dir("Library/Group Containers/com.trae.app")
        let apps = try await service.scan(protectedPaths: [])
        let app = try #require(apps.first)
        let basic = await service.relatedData(for: app, protectedPaths: [])
        #expect(basic.isEmpty)
        let deep = await service.relatedData(for: app, protectedPaths: [], deep: true)
        #expect(Set(deep.map(\.url.path)) == Set([support.path, log.path, plugin.path]))
        var moved = [String]()
        try service.uninstall(app, protectedPaths: [], running: .init(), data: deep.filter { $0.url.path != support.path }) {
            moved.append($0.path)
        }
        #expect(Set(moved) == Set([appURL.path, log.path, plugin.path]))
    }

    @Test func residueIncludesKnownUninstallHistory() async throws {
        let box = try Sandbox()
        let journal = Journal(logURL: box.root.appendingPathComponent("log"), historyURL: box.root.appendingPathComponent("history"))
        let service = AppUninstaller(roots: [box.root.path], journal: journal, home: box.root.path)
        _ = try makeApp(box, "Example")
        _ = try box.dir("Library/Application Support/test.example.app")
        let apps = try await service.scan(protectedPaths: [])
        let app = try #require(apps.first)
        try service.uninstall(app, protectedPaths: [], running: .init()) {
            try FileManager.default.moveItem(at: $0, to: box.root.appendingPathComponent("Trash"))
        }
        let groups = try service.findResidues(protectedPaths: [], running: .init())
        #expect(groups.map(\.id) == [app.bundleID])
    }
}

extension AppUninstallerTests {
    @Test func inferredResiduesRequireEvidenceAndExplicitSelection() throws {
        let box = try Sandbox()
        let service = AppUninstaller(roots: [box.root.path], home: box.root.path)
        let pref = try box.file("Library/Preferences/org.example.fox.plist")
        _ = try box.file("Library/Preferences/org.example.alone.plist")
        let cache = try box.dir("Library/Caches/org.example.fox")
        let hidden = try box.dir("Library/Caches/org.example.hidden")
        _ = try box.file("Library/Preferences/org.example.hidden.plist")
        let groups = try service.findResidues(protectedPaths: [hidden.path], running: .init())
        #expect(groups.count == 1)
        let group = try #require(groups.first)
        #expect(group.source == .inferred)
        #expect(Set(group.items.map(\.url.path)) == [pref.path, cache.path])
        var report = CleanReport()
        var moved = [String]()
        service.remove(group, selected: [pref.path], protectedPaths: [], running: .init(), report: &report) {
            moved.append($0.path)
        }
        #expect(moved == [pref.path])
        #expect(report.cleanedItems == 1)
        _ = try makeApp(box, "Reinstalled", id: "org.example.fox")
        service.remove(group, selected: [cache.path], protectedPaths: [], running: .init(), report: &report) { _ in
            Issue.record("应保留重新安装的应用数据")
        }
        #expect(report.failures.count == 1)
    }

    @Test func discoveryExcludesActiveAndSystemComponents() throws {
        let box = try Sandbox()
        let service = AppUninstaller(roots: [box.root.path], home: box.root.path)
        _ = try makeApp(box, "Renamed", id: "org.example.alive")
        for id in ["org.example.alive", "org.example.alive.extra", "org.example.running",
                   "com.apple.finder", "org.example.helper", "com.bytedance.inputmethod.doubaoime",
                   "org.example.old"] {
            _ = try box.dir("Library/Saved Application State/" + id + ".savedState")
        }
        let running = RunningAppsSnapshot(bundleIDs: ["org.example.running"])
        let groups = try service.findResidues(protectedPaths: [], running: running)
        #expect(groups.map(\.id) == ["org.example.old"])
    }

    @Test func discoveryMatchesProductDirectoriesWithoutFollowingLinks() throws {
        let box = try Sandbox()
        let service = AppUninstaller(roots: [box.root.path], home: box.root.path)
        _ = try box.file("Library/Preferences/com.quark.desktop.plist")
        let quark = try box.dir("Library/Application Support/Quark")
        _ = try box.dir("Library/Application Support/QuarkBackup")
        let groups = try service.findResidues(protectedPaths: [], running: .init())
        #expect(groups.first?.name == "夸克")
        #expect(groups.first?.items.count == 2)
        let group = try #require(groups.first)
        let paths = Set(group.items.map(\.url.path))
        var report = CleanReport()
        var moved = Set<String>()
        service.remove(group, selected: paths, protectedPaths: [], running: .init(), report: &report) {
            moved.insert($0.path)
        }
        #expect(moved == paths)
        let backup = quark.appendingPathExtension("old")
        try FileManager.default.moveItem(at: quark, to: backup)
        try FileManager.default.createSymbolicLink(at: quark, withDestinationURL: backup)
        service.remove(group, selected: [quark.path], protectedPaths: [], running: .init(), report: &report) { _ in
            Issue.record("应拒绝被替换的产品目录")
        }
        #expect(report.failures.count == 1)
        #expect(try service.findResidues(protectedPaths: [], running: .init()).isEmpty)
    }
}

extension AppUninstallerTests {
    @Test func residueSelectAllPreservesHiddenSelections() {
        var selection: Set<String> = ["a", "hidden"]
        let visible = ResidueSelectionScope(["a", "b", "b"])
        #expect(!visible.isAllSelected(in: selection))
        visible.toggle(&selection)
        #expect(selection == ["a", "b", "hidden"])
        #expect(visible.isAllSelected(in: selection))
        visible.toggle(&selection)
        #expect(selection == ["hidden"])
        let empty = ResidueSelectionScope([])
        empty.toggle(&selection)
        #expect(!empty.isAllSelected(in: selection))
        #expect(selection == ["hidden"])
        let all = ResidueSelectionScope(["a", "b", "hidden"])
        all.toggle(&selection)
        #expect(all.isAllSelected(in: selection))
        all.toggle(&selection)
        #expect(selection.isEmpty)
    }
}
