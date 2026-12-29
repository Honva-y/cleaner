import CleanCore
import SwiftUI

enum Destination: Hashable {
    case overview
    case category(CleanCategory)
    case analysis
    case residues
    case applications
    case device
    case history
}

struct ContentView: View {
    @Environment(AppModel.self) private var model
    private static let windowControlsWidth: CGFloat = 98
    @Environment(\.openSettings) private var openSettings
    @State private var destination: Destination? = .overview
    @State private var collapsed = false

    var body: some View {
        HStack(spacing: 0) {
            CleanerSidebar(destination: $destination, collapsed: $collapsed)
            Group {
                switch destination ?? .overview {
                case .overview:
                    OverviewView(destination: $destination)
                case .category(let category):
                    CategoryView(category: category)
                case .analysis:
                    DiskAnalysisView(destination: $destination)
                case .residues:
                    AppResidueView()
                case .applications:
                    ApplicationsView { destination = .residues }
                case .device:
                    DeviceStatusView()
                case .history:
                    HistoryView()
                }
            }
            .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
        }
        .tint(.blue)
        .toolbar {
            // 仅补齐展开侧栏超出窗口控制键的宽度。
            if #available(macOS 26, *), !collapsed {
                ToolbarItem(placement: .navigation) {
                    Color.clear
                        .frame(width: CleanerSidebar.expandedWidth - Self.windowControlsWidth + 10, height: 1)
                        .accessibilityHidden(true)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            ToolbarItem(placement: .primaryAction) {
                if destination == .analysis || destination == .residues {
                    EmptyView()
                } else if model.phase == .scanning {
                    Button("停止扫描", systemImage: "stop.circle") { model.cancelScan() }
                        .keyboardShortcut(".")
                        .help("停止扫描（⌘.）")
                } else if destination != .applications && destination != .history && destination != .device {
                    Button(model.lastScanDate == nil ? "扫描" : "重新扫描", systemImage: "arrow.clockwise") {
                        model.startScan()
                    }
                    .disabled(model.phase == .cleaning)
                    .help(model.lastScanDate == nil ? "扫描可清理的内容（⌘R）" : "重新扫描（⌘R）")
                }
            }
        }
        // 清理进行中和清理结果用同一个 sheet，避免两个 sheet 交替时丢失弹窗
        .sheet(isPresented: Binding(
            get: { model.phase == .cleaning || model.lastReport != nil },
            set: { if !$0 { model.lastReport = nil } }
        )) {
            if let report = model.lastReport {
                CleanResultView(report: report.value)
            } else {
                CleaningProgressView()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPermissions()
            model.refreshDisk()
        }
        .onReceive(NotificationCenter.default.publisher(for: .debugNavigate)) { note in
            if let target = note.object as? Destination { destination = target }
        }
        .onReceive(NotificationCenter.default.publisher(for: .debugOpenSettings)) { _ in openSettings() }
        .task { await DebugSnapshot.run(model: model) }
    }
}
