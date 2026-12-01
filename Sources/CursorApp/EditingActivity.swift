import Foundation
import CursorCore

struct EditingDay: Codable, Equatable {
    var word = 0, slides = 0, wordAccepted = 0, slidesAccepted = 0
    var previews: Int { word + slides }
    var accepted: Int { wordAccepted + slidesAccepted }
    static func + (left: Self, right: Self) -> Self {
        Self(word: left.word + right.word, slides: left.slides + right.slides,
             wordAccepted: left.wordAccepted + right.wordAccepted, slidesAccepted: left.slidesAccepted + right.slidesAccepted)
    }
}

struct ActivityInterval {
    struct Bucket: Identifiable {
        let id: Date
        var count: EditingDay
    }
    let buckets: [Bucket]
    let total: EditingDay
    let start: Date
    let end: Date
}

final class EditingActivity {
    private let defaults: UserDefaults
    private let key = "dailyEditingCounts"
    private(set) var days: [String: EditingDay]
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        days = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: EditingDay].self, from: $0) } ?? [:]
    }
    private static func formatter(calendar: Calendar) -> DateFormatter {
        let result = DateFormatter()
        result.locale = Locale(identifier: "en_US_POSIX")
        result.calendar = calendar
        result.timeZone = calendar.timeZone
        result.dateFormat = "yyyy-MM-dd"
        return result
    }
    func record(_ host: OfficeHost, accepted: Bool, at date: Date = Date()) {
        let day = Self.formatter(calendar: Calendar(identifier: .gregorian)).string(from: date)
        switch (host, accepted) {
        case (.word, false): days[day, default: EditingDay()].word += 1
        case (.word, true): days[day, default: EditingDay()].wordAccepted += 1
        case (.powerPoint, false): days[day, default: EditingDay()].slides += 1
        case (.powerPoint, true): days[day, default: EditingDay()].slidesAccepted += 1
        }
        if let data = try? JSONEncoder().encode(days) { defaults.set(data, forKey: key) }
    }

    static func interval(_ days: [String: EditingDay], span: Int?, now: Date = Date()) -> ActivityInterval {
        let calendar = Calendar(identifier: .gregorian)
        let formatter = formatter(calendar: calendar)
        let today = calendar.startOfDay(for: now)
        let entries = days.compactMap { key, value in formatter.date(from: key).map { ($0, value) } }
        let start = span.flatMap { calendar.date(byAdding: .day, value: 1 - $0, to: today) }
            ?? min(today, entries.map(\.0).min() ?? today)
        let length = 1 + (calendar.dateComponents([.day], from: start, to: today).day ?? 0)
        let width = max(1, (length + 29) / 30)
        var buckets = stride(from: 0, to: length, by: width).map {
            ActivityInterval.Bucket(id: calendar.date(byAdding: .day, value: $0, to: start)!, count: EditingDay())
        }
        var total = EditingDay()
        for (day, value) in entries where day >= start && day <= today {
            let offset = calendar.dateComponents([.day], from: start, to: day).day ?? 0
            buckets[offset / width].count = buckets[offset / width].count + value
            total = total + value
        }
        return ActivityInterval(buckets: buckets, total: total, start: start, end: today)
    }
}
