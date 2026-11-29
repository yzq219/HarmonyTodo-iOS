import Foundation

struct LedgerCategory: Hashable, Identifiable {
    var name: String
    var icon: String
    var color: String
    var background: String
    var id: String { name }
}

struct LedgerDay: Hashable, Identifiable {
    var key: String = ""
    var label: String = ""
    var expenseCents: Int = 0
    var incomeCents: Int = 0
    var entries: [LedgerEntry] = []
    var id: String { key }
}

struct LedgerMonth: Hashable, Identifiable {
    var key: String = ""
    var label: String = ""
    var expenseCents: Int = 0
    var incomeCents: Int = 0
    var days: [LedgerDay] = []
    var id: String { key }
}

enum LedgerPlan {
    static let expenseCategories: [LedgerCategory] = [
        LedgerCategory(name: "饮食", icon: "✦", color: "#AB7242", background: "#FFF0DF"),
        LedgerCategory(name: "娱乐", icon: "♫", color: "#667BB4", background: "#E9EDFF"),
        LedgerCategory(name: "交通", icon: "➤", color: "#498495", background: "#E3F2F5"),
        LedgerCategory(name: "购物", icon: "◇", color: "#B87589", background: "#FCEBF0"),
        LedgerCategory(name: "医疗", icon: "✚", color: "#598E8A", background: "#E4F3F0"),
        LedgerCategory(name: "其他", icon: "•", color: "#72879B", background: "#EAF0F6")
    ]
    static let incomeCategories: [LedgerCategory] = [
        LedgerCategory(name: "工资", icon: "¥", color: "#287D70", background: "#DFF3EE"),
        LedgerCategory(name: "奖金", icon: "✧", color: "#398369", background: "#E3F4E9"),
        LedgerCategory(name: "兼职", icon: "▣", color: "#38848A", background: "#E0F2F3"),
        LedgerCategory(name: "红包", icon: "♡", color: "#BC7167", background: "#FCEBE9"),
        LedgerCategory(name: "退款", icon: "↩", color: "#598772", background: "#E9F2EC"),
        LedgerCategory(name: "其他", icon: "+", color: "#59807C", background: "#E8F0EF")
    ]

    static func categories(_ type: String) -> [LedgerCategory] { type == "income" ? incomeCategories : expenseCategories }

    static func categoryKeys() -> [String] {
        expenseCategories.map { "expense:\($0.name)" } + incomeCategories.map { "income:\($0.name)" }
    }

    static func filterSelection(_ filter: String) -> [String] {
        let all = categoryKeys()
        if filter.isEmpty { return all }
        if filter.hasPrefix("exclude-multi:") {
            let excluded = String(filter.dropFirst(14)).components(separatedBy: "|")
            return all.filter { !excluded.contains($0) }
        }
        if filter.hasPrefix("multi:") {
            let selected = String(filter.dropFirst(6)).components(separatedBy: "|")
            return all.filter { selected.contains($0) }
        }
        if filter.hasPrefix("exclude:") { let key = String(filter.dropFirst(8)); return all.filter { $0 != key } }
        return all.filter { $0 == filter }
    }

    static func filterExclusions(_ filter: String) -> [String] {
        let all = categoryKeys()
        if filter.hasPrefix("exclude-multi:") {
            let excluded = String(filter.dropFirst(14)).components(separatedBy: "|")
            return all.filter { excluded.contains($0) }
        }
        if filter.hasPrefix("exclude:") { let key = String(filter.dropFirst(8)); return all.filter { $0 == key } }
        return []
    }

    static func toggleExclusion(_ selected: [String], _ key: String) -> [String] {
        if selected.count == categoryKeys().count { return [key] }
        return selected.contains(key) ? selected.filter { $0 != key } : selected + [key]
    }

    static func selectionFilter(_ selected: [String], mode: String = "include") -> String {
        let all = categoryKeys()
        let ordered = all.filter { selected.contains($0) }
        if mode == "exclude" {
            if ordered.isEmpty { return "" }
            return ordered.count == 1 ? "exclude:\(ordered[0])" : "exclude-multi:\(ordered.joined(separator: "|"))"
        }
        return ordered.count == all.count ? "" : "multi:\(ordered.joined(separator: "|"))"
    }

    static func category(_ type: String, _ name: String) -> LedgerCategory {
        categories(type).first { $0.name == name } ?? categories(type)[5]
    }

    static func money(_ cents: Int) -> String {
        let value = abs(cents)
        let yuan = value / 100, fen = value % 100
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.maximumFractionDigits = 0
        let text = formatter.string(from: NSNumber(value: yuan)) ?? String(yuan)
        return "\(text).\(pad2(fen))"
    }

    static func parseAmount(_ text: String) throws -> Int {
        let value = text.trimmed
        guard Regex.test("^(?:0|[1-9]\\d{0,6})(?:\\.\\d{1,2})?$", value) else {
            throw AppError("金额需为 0.01–9,999,999.99 元，最多两位小数")
        }
        let parts = value.components(separatedBy: ".")
        let yuan = Int(parts[0]) ?? 0
        var fen = 0
        if parts.count > 1 {
            let fraction = parts[1].count == 1 ? parts[1] + "0" : parts[1]
            fen = Int(fraction) ?? 0
        }
        let cents = yuan * 100 + fen
        if cents < 1 || cents > 999_999_999 { throw AppError("金额需为 0.01–9,999,999.99 元") }
        return cents
    }

    static func validDay(_ day: String) -> Bool {
        guard Regex.test("^\\d{4}-\\d{2}-\\d{2}$", day) else { return false }
        let year = Int(day.prefix(4)) ?? 0
        let month = Int(day.dropFirst(5).prefix(2)) ?? 0
        let date = Int(day.dropFirst(8).prefix(2)) ?? 0
        if year < 1970 || year > 2100 || month < 1 || month > 12 { return false }
        return date >= 1 && date <= Clock.daysInMonth(year, month)
    }

    static func dayValue(_ day: String) -> Int {
        let year = Int(day.prefix(4)) ?? 1970
        let month = Int(day.dropFirst(5).prefix(2)) ?? 1
        let date = Int(day.dropFirst(8).prefix(2)) ?? 1
        return Clock.make(year, month, date, 12)
    }

    static func monthKey(_ day: String) -> String { String(day.prefix(7)) }

    static func monthLabel(_ key: String) -> String {
        "\(key.prefix(4))年\(Int(key.dropFirst(5).prefix(2)) ?? 1)月"
    }

    static func dayLabel(_ day: String) -> String {
        guard validDay(day) else { return day }
        let p = Clock.parts(dayValue(day))
        return "\(p.day)日  周\(DateUtil.weekdayNames[p.weekday])"
    }

    static func matchesFilter(_ entry: LedgerEntry, _ filter: String) -> Bool {
        if filter.isEmpty { return true }
        let category = "\(entry.type):\(entry.category)"
        if filter.hasPrefix("exclude-multi:") { return !String(filter.dropFirst(14)).components(separatedBy: "|").contains(category) }
        if filter.hasPrefix("multi:") { return String(filter.dropFirst(6)).components(separatedBy: "|").contains(category) }
        return filter.hasPrefix("exclude:") ? category != String(filter.dropFirst(8)) : category == filter
    }

    static func totals(_ entries: [LedgerEntry], _ month: String, _ filter: String = "") -> (expense: Int, income: Int) {
        var expense = 0, income = 0
        for entry in entries where monthKey(entry.day) == month && matchesFilter(entry, filter) {
            if entry.type == "income" { income += entry.amountCents } else { expense += entry.amountCents }
        }
        return (expense, income)
    }

    static func months(_ entries: [LedgerEntry], _ filter: String, now: Int, selectedMonth: String = "") -> [LedgerMonth] {
        var keys: [String] = []
        for entry in entries {
            let key = monthKey(entry.day)
            if !keys.contains(key) { keys.append(key) }
        }
        let current = String(DateUtil.dayKey(now).prefix(7))
        if !keys.contains(current) { keys.append(current) }
        if !selectedMonth.isEmpty && !keys.contains(selectedMonth) { keys.append(selectedMonth) }
        keys.sort(by: >)
        return keys.map { key in
            var month = LedgerMonth()
            month.key = key
            month.label = monthLabel(key)
            let filtered = entries.filter { monthKey($0.day) == key && matchesFilter($0, filter) }
            for entry in filtered {
                if entry.type == "income" { month.incomeCents += entry.amountCents } else { month.expenseCents += entry.amountCents }
            }
            var days: [String] = []
            for entry in filtered where !days.contains(entry.day) { days.append(entry.day) }
            days.sort(by: >)
            month.days = days.map { dayKey in
                var day = LedgerDay()
                day.key = dayKey
                day.label = dayLabel(dayKey)
                day.entries = filtered.filter { $0.day == dayKey }.sorted { $0.createdAt > $1.createdAt }
                for entry in day.entries {
                    if entry.type == "income" { day.incomeCents += entry.amountCents } else { day.expenseCents += entry.amountCents }
                }
                return day
            }
            return month
        }
    }
}
