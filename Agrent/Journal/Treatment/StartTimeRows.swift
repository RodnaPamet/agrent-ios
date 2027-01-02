import SwiftUI

/// «Начален час» of a spraying (agri-saas #4146, owner 2027-01-02): optional,
/// for the year's file «Дневник (Excel)». Regulation (EU) 2023/564 asks for it
/// where the label limits the time.
struct StartTimeRows: View {
    /// «07:30», as the server keeps it. Nil is not recorded.
    @Binding var time: String?

    var body: some View {
        Toggle("Начален час", isOn: Binding(
            get: { time != nil },
            set: { time = $0 ? StartTime.text(Date()) : nil }))
        if let shown = time.flatMap({ StartTime.date($0) }) {
            DatePicker("Час", selection: Binding(
                get: { shown },
                set: { time = StartTime.text($0) }), displayedComponents: .hourAndMinute)
                .tint(Palette.DatePill.tint)
                .environment(\.locale, BgDate.locale)
        }
    }

    static let note = "По избор. Нужен е, когато етикетът ограничава времето за пръскане."
}

/// A time of day as text, and as the instant a picker needs. Both ways by the
/// phone's own clock, so what is picked is what is written.
enum StartTime {
    static func text(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    static func date(_ text: String, on day: Date = Date(), calendar: Calendar = .current) -> Date? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day)
    }
}
