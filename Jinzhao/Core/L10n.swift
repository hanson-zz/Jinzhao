import Foundation

/// 界面语言辅助：判断当前是否英文界面、按语言选日期格式、翻译运行时才知道的字符串（节气/节日名等）。
/// 中文是源语言；英文对照都在 Resources/Localization/en.lproj/Localizable.strings。
enum L10n {
    /// 当前界面是否为英文（与 Localizable.strings 的查找结果保持一致）
    static let isEnglish: Bool = (Bundle.main.preferredLocalizations.first ?? "").lowercased().hasPrefix("en")

    /// 日期格式用的 locale：英文界面用 en_US，否则 zh_CN
    static var locale: Locale { isEnglish ? Locale(identifier: "en_US") : Locale(identifier: "zh_CN") }

    /// 按语言选格式串的 DateFormatter
    static func formatter(zh: String, en: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.dateFormat = isEnglish ? en : zh
        return f
    }

    static func format(_ date: Date, zh: String, en: String) -> String {
        formatter(zh: zh, en: en).string(from: date)
    }

    /// 翻译一个运行时字符串（key 为中文原文）；没有对照时原样返回
    static func tr(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    /// 周几短名，下标 0 = 周日（与 Calendar.weekday - 1 对应）
    static var weekdayShort: [String] {
        isEnglish ? ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
                  : ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
    }

    /// 周几单字（月历表头等窄处），下标 0 = 周日
    static var weekdayNarrow: [String] {
        isEnglish ? ["S", "M", "T", "W", "T", "F", "S"]
                  : ["日", "一", "二", "三", "四", "五", "六"]
    }

    /// 农历前缀：「农历」/「Lunar 」
    static var lunarPrefix: String { isEnglish ? "Lunar " : "农历" }

    /// 节气、节日名（数据里是中文，显示时翻译）
    static func termOrHoliday(_ name: String) -> String { tr(name) }

    /// 「5 分钟」「2 小时」「1.5 小时」
    static func durationText(minutes m: Int) -> String {
        if m < 60 { return String(localized: "\(m) 分钟") }
        if m % 60 == 0 { return String(localized: "\(m / 60) 小时") }
        let h = String(format: "%.1f", Double(m) / 60)
        return String(localized: "\(h) 小时")
    }
}

// MARK: - 显示名（rawValue 会被持久化或用于传值，不改，只在显示处翻译）

extension ShellView.Section {
    var localizedTitle: String { L10n.tr(rawValue) }
}

extension AppearanceSetting {
    var localizedTitle: String { L10n.tr(rawValue) }
}

extension L10n {
    /// 日历格子副标题：节气日显示节气（英文界面显示英文名），否则显示农历日（保留中文）
    static func daySubtitle(_ day: Date) -> String {
        if let term = SolarTermTable.term(on: day) { return tr(term) }
        return LunarCalendar.info(for: day).dayText
    }
}
