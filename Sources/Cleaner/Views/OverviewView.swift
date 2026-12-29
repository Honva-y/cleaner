import CleanCore
import SwiftUI

extension CleanCategory {
    static let navigationOrder: [Self] = [.developer, .system, .chat, .browser, .ai, .anomaly]

    var accent: Color {
        switch self {
        case .developer: .blue
        case .system: .gray
        case .chat: .green
        case .browser: .cyan
        case .ai: .purple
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

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 19) {
                    storage
                    if !model.hasFullDiskAccess { FullDiskAccessBanner() }
                    categories(height: geometry.size.height)
                    ForEach(model.ruleLoadErrors, id: \.self) { error in
                        StatusNote("自定义规则加载失败：\(error)", systemImage: "exclamationmark.triangle.fill", tint: .orange)
                    }
                }
                .padding(.horizontal, 34).padding(.vertical, 24)
                .frame(maxWidth: 960)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color.primary.opacity(0.035))
        .navigationTitle("空间概览")
        .navigationSubtitle(model.lastScanDate.map { "上次扫描 " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "")
        .sheet(isPresented: $confirming) { CleanConfirmView() }
        .onReceive(NotificationCenter.default.publisher(for: .debugShowConfirm)) { _ in confirming = true }
    }

    private var storage: some View {
        let scanning = model.phase == .scanning
        let initial = model.phase == .idle
        return VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 15) {
                Image(systemName: "internaldrive.fill")
                    .font(.system(size: 38)).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(FileManager.default.displayName(atPath: "/"))
                        .font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    if let disk = model.disk {
                        Text("可用 \(disk.available.bytes)，共 \(disk.total.bytes)")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Spacer()
                Button {
                    if scanning { model.cancelScan() }
                    else if initial { model.startScan() }
                    else { confirming = true }
                } label: {
                    Text(scanning ? "停止扫描" : initial ? "开始扫描" : "查看清理清单")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .disabled(model.phase == .cleaning || (!initial && !scanning && model.selectedCount == 0))
            }
            if scanning {
                ProgressView(value: model.scanProgress.fraction)
                HStack {
                    Text("正在扫描 · \(model.scanProgress.completed) / \(model.scanProgress.total)")
                    Text(model.scanProgress.phase).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            } else {
                if let disk = model.disk {
                    DiskUsageBar(disk: disk, selected: model.selectedSize())
                        .help("已用 \(disk.used.bytes)，绿色部分为已选项目")
                }
                HStack {
                    if initial {
                        Label("只读扫描，清理前可逐项确认", systemImage: "checkmark.shield.fill")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("已选项目预计可释放 \(model.selectedSize().bytes)").fontWeight(.medium)
                    }
                    Spacer()
                    Button("磁盘空间分析 ›") { destination = .analysis }.buttonStyle(.link)
                }
            }
        }
        .font(.system(size: 12))
        .padding(22)
        .panelCard()
    }

    private func categories(height: CGFloat) -> some View {
        let reserved: CGFloat = model.hasFullDiskAccess ? 280 : 370
        let cardHeight = min(116, max(86, (height - reserved) / 3))
        let sizes = CleanCategory.navigationOrder.map { ($0, model.totalSize(in: $0)) }
        return VStack(spacing: 14) {
            HStack {
                Text("分类清理").font(.system(size: 14, weight: .semibold))
                Spacer()
                if model.lastScanDate != nil {
                    Text("共发现 \(model.totalSize().bytes)").foregroundStyle(.secondary)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 2), spacing: 16) {
                ForEach(sizes.sorted { $0.1 > $1.1 }, id: \.0) { category, size in
                    categoryCard(category, size: size, height: cardHeight)
                }
            }
        }
    }

    private func categoryCard(_ category: CleanCategory, size: Int64, height: CGFloat) -> some View {
        Button { destination = .category(category) } label: {
            HStack(spacing: 14) {
                Image(systemName: category.symbol).symbolVariant(.fill)
                    .font(.system(size: 21)).foregroundStyle(category.accent)
                    .frame(width: 44, height: 44)
                    .background(category.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                    .modifier(IconLift(hovered: hovered == category))
                VStack(alignment: .leading, spacing: 5) {
                    Text(category.title).font(.system(size: 14, weight: .semibold))
                    Text(category.shortSummary).font(.system(size: 12)).foregroundStyle(.secondary)
                    if model.lastScanDate != nil {
                        Text(size.bytes).font(.callout.monospacedDigit().weight(.medium))
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: height)
            .panelCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? category : nil }
    }
}
