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
    @Environment(\.openSettings) private var openSettings
    @State private var destination: Destination? = .overview

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $destination) {
                Label("空间概览", systemImage: "rectangle.3.group")
                    .tag(Destination.overview)
                Label("磁盘空间分析", systemImage: "chart.pie")
                    .tag(Destination.analysis)
                Label("应用卸载", systemImage: "square.grid.2x2")
                    .tag(Destination.applications)
                Label("卸载残留", systemImage: "archivebox")
                    .tag(Destination.residues)

                Section("分类清理") {
                    ForEach(CleanCategory.navigationOrder) { category in
                        Label(category.title, systemImage: category.symbol)
                            .tag(Destination.category(category))
                    }
                }

                Section("管理") {
                    Label("清理记录", systemImage: "clock.arrow.circlepath")
                        .tag(Destination.history)
                    Label("设备状态", systemImage: "waveform.path.ecg")
                        .tag(Destination.device)
                }
            }
            .environment(\.defaultMinListRowHeight, 34)
            .safeAreaInset(edge: .top) {
                HStack(spacing: 8) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 38, height: 38)
                    Text("余格").font(.title2.bold())
                    Spacer()
                }.padding(.horizontal, 16).padding(.vertical, 10)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading) {
                    Divider()
                    SettingsLink { Label("设置", systemImage: "gearshape") }
                        .buttonStyle(.plain).padding(14)
                }.padding(.horizontal, 10)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 260)
        } detail: {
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
            .frame(minWidth: 560)
        }
        .tint(Color(red: 0.30, green: 0.52, blue: 0.24))
        .toolbar {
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
