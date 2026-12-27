import Foundation

/// Civil dates are computed in the phone's zone; stored YYYY-MM-DD keys remain
/// absolute calendar dates and never move the user's recorded amounts.
enum DashboardCalendar {
    static func dayID(for now: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static func offsetDay(_ id: String, by days: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = id.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let shifted = calendar.date(byAdding: .day, value: days, to: day) else { return id }
        let c = calendar.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static func nextMidnight(after now: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(60)
    }

    struct PaymentPeriod: Identifiable {
        let year: Int
        let month: Int
        var id: String { String(format: "%04d-%02d", year, month) }
        var dueDateID: String {
            let nextYear = month == 12 ? year + 1 : year
            let nextMonth = month == 12 ? 1 : month + 1
            return String(format: "%04d-%02d-15", nextYear, nextMonth)
        }
    }

    static func recentPayments(todayID: String, count: Int) -> [PaymentPeriod] {
        let p = todayID.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return [] }
        return (1...max(1, count)).map { offset in
            let serial = p[0] * 12 + p[1] - 1 - offset
            return PaymentPeriod(year: serial / 12, month: serial % 12 + 1)
        }
    }
}
