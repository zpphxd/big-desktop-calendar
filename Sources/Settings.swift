import ServiceManagement
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, look, stickers, calendars, desktop
    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: "General"
        case .look: "Look"
        case .stickers: "Stickers"
        case .calendars: "Calendars"
        case .desktop: "Desktop & Keys"
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .look: "paintpalette"
        case .stickers: "square.on.square"
        case .calendars: "calendar"
        case .desktop: "keyboard"
        }
    }
}

let settingsSize = CGSize(width: 660, height: 668)

/// The Settings window: right-click the calendar → Settings…, the gear button, or ⌘,.
/// The sections sit in a row across the top that is always in view.
struct SettingsView: View {
    @ObservedObject var store: CalendarStore
    @State var tab: SettingsTab

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(SettingsTab.allCases) { t in
                    Button { tab = t } label: {
                        VStack(spacing: 3) {
                            Image(systemName: t.symbol)
                                .font(.system(size: 19))
                                .frame(height: 24)
                            Text(t.title)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                        }
                        .frame(width: 104, height: 52)
                        .foregroundStyle(tab == t ? Color.accentColor : Color.secondary)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(tab == t ? Color.primary.opacity(0.08) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == t ? .isSelected : [])
                }
            }
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(.bar)
            Divider()
            Group {
                switch tab {
                case .general: GeneralSettings(store: store)
                case .look: LookSettings(store: store)
                case .stickers: StickerSettings(store: store)
                case .calendars: CalendarSettings(store: store)
                case .desktop: DesktopSettings(store: store)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: settingsSize.width, height: settingsSize.height)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @ObservedObject var store: CalendarStore
    // Sparkle reads this same setting (its default comes from Info.plist).
    @AppStorage("SUAutomaticallyUpdate") private var autoUpdate = true
    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        Form {
            Section {
                TextField("Calendar name", text: $store.calendarName, prompt: Text("THE BIG DESKTOP CALENDAR"))
                Text("Shown big across the top, next to the year. Leave it empty to show just the year.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("Name") }

            Section {
                Toggle("Next 7 days panel", isOn: $store.showAgenda)
                Toggle("Countdowns next to the title", isOn: $store.showCountdowns)
                Toggle("Year progress bar", isOn: $store.showProgress)
                Toggle("Sticky notes", isOn: $store.showStickies)
                Toggle("Tips along the bottom", isOn: $store.showHints)
                Toggle("Holiday stickers on their dates", isOn: $store.showHolidays)
            } header: { Text("Show") }

            Section {
                Toggle("Cross off days that have passed", isOn: $store.crossOffPast)
                Toggle("Line up weekends in columns", isOn: $store.alignWeekdays)
                Text("Off: every month starts at column 1, like a printed wall calendar. On: weekends stack into stripes.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("Days") }

            Section {
                LabeledContent("Version", value: version)
                Toggle("Download and install updates automatically", isOn: $autoUpdate)
                HStack {
                    Text(autoUpdate ? "It checks once a day. A new version installs the next time the app quits or your Mac restarts."
                                    : "It still checks once a day and asks before installing anything.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Check Now") { NotificationCenter.default.post(name: .bigCalendarCheckForUpdates, object: nil) }
                }
            } header: { Text("Updates") }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Look

private struct LookSettings: View {
    @ObservedObject var store: CalendarStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Match my Mac's light and dark mode", isOn: $store.autoTheme)
                    .toggleStyle(.switch)
                if store.autoTheme {
                    HStack(spacing: 16) {
                        Picker("Day look", selection: $store.lightTheme) {
                            ForEach(ThemeID.allCases) { Text($0.name).tag($0) }
                        }
                        Picker("Night look", selection: $store.darkTheme) {
                            ForEach(ThemeID.allCases) { Text($0.name).tag($0) }
                        }
                    }
                    .frame(maxWidth: 520)
                }
            }
            .padding([.horizontal, .top], 20)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 16)], spacing: 16) {
                ForEach(ThemeID.allCases) { t in
                    Button {
                        if store.autoTheme {
                            if CalendarStore.systemIsDark { store.darkTheme = t } else { store.lightTheme = t }
                        }
                        store.theme = t
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            ThemePreview(theme: Theme.resolve(t, tint: nil))
                                .frame(height: 104)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(store.theme == t ? Color.accentColor : Color.secondary.opacity(0.3),
                                                  lineWidth: store.theme == t ? 3 : 1))
                            HStack {
                                Text(t.name).font(.system(size: 13, weight: .semibold))
                                Spacer()
                                if store.theme == t { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
    }
}

/// A tiny drawing of a theme: page, title bar, and a few rows of boxes.
private struct ThemePreview: View {
    let theme: Theme

    var body: some View {
        ZStack {
            (theme.wall ?? theme.paper ?? Color(hex: 0x1D1B22))
            VStack(alignment: .leading, spacing: 4) {
                RoundedRectangle(cornerRadius: 1.5).fill(theme.ink).frame(width: 64, height: 9)
                VStack(spacing: theme.cellInset > 0 ? 2 : 0) {
                    ForEach(0..<4, id: \.self) { r in
                        HStack(spacing: theme.cellInset > 0 ? 2 : 0) {
                            ForEach(0..<12, id: \.self) { c in
                                Rectangle()
                                    .fill(c % 7 >= 5 ? theme.weekendFill : (theme.cellInset > 0 ? theme.cellFill : .clear))
                                    .overlay(Rectangle().strokeBorder(theme.line, lineWidth: theme.cellInset > 0 ? 0 : 0.5))
                                    .overlay {
                                        if r == 2 && (3...5).contains(c) { Rectangle().fill(tagPalette[3]).padding(2) }
                                        if r == 1 && c == 8 { Rectangle().fill(theme.accent.opacity(0.9)).padding(1.5) }
                                    }
                            }
                        }
                    }
                }
            }
            .padding(10)
            .background(theme.poster ? Color.white : .clear)
            .padding(theme.poster ? 8 : 0)
        }
    }
}

// MARK: - Stickers

private struct StickerSettings: View {
    @ObservedObject var store: CalendarStore

    var body: some View {
        Form {
            Section {
                ForEach(store.planner.tags) { tag in
                    TagSettingsRow(tag: tag, store: store)
                }
                Button {
                    store.saveTag(id: nil, name: "New color",
                                  color: Color(hex: tagPresets.first { hex in !store.planner.tags.contains { $0.color.hexString == String(format: "%06X", hex) } } ?? tagPresets[0]))
                } label: { Label("Add a sticker color", systemImage: "plus") }
                Button { store.useClassicKitColors() } label: {
                    Label("Use the classic colors (orange, red, purple, yellow, lime)", systemImage: "paintpalette")
                }
            } header: {
                Text("Sticker kit")
            } footer: {
                Text("Drag a sticker from the bottom of the calendar onto any day. Stickers of the same color on neighboring days join into one strip, and whatever you write on them shrinks to fit.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack(spacing: 14) {
                    ForEach(stickerKinds, id: \.id) { kind in
                        VStack(spacing: 4) {
                            MiniStickerBadge(kind: kind, size: 26)
                            Text(kind.name).font(.caption)
                        }
                    }
                }
            } header: { Text("Mini stickers") } footer: {
                Text("Small round stickers for wins, workouts, and milestones. Up to three fit on a day.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct TagSettingsRow: View {
    let tag: Tag
    @ObservedObject var store: CalendarStore
    @State private var name: String
    @State private var color: Color

    init(tag: Tag, store: CalendarStore) {
        self.tag = tag
        _store = ObservedObject(wrappedValue: store)
        _name = State(initialValue: tag.name)
        _color = State(initialValue: tag.color)
    }

    var body: some View {
        HStack(spacing: 10) {
            ColorPicker("Color", selection: $color, supportsOpacity: false).labelsHidden()
            TextField("Name", text: $name, prompt: Text("Name"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .font(.custom(sharpieFont, size: 14))
            let used = store.blocksUsing(tag: tag.id)
            Text(used == 0 ? "not used" : "on \(used) day\(used == 1 ? "" : "s")")
                .font(.caption).foregroundStyle(.secondary).frame(width: 70, alignment: .trailing)
            Button(role: .destructive) { store.deleteTag(tag.id) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .disabled(store.planner.tags.count <= 1)
                .help(used > 0 ? "Remove; its stickers switch to another color" : "Remove")
        }
        .onChange(of: tag.color.hexString) { _, hex in
            if hex != color.hexString { color = tag.color }   // changed elsewhere (the classic colors button)
        }
        .task(id: "\(name)|\(color.hexString)") {
            guard name != tag.name || color.hexString != tag.color.hexString else { return }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { store.saveTag(id: tag.id, name: name, color: color) }
        }
    }
}

// MARK: - Calendars (import)

private struct CalendarSettings: View {
    @ObservedObject var store: CalendarStore

    var body: some View {
        Form {
            Section {
                if store.calendarStatus == .fullAccess {
                    ForEach(groupedCalendars, id: \.0) { source, calendars in
                        Text(source.uppercased()).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        ForEach(calendars) { c in
                            Toggle(isOn: Binding(get: { store.selectedCalendarIDs.contains(c.id) },
                                                 set: { store.setCalendar(c.id, selected: $0) })) {
                                HStack(spacing: 8) {
                                    Circle().fill(c.color).frame(width: 10, height: 10)
                                    Text(c.title)
                                }
                            }
                        }
                    }
                    Picker("New events and synced notes go to", selection: Binding(get: { store.effectiveWriteCalendarID ?? "" },
                                                                                  set: { store.writeCalendarID = $0 })) {
                        ForEach(store.writableCalendars) { c in Text("\(c.title) · \(c.source)").tag(c.id) }
                    }
                } else {
                    Button(store.calendarStatus == .notDetermined ? "Connect Apple Calendar" : "Allow access in System Settings") {
                        store.requestCalendarAccess()
                    }
                }
            } header: {
                Text("Apple Calendar")
            } footer: {
                Text("Anything in the Calendar app: iCloud, Google, Outlook, Exchange. Stays in sync both ways.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                ForEach(store.importSources) { src in
                    HStack {
                        Circle().fill(importPalette[src.colorIndex % importPalette.count]).frame(width: 10, height: 10)
                        Text(src.name)
                        Text("\(src.count) events").foregroundStyle(.secondary)
                        Spacer()
                        Button(role: .destructive) { store.removeSource(src.id) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                }
                Button { store.importICSFiles() } label: { Label("Choose .ics file…", systemImage: "doc.badge.plus") }
            } header: {
                Text("Calendar files (.ics)")
            } footer: {
                Text("Export one from Google, Outlook, a team, or a holiday calendar. It's a one-time copy.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var groupedCalendars: [(String, [CalendarChoice])] {
        Dictionary(grouping: store.availableCalendars, by: \.source).sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }
}

// MARK: - Desktop & keys

private struct DesktopSettings: View {
    @ObservedObject var store: CalendarStore
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var confirmRemove = false
    @State private var confirmReset = false
    @State private var didReset = false

    var body: some View {
        Form {
            Section {
                Toggle("Open Big Desktop Calendar when you log in", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            openAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            } header: { Text("Startup") }

            Section {
                LabeledContent("Peek over your windows") {
                    Text("⌃⌥C").font(.system(.body, design: .monospaced).weight(.semibold))
                }
                if !store.peekShortcutAvailable {
                    Text("Another app is using ⌃⌥C. Use “Peek Over Windows” in the menu-bar calendar icon instead.")
                        .font(.caption).foregroundStyle(.orange)
                }
                LabeledContent("Search the year") { Text("⌘F").font(.system(.body, design: .monospaced).weight(.semibold)) }
                LabeledContent("Close a card or drop a peek") { Text("Esc").font(.system(.body, design: .monospaced).weight(.semibold)) }
            } header: { Text("Keys") }

            Section {
                Picker("Desktop button", selection: $store.desktopButtonTop) {
                    Text("Bottom right").tag(false)
                    Text("Top right, above Today").tag(true)
                }
                .pickerStyle(.segmented)
                Text("The Desktop button opens your Desktop folder right on the calendar. Drag files in, out, onto folders, or onto a day to pin them.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Uncover the real desktop") {
                    NotificationCenter.default.post(name: .bigCalendarShowDesktop, object: nil)
                }
            } header: { Text("Desktop") }

            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Remove from desktop")
                        Text("Takes the calendar off your desktop. Everything on it is kept: open Big Desktop Calendar from Applications or Spotlight, or click its widget, and it comes back just as it was.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Remove…") { confirmRemove = true }
                }
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Reset Big Desktop Calendar")
                        Text(didReset ? "Done. It's a fresh calendar; a copy of the old one was saved first."
                                      : "Starts over with a fresh, empty calendar and the original settings.")
                            .font(.callout).foregroundStyle(didReset ? .green : .secondary)
                    }
                    Spacer()
                    Button("Reset…", role: .destructive) { confirmReset = true }
                }
            } header: { Text("Widget") }
        }
        .formStyle(.grouped)
        .alert("Remove Big Desktop Calendar from your desktop?", isPresented: $confirmRemove) {
            Button("Remove") { NotificationCenter.default.post(name: .bigCalendarRemove, object: nil) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your notes, stickers, and events are kept. To put it back just as it was, open Big Desktop Calendar from your Applications folder or Spotlight, or click its widget (add it from Edit Widgets).")
        }
        .alert("Are you sure you want to reset?", isPresented: $confirmReset) {
            Button("Reset Everything", role: .destructive) {
                store.resetEverything()
                openAtLogin = SMAppService.mainApp.status == .enabled
                didReset = true
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will remove all calendars and everything on this one: notes, stickers, birthdays, Misogi, sticky notes, events made in Big Desktop Calendar, countdowns, imported calendar files, connected Apple calendars, sticker colors, and settings.\n\nEvents in Apple Calendar itself are not deleted. A copy of everything is saved in Big Desktop Calendar's backups folder first.")
        }
    }
}
