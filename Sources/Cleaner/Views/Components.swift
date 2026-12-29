import CleanCore
import SwiftUI

extension Int64 {
    var bytes: String { ByteFormat.file.string(fromByteCount: self) }
}

enum ByteFormat {
    /// 不用 “Zero KB” 这类文字写法；最小单位 KB，0 显示成 “0 KB” 而不是 “0 bytes”
    static let file: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        formatter.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        return formatter
    }()

    static let memory: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()
}

extension RiskLevel {
    var color: Color {
        switch self {
        case .safe: .green
        case .caution: .orange
        case .manual: .red
        }
    }

    var explanation: String {
        switch self {
        case .safe: "可自动重新生成，放心清理"
        case .caution: "可以恢复或重新下载，但需要花时间"
        case .manual: "个人数据，请逐项确认"
        }
    }
}

struct RiskBadge: View {
    let risk: RiskLevel

    var body: some View {
        Text(risk.title)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .foregroundStyle(risk.color)
            .background(risk.color.opacity(0.15), in: Capsule())
            .help(risk.explanation)
            .accessibilityLabel("风险：\(risk.title)，\(risk.explanation)")
    }
}

// MARK: - 卡片和提示

extension View {
    func panelCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: 17)
        return background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.09)))
    }
}

struct IconLift: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let hovered: Bool

    func body(content: Content) -> some View {
        let lifted = hovered && !reduceMotion
        content
            .scaleEffect(lifted ? 1.10 : 1)
            .offset(y: lifted ? -2 : 0)
            .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.24), value: lifted)
    }
}

struct PanelButtonStyle: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, compact ? 13 : 12)
            .frame(height: compact ? 25 : 29)
            .background(.primary.opacity(configuration.isPressed ? 0.15 : hovered ? 0.10 : 0.055), in: Capsule())
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovered = $0 }
    }
}

struct PanelSearch: View {
    let placeholder: String
    @Binding var query: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(placeholder, text: $query).textFieldStyle(.plain)
            if !query.isEmpty {
                Button("清除搜索", systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10).frame(height: 29)
        .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
    }
}

enum CardStyle {
    static let cornerRadius: CGFloat = 10
    static let padding: CGFloat = 16
    static let spacing: CGFloat = 12
}

extension View {
    /// 概览页统一的卡片样式
    func card(padding: CGFloat = CardStyle.padding) -> some View {
        self
            .padding(padding)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous))
    }
}

extension Font {
    /// 卡片里的主数值
    static let metricValue = Font.system(.title, design: .rounded, weight: .semibold).monospacedDigit()
}

/// 带图标的说明文字：只给图标上色，正文保持次要颜色，避免大段彩色文字
struct StatusNote: View {
    let text: String
    let symbol: String
    var tint: Color = .secondary
    var font: Font = .caption

    init(_ text: String, systemImage: String, tint: Color = .secondary, font: Font = .caption) {
        self.text = text
        self.symbol = systemImage
        self.tint = tint
        self.font = font
    }

    var body: some View {
        Label {
            Text(text)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(tint)
        }
        .font(font)
    }
}

/// 磁盘占用条：已用 / 已选可清理 / 可用
struct DiskUsageBar: View {
    let disk: DiskSpace
    var selected: Int64 = 0

    var body: some View {
        GeometryReader { geo in
            let total = max(Double(disk.total), 1)
            let used = min(geo.size.width, max(0, geo.size.width * Double(disk.used) / total))
            let marked = min(used, geo.size.width * Double(selected) / total)
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(Double(disk.used) / total > 0.9 ? Color.orange : Color.blue)
                    .frame(width: max(0, used - marked))
                if marked > 0 {
                    Capsule().fill(Color(red: 0.65, green: 0.85, blue: 0.17))
                        .frame(width: marked).offset(x: used - marked)
                }
            }
        }
        .frame(height: 8)
        .accessibilityElement()
        .accessibilityLabel("磁盘占用")
        .accessibilityValue("已用 \(disk.used.bytes)，已选 \(selected.bytes)，共 \(disk.total.bytes)")
    }
}

struct FullDiskAccessBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.title2)
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("需要“完全磁盘访问”权限").font(.headline)
                Text("否则扫描微信等 App 的数据时，系统会弹窗询问，扫描会暂停；废纸篓、Safari、邮件也无法扫描。授权后请重新打开余格。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button("前往授权") { model.openFullDiskAccessSettings() }
        }
        .card(padding: 14)
        .overlay(
            RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35))
        )
        .accessibilityElement(children: .contain)
    }
}

extension Date {
    var relativeDescription: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: self, relativeTo: Date())
    }
}
