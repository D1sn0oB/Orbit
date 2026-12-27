import Foundation

enum ChatClock {
    static func needsSeparator(_ date: Date, after previous: Date?, calendar: Calendar = .current) -> Bool {
        guard let previous else { return true }
        return !calendar.isDate(date, inSameDayAs: previous) || date.timeIntervalSince(previous) >= 300
    }

    static func label(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let clock = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        if calendar.isDate(date, inSameDayAs: now) { return "今天 \(clock)" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return "昨天 \(clock)" }
        let year = parts.year == calendar.component(.year, from: now) ? "" : "\(parts.year ?? 0)年"
        return "\(year)\(parts.month ?? 0)月\(parts.day ?? 0)日 \(clock)"
    }
}
