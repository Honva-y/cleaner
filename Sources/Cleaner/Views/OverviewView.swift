import CleanCore
import SwiftUI

extension CleanCategory {
    static let navigationOrder: [Self] = [.developer, .system, .chat, .browser, .ai, .anomaly]

    var accent: Color {
        switch self {
        case .developer: .purple
        case .system: .blue
        case .chat: .green
        case .browser: .teal
        case .ai: .pink
        case .anomaly: .orange
        }
    }

    var shortSummary: String {
        switch self {
        case .developer: "构建产物、依赖缓存"
        case .system: "应用缓存、系统日志"
        case .chat: "聊天附件、视频文件"
        case .browser: "网页缓存、离线数据"
        case .ai: "模型文件、工具缓存"
        case .anomaly: "旧版扩展、签名副本"
        }
    }
}

struct OverviewView: View {
    @Environment(AppModel.self) private var model
    @Binding var destination: Destination?
    @State private var confirming = false
    @State private var hovered: CleanCategory?

    private static let artwork = Bundle.main.url(forResource: "Storage", withExtension: "svg")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                hero
                if let disk = model.disk {
                    VStack(spacing: 10) {
                        HStack {
                            Label(FileManager.default.displayName(atPath: "/"), systemImage: "internaldrive")
                                .font(.headline)
                            Button("空间分析", systemImage: "chart.pie") { destination = .analysis }
                                .buttonStyle(.link)
                            Spacer()
                            Text("可用 \(disk.available.bytes) / \(disk.total.bytes)")
                                .foregroundStyle(.secondary).monospacedDigit()
                        }
                        DiskUsageBar(disk: disk, selected: model.selectedSize())
                            .help("已用 \(disk.used.bytes)，绿色部分为已选项目")
                    }
                }
                if !model.hasFullDiskAccess { FullDiskAccessBanner() }
                Divider()
                categories
                ForEach(model.ruleLoadErrors, id: \.self) { error in
                    StatusNote("自定义规则加载失败：\(error)", systemImage: "exclamationmark.triangle.fill", tint: .orange)
                }
            }
            .padding(26)
            .frame(maxWidth: 960)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .navigationTitle("空间概览")
        .navigationSubtitle(model.lastScanDate.map { "上次扫描 " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
        .sheet(isPresented: $confirming) { CleanConfirmView() }
        .onReceive(NotificationCenter.default.publisher(for: .debugShowConfirm)) { _ in confirming = true }
    }

    private var hero: some View {
        let scanning = model.phase == .scanning
        let initial = model.phase == .idle
        let lime = StorageStyle.lime
        return VStack(alignment: .leading, spacing: 9) {
            if scanning {
                Text("正在扫描 · \(model.scanProgress.completed) / \(model.scanProgress.total)").font(.headline)
                ProgressView(value: model.scanProgress.fraction).tint(lime)
                Text(model.scanProgress.phase).lineLimit(1).truncationMode(.middle)
            } else if initial {
                Text("找出占用空间的内容").font(.title.weight(.semibold))
                Text("扫描只读，清理前可逐项确认。").foregroundStyle(.white.opacity(0.8))
            } else {
                Text("已选项目预计可释放").foregroundStyle(.white.opacity(0.85))
                Text(model.selectedSize().bytes)
                    .font(.system(size: 40, weight: .semibold)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
            }
            Button {
                if scanning { model.cancelScan() }
                else if initial { model.startScan() }
                else { confirming = true }
            } label: {
                HStack {
                    Text(scanning ? "停止扫描" : initial ? "开始扫描" : "查看清理清单")
                    Image(systemName: scanning ? "stop.fill" : "arrow.right")
                }
                .font(.headline).foregroundStyle(Color.black.opacity(0.85))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(lime, in: RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .disabled(!initial && !scanning && model.selectedCount == 0)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .leading)
        .padding(.trailing, 235).padding(24)
        .background(alignment: .trailing) {
            if let art = Self.artwork {
                Image(nsImage: art).resizable().scaledToFit().frame(maxWidth: 282).accessibilityHidden(true)
            }
        }
        .storageBanner()
    }

    private var categories: some View {
        let sizes = CleanCategory.navigationOrder.map { ($0, model.totalSize(in: $0)) }
        return VStack(spacing: 4) {
            HStack {
                Text("分类清理").font(.title3.weight(.semibold))
                Spacer()
                if model.lastScanDate != nil {
                    Text("共发现 \(model.totalSize().bytes)").foregroundStyle(.secondary)
                }
            }.padding(.bottom, 6)
            ForEach(sizes.sorted { $0.1 > $1.1 }, id: \.0) { category, size in
                Button {
                    destination = .category(category)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: category.symbol).font(.system(size: 16))
                            .foregroundStyle(category.accent).frame(width: 34, height: 34)
                            .background(category.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                        Text(category.title).font(.headline).frame(width: 60, alignment: .leading)
                        Text(category.shortSummary).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        if model.lastScanDate != nil {
                            Text(size.bytes).font(.headline.monospacedDigit())
                        }
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(8).contentShape(Rectangle())
                    .background(.primary.opacity(hovered == category ? 0.055 : 0), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? category : nil }
            }
        }
    }
}
