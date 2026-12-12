import SwiftUI
import WidgetKit
import ActivityKit

// MARK: - Shared glance snapshot

/// Mirrors `ArzetGlance` in the app target: the app writes it into the App Group, the widget reads it. Every field but
/// the ones a widget cannot live without is optional, so a snapshot written by an older build still decodes and the
/// widget shows what it does have instead of nothing.
struct ArzetGlance: Codable {
    var unread: Int
    var chats: Int
    var tasks: Int
    var note: String
    var chat: String
    var preview: String
    var hue: Double
    var lang: String
    var at: Date
    var track: String? = nil
    var artist: String? = nil
    var playing: Bool? = nil
    var part: Double? = nil

    static let sample = ArzetGlance(unread: 3, chats: 7, tasks: 4, note: "Release checklist",
                                    chat: "Design Crew", preview: "Please keep the radius large",
                                    hue: 295, lang: "en", at: Date(),
                                    track: "Night Drive", artist: "ARZET Session", playing: true, part: 0.42)

    init(unread: Int, chats: Int, tasks: Int, note: String, chat: String, preview: String,
         hue: Double, lang: String, at: Date,
         track: String? = nil, artist: String? = nil, playing: Bool? = nil, part: Double? = nil) {
        self.unread = unread
        self.chats = chats
        self.tasks = tasks
        self.note = note
        self.chat = chat
        self.preview = preview
        self.hue = hue
        self.lang = lang
        self.at = at
        self.track = track
        self.artist = artist
        self.playing = playing
        self.part = part
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        unread = (try? c.decode(Int.self, forKey: .unread)) ?? 0
        chats = (try? c.decode(Int.self, forKey: .chats)) ?? 0
        tasks = (try? c.decode(Int.self, forKey: .tasks)) ?? 0
        note = (try? c.decode(String.self, forKey: .note)) ?? ""
        chat = (try? c.decode(String.self, forKey: .chat)) ?? ""
        preview = (try? c.decode(String.self, forKey: .preview)) ?? ""
        hue = (try? c.decode(Double.self, forKey: .hue)) ?? 295
        lang = (try? c.decode(String.self, forKey: .lang)) ?? "en"
        at = (try? c.decode(Date.self, forKey: .at)) ?? Date()
        track = try? c.decode(String.self, forKey: .track)
        artist = try? c.decode(String.self, forKey: .artist)
        playing = try? c.decode(Bool.self, forKey: .playing)
        part = try? c.decode(Double.self, forKey: .part)
    }

    var ru: Bool { lang.lowercased().hasPrefix("ru") }
    var song: String { (track ?? "").trimmingCharacters(in: .whitespaces) }
}

enum GlanceStore {
    static let group = "group.com.organizationName.ARZET.shared"

    static func read() -> ArzetGlance? {
        guard let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
              let d = try? Data(contentsOf: base.appendingPathComponent("glance.json")) else { return nil }
        return try? JSONDecoder().decode(ArzetGlance.self, from: d)
    }
}

// MARK: - Palette and words

/// The app's theme is built from a single hue, so the widgets follow it instead of shipping a fixed colour.
private enum Look {
    static func norm(_ hue: Double) -> Double {
        let h = hue.truncatingRemainder(dividingBy: 360)
        return (h < 0 ? h + 360 : h) / 360
    }

    static func accent(_ hue: Double) -> Color {
        Color(hue: norm(hue), saturation: 0.58, brightness: 0.94)
    }

    static func surface(_ hue: Double) -> Color {
        Color(hue: norm(hue), saturation: 0.32, brightness: 0.11)
    }

    static func sub(_ hue: Double) -> Color {
        Color.white.opacity(0.62)
    }
}

/// Every line a widget says, in the language of the app: the extension carries no strings file of its own, so the words
/// live here and are picked by the language the app wrote down.
enum W {
    static func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let a = n % 100
        let b = n % 10
        if a >= 11 && a <= 14 { return many }
        if b == 1 { return one }
        if b >= 2 && b <= 4 { return few }
        return many
    }

    static func count(_ n: Int, _ ru: Bool, _ en: (String, String), _ rus: (String, String, String)) -> String {
        if ru { return "\(n) " + plural(n, rus.0, rus.1, rus.2) }
        return "\(n) " + (n == 1 ? en.0 : en.1)
    }

    static func unread(_ g: ArzetGlance) -> String {
        if g.unread == 0 { return g.ru ? "Всё прочитано" : "All caught up" }
        return count(g.unread, g.ru, ("message", "messages"), ("сообщение", "сообщения", "сообщений"))
    }

    static func tasks(_ g: ArzetGlance) -> String {
        if g.tasks == 0 { return g.ru ? "Нет открытых задач" : "No open tasks" }
        return count(g.tasks, g.ru, ("task", "tasks"), ("задача", "задачи", "задач"))
    }

    static func chats(_ g: ArzetGlance) -> String {
        count(g.chats, g.ru, ("chat", "chats"), ("чат", "чата", "чатов"))
    }

    static func nothingPlaying(_ g: ArzetGlance) -> String {
        g.ru ? "Ничего не играет" : "Nothing playing"
    }

    static func playing(_ g: ArzetGlance) -> String {
        g.ru ? "Играет" : "Playing"
    }

    static func paused(_ g: ArzetGlance) -> String {
        g.ru ? "На паузе" : "Paused"
    }

    static func playlist(_ g: ArzetGlance) -> String {
        g.ru ? "Плейлист в профиле" : "Playlist in profile"
    }

    static func noteShort(_ g: ArzetGlance) -> String {
        g.ru ? "Заметка" : "Note"
    }

    static func lastChat(_ g: ArzetGlance) -> String {
        g.ru ? "Последний чат" : "Last chat"
    }

    static func noChats(_ g: ArzetGlance) -> String {
        g.ru ? "Чатов пока нет" : "No chats yet"
    }

    static func noNote(_ g: ArzetGlance) -> String {
        g.ru ? "Заметок нет" : "No notes"
    }
}

// MARK: - Entries

struct GlanceEntry: TimelineEntry {
    let date: Date
    let data: ArzetGlance
}

struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry {
        GlanceEntry(date: Date(), data: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        completion(GlanceEntry(date: Date(), data: GlanceStore.read() ?? .sample))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        let entry = GlanceEntry(date: Date(), data: GlanceStore.read() ?? .sample)
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(900))))
    }
}

// MARK: - Shared pieces

private struct Brand: View {
    let g: ArzetGlance
    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(Look.accent(g.hue)).frame(width: 6, height: 6)
            Text("ARZET")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(Look.sub(g.hue))
            Spacer(minLength: 0)
        }
    }
}

/// A ring whose drawn part is a share, the same way the square over the app reads a download or a listen.
private struct ShareRing: View {
    var part: Double
    var line: CGFloat = 4

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.22), lineWidth: line)
            Circle()
                .trim(from: 0, to: max(min(part, 1), 0.002))
                .stroke(Color.white, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

private func songTitle(_ g: ArzetGlance) -> String {
    g.song.isEmpty ? W.nothingPlaying(g) : g.song
}

// MARK: - Overview widget: home screen, three sizes, and the lock screen

struct OverviewView: View {
    @Environment(\.widgetFamily) private var family
    let g: ArzetGlance

    private var accent: Color { Look.accent(g.hue) }
    private var sub: Color { Look.sub(g.hue) }
    private var brand: some View { Brand(g: g) }

    @ViewBuilder var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
            Spacer(minLength: 6)
            Text("\(g.unread)")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(g.unread > 0 ? Color.white : sub)
            Text(W.unread(g))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(sub)
                .lineLimit(2)
            Spacer(minLength: 6)
            HStack(spacing: 5) {
                Image(systemName: "checklist")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                Text(W.tasks(g)).font(.system(size: 12, weight: .medium)).foregroundStyle(sub).lineLimit(1)
            }
        }
    }

    @ViewBuilder var medium: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                brand
                Spacer(minLength: 4)
                Text("\(g.unread)")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(g.unread > 0 ? Color.white : sub)
                Text(W.unread(g)).font(.system(size: 11, weight: .medium)).foregroundStyle(sub).lineLimit(2)
            }
            .frame(maxWidth: 96, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                if g.chat.isEmpty {
                    Text(W.noChats(g)).font(.system(size: 13, weight: .semibold)).foregroundStyle(sub)
                } else {
                    Text(g.chat).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(g.preview).font(.system(size: 12)).foregroundStyle(sub).lineLimit(2)
                }
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    Image(systemName: "checklist")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                    Text(W.tasks(g)).font(.system(size: 12, weight: .medium)).foregroundStyle(sub).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// The tall one: the counts, the last chat and the song of the moment, which is what a full column of a home screen
    /// has room for and a small square does not.
    @ViewBuilder var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            brand
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(g.unread)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .foregroundStyle(g.unread > 0 ? Color.white : sub)
                Text(W.unread(g)).font(.system(size: 13, weight: .medium)).foregroundStyle(sub).lineLimit(2)
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                stat("checklist", W.tasks(g))
                stat("bubble.left.and.bubble.right", W.chats(g))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(W.lastChat(g))
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(accent)
                if g.chat.isEmpty {
                    Text(W.noChats(g)).font(.system(size: 13, weight: .medium)).foregroundStyle(sub)
                } else {
                    Text(g.chat).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(g.preview).font(.system(size: 12)).foregroundStyle(sub).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                ShareRing(part: g.part ?? 0, line: 3)
                    .frame(width: 40, height: 40)
                    .overlay(
                        Image(systemName: (g.playing ?? false) ? "waveform" : "music.note")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text(songTitle(g)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text((g.artist ?? "").isEmpty ? W.playlist(g) : (g.artist ?? ""))
                        .font(.system(size: 11)).foregroundStyle(sub).lineLimit(1)
                }
                Spacer(minLength: 0)
                Text("\(Int(((g.part ?? 0) * 100).rounded()))%")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(accent)
            }
        }
    }

    private func stat(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(accent)
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(sub).lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.white.opacity(0.10)))
    }

    var body: some View {
        Group {
            switch family {
            case .systemMedium: medium
            case .systemLarge: large
            case .accessoryCircular:
                Gauge(value: Double(min(g.unread, 50)), in: 0...50) {
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                } currentValueLabel: {
                    Text("\(g.unread)").font(.system(size: 13, weight: .bold))
                }
                .gaugeStyle(.accessoryCircularCapacity)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("ARZET").font(.system(size: 10, weight: .semibold)).tracking(1.1)
                    Text(W.unread(g)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(W.tasks(g)).font(.system(size: 11)).opacity(0.75).lineLimit(1)
                }
            case .accessoryInline:
                Label(W.unread(g), systemImage: "bubble.left.and.bubble.right.fill")
            default: small
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                Look.surface(g.hue)
                LinearGradient(colors: [Look.accent(g.hue).opacity(0.22), Color.clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

struct OverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ArzetGlance", provider: GlanceProvider()) { entry in
            OverviewView(g: entry.data)
        }
        .configurationDisplayName("ARZET")
        .description("Unread messages, open tasks and the last chat. · Непрочитанные, задачи и последний чат.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge,
                            .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Chats widget

struct ChatsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let g: ArzetGlance

    private var sub: Color { Look.sub(g.hue) }
    private var accent: Color { Look.accent(g.hue) }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                Gauge(value: Double(min(g.chats, 30)), in: 0...30) {
                    Image(systemName: "bubble.left.fill")
                } currentValueLabel: {
                    Text("\(g.chats)").font(.system(size: 13, weight: .bold))
                }
                .gaugeStyle(.accessoryCircularCapacity)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.chat.isEmpty ? W.noChats(g) : g.chat)
                        .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(W.unread(g)).font(.system(size: 11)).opacity(0.8).lineLimit(1)
                }
            case .accessoryInline:
                Label(W.unread(g), systemImage: "bubble.left.fill")
            case .systemMedium:
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Brand(g: g)
                        Spacer(minLength: 4)
                        Text("\(g.chats)")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text(W.chats(g)).font(.system(size: 11, weight: .medium)).foregroundStyle(sub).lineLimit(1)
                    }
                    .frame(maxWidth: 84, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(W.lastChat(g))
                            .font(.system(size: 10, weight: .semibold)).tracking(0.8).foregroundStyle(accent)
                        if g.chat.isEmpty {
                            Text(W.noChats(g)).font(.system(size: 13, weight: .medium)).foregroundStyle(sub)
                        } else {
                            Text(g.chat).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                            Text(g.preview).font(.system(size: 12)).foregroundStyle(sub).lineLimit(2)
                        }
                        Spacer(minLength: 2)
                        Text(W.unread(g)).font(.system(size: 12, weight: .medium)).foregroundStyle(accent).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            default:
                VStack(alignment: .leading, spacing: 0) {
                    Brand(g: g)
                    Spacer(minLength: 4)
                    if g.chat.isEmpty {
                        Text(W.noChats(g)).font(.system(size: 13, weight: .semibold)).foregroundStyle(sub).lineLimit(2)
                    } else {
                        Text(g.chat).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text(g.preview).font(.system(size: 12)).foregroundStyle(sub).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Text(W.unread(g))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(g.unread > 0 ? accent : sub)
                        .lineLimit(1)
                }
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                Look.surface(g.hue)
                LinearGradient(colors: [Look.accent(g.hue).opacity(0.24), Color.clear],
                               startPoint: .bottomLeading, endPoint: .topTrailing)
            }
        }
    }
}

struct ChatsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ArzetChats", provider: GlanceProvider()) { entry in
            ChatsWidgetView(g: entry.data)
        }
        .configurationDisplayName("ARZET · Chats")
        .description("The last chat and what is unread. · Последний чат и непрочитанное.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular,
                            .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Tasks widget

struct TasksWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let g: ArzetGlance

    private var accent: Color { Look.accent(g.hue) }
    private var sub: Color { Look.sub(g.hue) }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                Gauge(value: Double(min(g.tasks, 20)), in: 0...20) {
                    Image(systemName: "checklist")
                } currentValueLabel: {
                    Text("\(g.tasks)").font(.system(size: 13, weight: .bold))
                }
                .gaugeStyle(.accessoryCircularCapacity)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(W.tasks(g)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(g.note.isEmpty ? W.noNote(g) : g.note).font(.system(size: 11)).opacity(0.8).lineLimit(1)
                }
            case .accessoryInline:
                Label(W.tasks(g), systemImage: "checklist")
            case .systemMedium:
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Brand(g: g)
                        Spacer(minLength: 4)
                        Text("\(g.tasks)")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .foregroundStyle(g.tasks > 0 ? Color.white : sub)
                        Text(W.tasks(g)).font(.system(size: 11, weight: .medium)).foregroundStyle(sub).lineLimit(1)
                    }
                    .frame(maxWidth: 92, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(W.noteShort(g))
                            .font(.system(size: 10, weight: .semibold)).tracking(0.8).foregroundStyle(accent)
                        Text(g.note.isEmpty ? W.noNote(g) : g.note)
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                        Spacer(minLength: 2)
                        Text(W.unread(g)).font(.system(size: 12)).foregroundStyle(sub).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            default:
                VStack(alignment: .leading, spacing: 0) {
                    Brand(g: g)
                    Spacer(minLength: 4)
                    Text("\(g.tasks)")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(g.tasks > 0 ? Color.white : sub)
                    Text(W.tasks(g)).font(.system(size: 12, weight: .medium)).foregroundStyle(sub).lineLimit(2)
                    Spacer(minLength: 6)
                    Text(g.note.isEmpty ? W.noNote(g) : g.note)
                        .font(.system(size: 12)).foregroundStyle(sub).lineLimit(1)
                }
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                Look.surface(g.hue)
                LinearGradient(colors: [Look.accent(g.hue).opacity(0.20), Color.clear],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
            }
        }
    }
}

struct TasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ArzetTasks", provider: GlanceProvider()) { entry in
            TasksWidgetView(g: entry.data)
        }
        .configurationDisplayName("ARZET · Tasks")
        .description("Open tasks and the note of the moment. · Открытые задачи и заметка.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular,
                            .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Now playing widget

struct SongWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let g: ArzetGlance

    private var sub: Color { Look.sub(g.hue) }
    private var accent: Color { Look.accent(g.hue) }
    private var part: Double { min(max(g.part ?? 0, 0), 1) }

    private var line: String {
        guard !g.song.isEmpty else { return W.nothingPlaying(g) }
        return (g.playing ?? false) ? W.playing(g) : W.paused(g)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                Gauge(value: part, in: 0...1) {
                    Image(systemName: "music.note")
                } currentValueLabel: {
                    Text("\(Int((part * 100).rounded()))").font(.system(size: 12, weight: .bold))
                }
                .gaugeStyle(.accessoryCircularCapacity)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(songTitle(g)).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text((g.artist ?? "").isEmpty ? line : (g.artist ?? ""))
                        .font(.system(size: 11)).opacity(0.8).lineLimit(1)
                }
            case .accessoryInline:
                Label(songTitle(g), systemImage: "music.note")
            case .systemMedium:
                HStack(spacing: 14) {
                    ShareRing(part: part)
                        .frame(width: 62, height: 62)
                        .overlay(
                            Image(systemName: (g.playing ?? false) ? "waveform" : "music.note")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.white)
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(line)
                            .font(.system(size: 10, weight: .semibold)).tracking(0.8).foregroundStyle(accent)
                        Text(songTitle(g)).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Text((g.artist ?? "").isEmpty ? W.playlist(g) : (g.artist ?? ""))
                            .font(.system(size: 12)).foregroundStyle(sub).lineLimit(1)
                        Spacer(minLength: 2)
                        Text("\(Int((part * 100).rounded()))%")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(accent)
                    }
                    Spacer(minLength: 0)
                }
            default:
                VStack(alignment: .leading, spacing: 0) {
                    Brand(g: g)
                    Spacer(minLength: 6)
                    ShareRing(part: part, line: 3.5)
                        .frame(width: 52, height: 52)
                        .overlay(
                            Image(systemName: (g.playing ?? false) ? "waveform" : "music.note")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                        )
                    Spacer(minLength: 6)
                    Text(songTitle(g)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text((g.artist ?? "").isEmpty ? line : (g.artist ?? ""))
                        .font(.system(size: 11)).foregroundStyle(sub).lineLimit(1)
                }
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                Look.surface(g.hue)
                LinearGradient(colors: [Look.accent(g.hue).opacity(0.26), Color.clear],
                               startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

struct SongWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ArzetSong", provider: GlanceProvider()) { entry in
            SongWidgetView(g: entry.data)
        }
        .configurationDisplayName("ARZET · Now playing")
        .description("The song of the moment and how far it has gone. · Текущая песня и её прогресс.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular,
                            .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Note widget

struct NoteWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let g: ArzetGlance

    private var sub: Color { Look.sub(g.hue) }
    private var accent: Color { Look.accent(g.hue) }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                Image(systemName: "note.text")
                    .font(.system(size: 18, weight: .semibold))
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.note.isEmpty ? W.noNote(g) : g.note)
                        .font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    Text(W.tasks(g)).font(.system(size: 11)).opacity(0.8).lineLimit(1)
                }
            case .accessoryInline:
                Label(g.note.isEmpty ? W.noNote(g) : g.note, systemImage: "note.text")
            case .systemMedium:
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Brand(g: g)
                        Spacer(minLength: 4)
                        Text(W.noteShort(g))
                            .font(.system(size: 10, weight: .semibold)).tracking(0.8).foregroundStyle(accent)
                    }
                    .frame(maxWidth: 84, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(g.note.isEmpty ? W.noNote(g) : g.note)
                            .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(3)
                        Spacer(minLength: 2)
                        Text(W.tasks(g)).font(.system(size: 12)).foregroundStyle(sub).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            default:
                VStack(alignment: .leading, spacing: 0) {
                    Brand(g: g)
                    Spacer(minLength: 6)
                    Text(g.note.isEmpty ? W.noNote(g) : g.note)
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(3)
                    Spacer(minLength: 6)
                    HStack(spacing: 5) {
                        Image(systemName: "checklist")
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
                        Text(W.tasks(g)).font(.system(size: 12, weight: .medium)).foregroundStyle(sub).lineLimit(1)
                    }
                }
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                Look.surface(g.hue)
                LinearGradient(colors: [Look.accent(g.hue).opacity(0.18), Color.clear],
                               startPoint: .leading, endPoint: .trailing)
            }
        }
    }
}

struct NoteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ArzetNote", provider: GlanceProvider()) { entry in
            NoteWidgetView(g: entry.data)
        }
        .configurationDisplayName("ARZET · Note")
        .description("The note of the moment and its checklist. · Заметка и её пункты.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular,
                            .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Live Activity for the Dynamic Island

/// Mirrors `SongActivity` in the app target: what the app writes into the island while a song is coming into the library,
/// while a voice message is played or while one is turned into words. The island is what says that the phone is still
/// working while the app is behind another one or in the pocket, so nothing of it needs to be opened to be seen.
struct SongActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// How far the work has come, from 0 to 1: the share of a file, or the share of a voice message played.
        var part: Double
        /// The line under the title: "Downloading 42%", "Playing a voice message", "Turning a voice message into words".
        var line: String
        /// The two times of a voice message or a song, as "00:12" and "00:48".
        var time: String
        var whole: String
        var playing: Bool
        /// The speed a voice message is listened to at, as its own button writes it: "1×", "1.5×", "2×", "0.75×".
        var rate: String = ""
    }

    /// What is being worked on: a song of the service, or a voice message of a chat.
    var title: String
    var artist: String
    /// "song", "voice" or "text": the kind of work, which is what the glyph of the compact view shows.
    var kind: String
}

struct SongActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SongActivity.self) { context in
            // The lock screen and the banner: the same card as the widget, with the share and the line.
            HStack(spacing: 14) {
                ShareRing(part: part(context.state))
                    .frame(width: 54, height: 54)
                    .overlay(
                        Image(systemName: glyph(context.attributes.kind, context.state.playing))
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.attributes.title)
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(context.attributes.artist)
                        .font(.system(size: 12)).foregroundStyle(Color.white.opacity(0.62)).lineLimit(1)
                    Spacer(minLength: 2)
                    Text(context.state.line)
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.white.opacity(0.8)).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(context.state.time)
                        Spacer(minLength: 4)
                        Text(context.state.whole)
                    }
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.62))
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .activityBackgroundTint(Color(hue: 295.0 / 360, saturation: 0.32, brightness: 0.11))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ShareRing(part: part(context.state))
                        .frame(width: 44, height: 44)
                        .overlay(
                            Image(systemName: glyph(context.attributes.kind, context.state.playing))
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                        )
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.attributes.title)
                            .font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text(context.attributes.artist)
                            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.attributes.kind == "voice" {
                        Text(context.state.time)
                            .font(.system(size: 14, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.trailing, 6)
                    } else {
                        Text("\(Int((part(context.state) * 100).rounded()))%")
                            .font(.system(size: 15, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.trailing, 6)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.attributes.kind == "voice" {
                        // A voice message is listened to from the island: the speed, the next one of the conversation and
                        // the one before it, and the one that stops it. Each is a link, since a Live Activity cannot call
                        // into the app: the address opens it and the work happens there.
                        HStack(spacing: 10) {
                            voiceButton("rate", context.state.rate.isEmpty ? "1×" : context.state.rate)
                            Spacer(minLength: 4)
                            voiceButton("prev", "backward.end.fill")
                            voiceButton("next", "forward.end.fill")
                            voiceButton("stop", "stop.fill")
                        }
                        .padding(.horizontal, 4)
                        .padding(.bottom, 2)
                    } else {
                        VStack(spacing: 6) {
                            ProgressView(value: part(context.state))
                                .tint(.white)
                            HStack {
                                Text(context.state.line)
                                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                                Spacer(minLength: 6)
                                Text(context.state.time + " / " + context.state.whole)
                                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 4)
                        .padding(.bottom, 2)
                    }
                }
            } compactLeading: {
                // The compact view keeps the ring, which is the share, and nothing else: the island is small there.
                ShareRing(part: part(context.state))
                    .frame(width: 22, height: 22)
                    .padding(.leading, 2)
            } compactTrailing: {
                if context.attributes.kind == "voice" {
                    Text(context.state.rate.isEmpty ? "1×" : context.state.rate)
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.trailing, 2)
                } else {
                    Text("\(Int((part(context.state) * 100).rounded()))")
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.trailing, 2)
                }
            } minimal: {
                ShareRing(part: part(context.state))
                    .frame(width: 22, height: 22)
                    .overlay(
                        Image(systemName: glyph(context.attributes.kind, context.state.playing))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                    )
            }
            .keylineTint(.white)
        }
        .configurationDisplayName("ARZET · In the island")
        .description("A song that is coming into the library, a voice message played or one turned into words. · Загрузка песни и голосовые сообщения.")
    }

    /// One button of the island for a voice message: the speed in it, or a glyph that steps to the next one of the
    /// conversation, to the one before it, or that stops it. A Live Activity cannot call into the app, so the button is a
    /// link: the address opens the app and the app does the work.
    @ViewBuilder private func voiceButton(_ action: String, _ mark: String) -> some View {
        if let url = URL(string: "arzet://voice/" + action) {
            Link(destination: url) {
                Group {
                    if mark.hasSuffix(".fill") {
                        Image(systemName: mark).font(.system(size: 15, weight: .semibold))
                    } else {
                        Text(mark).font(.system(size: 13, weight: .bold).monospacedDigit())
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 48, height: 30)
                .background(Capsule().fill(Color.white.opacity(0.16)))
            }
        }
    }

    private func part(_ s: SongActivity.ContentState) -> Double {
        guard s.part.isFinite else { return 0 }
        return min(max(s.part, 0), 1)
    }

    private func glyph(_ kind: String, _ playing: Bool) -> String {
        switch kind {
        case "voice": return playing ? "waveform" : "pause.fill"
        case "text": return "text.bubble"
        default: return "arrow.down"
        }
    }
}

@main
struct ARZETWidgetsBundle: WidgetBundle {
    var body: some Widget {
        OverviewWidget()
        ChatsWidget()
        TasksWidget()
        SongWidget()
        NoteWidget()
        SongActivityWidget()
    }
}
