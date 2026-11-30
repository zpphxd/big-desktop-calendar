import SwiftUI
import WidgetKit

/// A small widget for the macOS widget gallery. Click it and the calendar goes back on your desktop
/// (it opens the app; if the calendar is already up, it lifts it over your windows).
@main
struct BigDesktopCalendarWidgets: WidgetBundle {
    var body: some Widget { PutBackWidget() }
}

struct PutBackWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "putBack", provider: DayProvider()) { entry in
            PutBackView(date: entry.date)
                .containerBackground(Color(red: 0x24 / 255, green: 0x70 / 255, blue: 0xC2 / 255), for: .widget)
                .widgetURL(URL(string: "bigdesktopcalendar://show"))
        }
        .configurationDisplayName("Big Desktop Calendar")
        .description("Click to put your big calendar back on your desktop.")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

struct DayEntry: TimelineEntry {
    let date: Date
}

/// Just today's date: a new entry at each midnight for the next week.
struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry { DayEntry(date: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) {
        completion(DayEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let entries = [DayEntry(date: Date())] + (1...7).compactMap { cal.date(byAdding: .day, value: $0, to: today).map(DayEntry.init) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

/// A little white poster on the blue wall, like the calendar itself.
struct PutBackView: View {
    let date: Date
    private let blue = Color(red: 0x0D / 255, green: 0x6E / 255, blue: 0xB5 / 255)

    var body: some View {
        VStack(spacing: 0) {
            Text("BIG DESKTOP CALENDAR")
                .font(.custom("Impact", size: 15))
                .foregroundStyle(blue)
                .lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            Text(date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(.custom("DINCondensed-Bold", size: 15))
                .foregroundStyle(blue.opacity(0.7))
            Text(date.formatted(.dateTime.day()))
                .font(.custom("Impact", size: 50))
                .foregroundStyle(blue)
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(date.formatted(.dateTime.month(.wide).year()).uppercased())
                .font(.custom("DINCondensed-Bold", size: 14))
                .foregroundStyle(blue.opacity(0.7))
                .lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            Label("ON MY DESKTOP", systemImage: "arrow.up.left.and.arrow.down.right")
                .font(.custom("DINCondensed-Bold", size: 12))
                .foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(blue))
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.vertical, 10).padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .overlay(Rectangle().strokeBorder(blue.opacity(0.9), lineWidth: 2))
        .padding(10)
    }
}
