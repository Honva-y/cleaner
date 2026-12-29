import AppKit
#if USE_SPARKLE
import Sparkle
#endif

/// 只在打包的应用中启动，命令行工具和 SwiftPM 测试不需要更新服务。
@MainActor
final class AppUpdates: NSObject {
    static let shared = AppUpdates()
    #if USE_SPARKLE
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil
    )
    #endif

    func start() {
        #if USE_SPARKLE
        _ = controller
        #endif
    }

    @objc func check() {
        #if USE_SPARKLE
        controller.checkForUpdates(nil)
        #endif
    }

    var automatic: Bool {
        get {
            #if USE_SPARKLE
            return controller.updater.automaticallyChecksForUpdates
            #else
            return false
            #endif
        }
        set {
            #if USE_SPARKLE
            controller.updater.automaticallyChecksForUpdates = newValue
            #endif
        }
    }

    @objc private func toggle() { automatic.toggle() }

    func addItems(to menu: NSMenu) {
        #if USE_SPARKLE
        let checkItem = menu.addItem(withTitle: "检查更新…", action: #selector(check), keyEquivalent: "")
        checkItem.target = self
        let auto = menu.addItem(withTitle: "自动检查更新", action: #selector(toggle), keyEquivalent: "")
        auto.target = self
        auto.state = automatic ? .on : .off
        #endif
    }
}
