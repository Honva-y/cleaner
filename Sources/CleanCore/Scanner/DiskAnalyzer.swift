import Darwin
import Foundation

public struct DiskEntry: Identifiable, Sendable {
    public var id: String { path }
    public let path: String
    public let bytes: Int64
    public let directory: Bool
    public let protected: Bool
    public var name: String { (path as NSString).lastPathComponent }
    public var url: URL { URL(fileURLWithPath: path, isDirectory: directory) }

    public var displayPath: String {
        let prefix = DiskAnalyzer.dataRoot
        guard path.hasPrefix(prefix + "/") else { return path }
        let short = String(path.dropFirst(prefix.count))
        // 只转换已知的 firmlink，避免把数据卷的 System 目录当成只读系统卷。
        return ["/Users", "/Applications", "/Library", "/private", "/opt", "/usr/local"].contains {
            short == $0 || short.hasPrefix($0 + "/")
        } ? short : path
    }
}

public struct DiskAppUsage: Identifiable, Sendable {
    public var id: String { bundle.path }
    public let bundle: DiskEntry
    public let components: [DiskEntry]
    public var bytes: Int64 { bundle.bytes + components.reduce(0) { $0 + $1.bytes } }
}

public struct DiskAnalysis: Sendable {
    public let root: String
    public let measured: Int64
    public let unreadable: Int
    public let folders: [String: [DiskEntry]]
    public let largeFiles: [DiskEntry]
    public let applications: [DiskAppUsage]
    public let disk: DiskSpace?
    public let volumes: [String: Int64]
    public let date = Date()
}

public enum DiskAnalyzer {
    public static let dataRoot = "/System/Volumes/Data"
    public static let minimum: Int64 = 1_000_000
    public static let largeMinimum: Int64 = 100_000_000

    public static func scan(onVolumes: @escaping @Sendable ([String: Int64]) -> Void = { _ in },
                            progress: @escaping @Sendable (Int, String) -> Void) async throws -> DiskAnalysis {
        let volumes = volumeSizes()
        onVolumes(volumes)
        return try walk(root: dataRoot, home: dataRoot + PathExpander.home, volumes: volumes, progress: progress)
    }

    // 后序累加目录大小。只索引大于阈值的条目和应用归属所需的路径，小文件仍计入父目录。
    static func walk(root: String, home: String, volumes: [String: Int64] = [:], progress: (Int, String) -> Void = { _, _ in }) throws -> DiskAnalysis {
        guard let path = strdup(root) else { throw CocoaError(.fileReadUnknown) }
        defer { free(path) }
        var paths: [UnsafeMutablePointer<CChar>?] = [path, nil]
        guard let stream = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else {
            throw CocoaError(.fileReadNoPermission)
        }
        defer { fts_close(stream) }
        let links = SharingTracker()
        var entries = [String: DiskEntry]()
        var children = [String: [DiskEntry]]()
        var large = [DiskEntry]()
        var count = 0, errors = 0
        var total: Int64 = 0
        var device: dev_t?
        var nextUpdate = Date.distantPast
        let library = home + "/Library/"
        let appRoots = [root + "/Applications", home + "/Applications"]
        let detailRoots = Set(appRoots + ["Preferences", "Application Support", "Containers", "Caches"].map { library + $0 })
        let nestedSupport = Set(["Google/Chrome", "Citro Labs/ego lite"].map { library + "Application Support/" + $0 })
        let detailLevels = Set(detailRoots.map { $0.split(separator: "/").count - root.split(separator: "/").count + 1 })
        while true {
            errno = 0
            guard let pointer = fts_read(stream) else {
                if errno != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                break
            }
            let e = pointer.pointee
            let level = Int(e.fts_level)
            let kind = Int32(e.fts_info)
            if count % 4096 == 0 {
                try Task.checkCancellation()
                if Date() >= nextUpdate {
                    progress(count, String(cString: e.fts_path))
                    nextUpdate = Date().addingTimeInterval(0.3)
                }
            }
            count += 1
            if [FTS_DNR, FTS_ERR, FTS_NS, FTS_DC].contains(kind) {
                if level == 0 { throw CocoaError(.fileReadNoPermission) }
                errors += 1
                continue
            }
            guard let st = e.fts_statp?.pointee else { continue }
            if level == 0 { device = st.st_dev }
            guard st.st_dev == device else { continue }
            if kind == FTS_D {
                pointer.pointee.fts_number = 0
                continue
            }
            let directory = kind == FTS_DP
            guard directory || kind == FTS_F else { continue }
            if !directory && st.st_nlink > 1 && !links.firstHardLink(dev: st.st_dev, ino: st.st_ino) { continue }
            let bytes = Int64(st.st_blocks) * 512 + (directory ? Int64(e.fts_number) : 0)
            if level == 0 { total = bytes; continue }
            e.fts_parent.pointee.fts_number += Int(bytes)
            guard bytes >= minimum || level == 1 || detailLevels.contains(level) else { continue }
            let full = String(cString: e.fts_path)
            let parent = (full as NSString).deletingLastPathComponent
            let detail = detailRoots.contains(parent) || nestedSupport.contains(full)
            guard bytes >= minimum || level == 1 || detail else { continue }
            let entry = DiskEntry(path: full, bytes: bytes, directory: directory,
                                  protected: st.st_flags & FileInfo.protectiveFlags != 0)
            if detail { entries[full] = entry }
            if bytes >= minimum || level == 1 {
                children[parent, default: []].append(entry)
            }
            if !directory && bytes >= largeMinimum { large.append(entry) }
        }
        try Task.checkCancellation()
        let apps = appUsage(entries: entries, appRoots: appRoots, library: library)
        return DiskAnalysis(root: root, measured: total, unreadable: errors,
                            folders: children.mapValues { $0.sorted { $0.bytes > $1.bytes } },
                            largeFiles: large.sorted { $0.bytes > $1.bytes }, applications: apps,
                            disk: DiskSpace.current(for: root), volumes: volumes)
    }

    private static func appUsage(entries: [String: DiskEntry], appRoots: [String], library: String) -> [DiskAppUsage] {
        var claimed = Set<String>()
        var result = [DiskAppUsage]()
        let aliases = ["com.microsoft.VSCode": "Code", "com.google.Chrome": "Google/Chrome",
                       "com.electron.lark": "LarkShell", "com.citrolabs.ego.lite": "Citro Labs/ego lite"]
        for bundle in entries.values.sorted(by: { $0.path < $1.path })
            where bundle.directory && bundle.name.lowercased().hasSuffix(".app")
                && appRoots.contains((bundle.path as NSString).deletingLastPathComponent) {
            var parts = [DiskEntry]()
            if let info = NSDictionary(contentsOf: bundle.url.appendingPathComponent("Contents/Info.plist")),
               let id = info["CFBundleIdentifier"] as? String, !id.isEmpty, !id.contains("/") {
                let name = String(bundle.name.dropLast(4))
                var paths = ["Containers/" + id, "Preferences/" + id + ".plist", "Caches/" + id,
                             "Application Support/" + id, "Application Support/" + name]
                if let alias = aliases[id] { paths.append("Application Support/" + alias) }
                for key in paths {
                    if let item = entries[library + key], claimed.insert(item.path).inserted { parts.append(item) }
                }
            }
            result.append(DiskAppUsage(bundle: bundle, components: parts))
        }
        return result.sorted { $0.bytes > $1.bytes }
    }

    // 读取启动容器的卷用量，不把 Preboot、恢复卷、交换文件等算进用户目录。
    private static func volumeSizes() -> [String: Int64] {
        func plist(_ args: [String]) -> [String: Any]? {
            let task = Process(), output = Pipe()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
            task.arguments = args
            task.standardOutput = output
            task.standardError = FileHandle.nullDevice
            do { try task.run() } catch { return nil }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { return nil }
            return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        }
        guard let device = plist(["info", "-plist", dataRoot])?["DeviceIdentifier"] as? String,
              let containers = plist(["apfs", "list", "-plist"])?["Containers"] as? [[String: Any]] else { return [:] }
        for container in containers {
            guard let volumes = container["Volumes"] as? [[String: Any]],
                  volumes.contains(where: { $0["DeviceIdentifier"] as? String == device }) else { continue }
            var sizes = [String: Int64]()
            for volume in volumes {
                let role = (volume["Roles"] as? [String])?.first ?? "Other"
                let key = volume["DeviceIdentifier"] as? String == device ? "Data" : (role == "Data" ? "Other" : role)
                sizes[key, default: 0] += volume["CapacityInUse"] as? Int64 ?? 0
            }
            return sizes
        }
        return [:]
    }
}
