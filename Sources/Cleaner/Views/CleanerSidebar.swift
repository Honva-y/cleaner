import CleanCore
import SwiftUI

struct CleanerSidebar: View {
    static let expandedWidth: CGFloat = 168
    static let collapsedWidth: CGFloat = 56

    @Binding var destination: Destination?
    @Binding var collapsed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: Destination?
    @State private var settingsHovered = false
    @State private var logoHovered = false

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 1) {
                Button {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
                        collapsed.toggle()
                    }
                } label: {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 38, height: 38)
                        .modifier(IconLift(hovered: logoHovered))
                }
                .buttonStyle(LogoStyle(reduceMotion: reduceMotion))
                .onHover { logoHovered = $0 }
                .accessibilityLabel(collapsed ? "展开侧栏" : "收起侧栏")
                .help(collapsed ? "展开侧栏" : "收起侧栏")
                if !collapsed { Text("余格").font(.system(size: 16, weight: .semibold)) }
            }
            .padding(.leading, collapsed ? 0 : 2)
            .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)

            ScrollView {
                VStack(spacing: 0) {
                    row(.overview, "空间概览", "rectangle.3.group", .blue)
                    row(.analysis, "磁盘空间分析", "chart.pie", .cyan)
                    row(.applications, "应用卸载", "square.grid.2x2", .indigo)
                    row(.residues, "卸载残留", "archivebox", .orange)
                    heading("分类清理")
                    ForEach(CleanCategory.navigationOrder) { category in
                        row(.category(category), category.title, category.symbol, category.accent)
                    }
                    heading("管理")
                    row(.history, "清理记录", "clock.arrow.circlepath", .blue)
                    row(.device, "设备状态", "waveform.path.ecg", .pink)
                }
            }
            .scrollIndicators(.hidden)
            SettingsLink { label("设置", "gearshape", .gray, hovered: settingsHovered) }
                .onHover { settingsHovered = $0 }
                .buttonStyle(.plain).help("设置").accessibilityLabel("设置")
        }
        .padding(.horizontal, collapsed ? 7 : 8)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .frame(width: collapsed ? Self.collapsedWidth : Self.expandedWidth)
        .background(Color.blue.opacity(0.045), ignoresSafeAreaEdges: .all)
        .background(.regularMaterial, ignoresSafeAreaEdges: .all)
    }

    private func heading(_ title: String) -> some View {
        Group {
            if collapsed {
                Divider()
            } else {
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, collapsed ? 6 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: collapsed ? 18 : 27)
    }

    private func row(_ target: Destination, _ title: String, _ symbol: String, _ color: Color) -> some View {
        let selected = destination == target
        return Button { destination = target } label: {
            label(title, symbol, color, hovered: hovered == target)
                .fontWeight(selected ? .semibold : .regular)
                .background(Color.primary.opacity(selected ? 0.09 : 0),
                            in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? target : nil }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func label(_ title: String, _ symbol: String, _ color: Color, hovered: Bool) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).symbolVariant(.fill)
                .font(.system(size: 13, weight: .medium)).foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 6))
                .modifier(IconLift(hovered: hovered))
            if !collapsed { Text(title).font(.system(size: 13)).fixedSize() }
        }
        .padding(.leading, collapsed ? 0 : 10)
        .frame(maxWidth: .infinity, minHeight: 34, alignment: collapsed ? .center : .leading)
        .contentShape(Rectangle())
    }
}

private struct LogoStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.85 : 1)
            .animation(reduceMotion ? nil : .spring(duration: configuration.isPressed ? 0.1 : 0.35,
                                                    bounce: configuration.isPressed ? 0 : 0.45),
                       value: configuration.isPressed)
    }
}
