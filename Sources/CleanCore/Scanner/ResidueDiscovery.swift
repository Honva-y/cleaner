import Foundation

extension AppUninstaller {
    // 只枚举固定目录的第一层。文件名推断不作为删除授权，也不猜测同名目录。
    func discoverResidues(excluding known: Set<String>, guardrail: SafetyGuard,
                          running: RunningAppsSnapshot) throws -> [AppResidue] {
        let library = home + "/Library/"
        let locations = [("Preferences", ".plist"), ("Saved Application State", ".savedState"),
                         ("Application Support", ""), ("Caches", ""), ("HTTPStorages", ""),
                         ("WebKit", ""), ("Logs", "")]
        var matches = [String: [URL]]()
        for (folder, suffix) in locations {
            try Task.checkCancellation()
            let root = library + folder
            guard PathExpander.realPath(root) == root,
                  !guardrail.protectedPaths.contains(where: { root == $0 || root.hasPrefix($0 + "/") }),
                  let names = try? FileManager.default.contentsOfDirectory(atPath: root) else { continue }
            for name in names where name.hasSuffix(suffix) {
                let id = String(name.dropLast(suffix.count))
                guard !known.contains(id.lowercased()), Self.isCandidate(id) else { continue }
                matches[id, default: []].append(URL(fileURLWithPath: root + "/" + name))
            }
        }

        var results = [AppResidue]()
        for (id, urls) in matches {
            try Task.checkCancellation()
            var paths = urls
            if let directory = Self.supportDirectories[id.lowercased()] {
                paths.append(URL(fileURLWithPath: library + "Application Support/" + directory))
            }
            let valid = paths.filter { dataItem($0, guardrail: guardrail, measure: false) != nil }
            let state = valid.contains { $0.pathExtension == "savedState" }
            guard state || valid.count >= 2 else { continue }
            let parts = id.split(separator: ".")
            let last = String(parts[parts.count - 1])
            let generic = ["desktop", "mac", "app", "ide", "client", "agent"]
            let name = Self.names[id.lowercased()] ?? (generic.contains(last.lowercased()) ? String(parts[parts.count - 2]) : last)
            let owner = AppDataOwner(id, name, support: Self.supportDirectories[id.lowercased()])
            guard !isPresent(owner, running: running) else { continue }
            guard !hasInstalledParent(id, running: running) else { continue }
            let items = valid.compactMap { dataItem($0, guardrail: guardrail, measure: true) }
            if !items.isEmpty {
                results.append(AppResidue(owner: owner, source: .inferred,
                                          items: items.sorted { $0.size > $1.size }))
            }
        }
        return results
    }

    // 嵌套组件也可能单独留下偏好和缓存，扫描和移除时均检查宿主。
    func hasInstalledParent(_ id: String, running: RunningAppsSnapshot) -> Bool {
        let parts = id.split(separator: ".")
        guard parts.count >= 3 else { return false }
        return (2..<parts.count).contains { length in
            let parent = parts.prefix(length).joined(separator: ".")
            return isPresent(AppDataOwner(parent, parent), running: running)
        }
    }

    private static func isCandidate(_ id: String) -> Bool {
        let key = id.lowercased()
        guard key.range(of: #"^[a-z][a-z0-9-]*(?:\.[a-z0-9-]+){2,}\z"#, options: .regularExpression) != nil,
              !key.hasPrefix("com.apple."), !key.hasPrefix("group."), !key.hasPrefix("com.cleaner."),
              !key.hasPrefix("com.google.chrome.app."), !key.hasPrefix("com.install4j."),
              !key.hasPrefix("com.jetbrains.jbr."), !key.hasPrefix("org.qt-project.") else { return false }
        return !key.split(separator: ".").contains { part in
            ["helper", "updater", "installer", "launcher", "service", "daemon", "server",
             "inputmethod", "plugin", "extension", "widget", "xpc"].contains { part.hasSuffix($0) }
        }
    }

    // 仅使用明确列出的产品目录，不根据显示名称拼接清理路径。
    private static let supportDirectories = [
        "app.clawx.desktop": "clawx", "com.aionui.app": "AionUi", "com.electron.dyad": "dyad",
        "com.quark.desktop": "Quark", "com.moonshot.kimichat": "kimi",
        "com.mockingbot.mockingbotmac": "mockingbot-studio", "com.mongodb.compass": "MongoDB Compass",
        "com.baidu.baidunetdisk-mac": "baidunetdisk", "com.antiless.cleanclip.mac": "CleanClip",
        "now.typeless.desktop": "Typeless", "com.aliyun.lingma.ide": "Lingma"
    ]

    private static let names = [
        "com.openai.atlas": "ChatGPT Atlas", "dev.warp.warp-stable": "Warp",
        "com.baidu.baidunetdisk-mac": "百度网盘", "com.antiless.cleanclip.mac": "CleanClip",
        "com.ccswitch.desktop": "CC Switch", "com.aliyun.lingma.ide": "通义灵码",
        "com.eltima.cmd1": "Commander One", "now.typeless.desktop": "Typeless",
        "app.clawx.desktop": "ClawX", "com.aionui.app": "AionUi", "com.electron.dyad": "Dyad",
        "com.minimax.agent": "MiniMax Agent", "com.minimax.agent.cn": "MiniMax Agent 国区",
        "com.quark.desktop": "夸克", "com.moonshot.kimichat": "Kimi", "com.tencent.imamac": "ima",
        "com.tencent.yuanbao": "腾讯元宝", "com.mongodb.compass": "MongoDB Compass",
        "com.mockingbot.mockingbotmac": "墨刀", "com.sublimetext.4": "Sublime Text",
        "io.github.clash-verge-rev.clash-verge-rev": "Clash Verge", "com.openai.chat": "ChatGPT"
    ]
}
