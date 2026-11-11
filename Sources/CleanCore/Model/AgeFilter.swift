import Foundation

/// 按时间批量勾选按月份列出的聊天文件：“1 个月前”“3 个月前”“半年前”“1 年前”。
/// 只勾选整个月都早于截止时间的月份，正在跨越截止时间的那个月不勾，避免误删较新的文件。
public enum AgeFilter: Int, CaseIterable, Sendable, Identifiable {
    case oneMonth = 1
    case threeMonths = 3
    case sixMonths = 6
    case oneYear = 12

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .oneMonth: "1 个月前"
        case .threeMonths: "3 个月前"
        case .sixMonths: "半年前"
        case .oneYear: "1 年前"
        }
    }

    /// 截止时间：当前时间往前推相应的月数
    public func cutoff(now: Date = Date(), calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .month, value: -rawValue, to: now) ?? now
    }

    /// `month` 形如 `2024-10`。这个月的最后一刻也早于截止时间才算“早于”。
    public func includes(month: String, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let start = Self.monthStart(month, calendar: calendar),
              let end = calendar.date(byAdding: .month, value: 1, to: start)
        else { return false }
        return end <= cutoff(now: now, calendar: calendar)
    }

    static func monthStart(_ month: String, calendar: Calendar) -> Date? {
        let parts = month.split(separator: "-")
        guard parts.count == 2, let year = Int(parts[0]), let value = Int(parts[1]), (1...12).contains(value) else { return nil }
        return calendar.date(from: DateComponents(year: year, month: value, day: 1))
    }
}
