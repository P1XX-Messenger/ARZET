import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - Shared activity attributes

/// Mirrors `NowPlayingAttributes` in the app. ActivityKit matches a running activity by this type name,
/// so both targets must declare exactly the same stored properties in the same order.
struct NowPlayingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var playing: Bool
        var hue: Double
        var elapsed: Double
        var duration: Double
        var rate: Double
        var stamp: Date
    }
    var app: String
}

// MARK: - Shared glance snapshot

/// Mirrors `ArzetGlance` in the app target: the app writes it into the App Group, the widget reads it.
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

    static let sample = ArzetGlance(unread: 3, chats: 7, tasks: 4, note: "Release checklist",
                                    chat: "Design Crew", preview: "Please keep the radius large",
                                    hue: 295, lang: "en", at: Date())
}

enum GlanceStore {
    static let group = "group.com.organizationName.ARZET.shared"

    static func read() -> ArzetGlance? {
        guard let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
              let d = try? Data(contentsOf: base.appendingPathComponent("glance.json")) else { return nil }
        return try? JSONDecoder().decode(ArzetGlance.self, from: d)
    }
}

// MARK: - Palette

/// The app's theme is built from a single hue, so the widget and the activity follow it instead of shipping a fixed colour.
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

private struct Artwork: View {
    let hue: Double
    var side: CGFloat = 46

    var body: some View {
        let accent = Look.accent(hue)
        ZStack {
            RoundedRectangle(cornerRadius: side * 0.28, style: .continuous)
                .fill(accent.opacity(0.22))
            RoundedRectangle(cornerRadius: side * 0.28, style: .continuous)
                .stroke(accent.opacity(0.35), lineWidth: 1)
            Image(systemName: "music.note")
                .font(.system(size: side * 0.44, weight: .semibold))
                .foregroundStyle(accent)
        }
        .frame(width: side, height: side)
    }
}

/// Animated bars: a pure indicator (not a button), so it cannot be mistaken for a pause control.
private struct Equalizer: View {
    let hue: Double
    let on: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach(0..<4, id: \.self) { i in
                Capsule()
                    .fill(Look.accent(hue).opacity(on ? 1 : 0.35))
                    .frame(width: 3, height: on ? [9, 18, 12, 15][i] : 5)
            }
        }
        .frame(width: 22, height: 20)
    }
}

private func clockText(_ s: Double) -> String {
    let n = Int(s.isFinite ? max(s, 0) : 0)
    return String(format: "%d:%02d", n / 60, n % 60)
}

/// The system draws the running bar and the elapsed time itself from the start/end dates, so nothing has to be
/// pushed to the activity every second.
private struct Progress: View {
    let state: NowPlayingAttributes.ContentState

    private var span: ClosedRange<Date>? {
        guard state.playing, state.duration > 1 else { return nil }
        let r = max(state.rate, 0.1)
        let start = state.stamp.addingTimeInterval(-state.elapsed / r)
        let end = state.stamp.addingTimeInterval(max(state.duration - state.elapsed, 0) / r)
        guard end > start else { return nil }
        return start...end
    }

    var body: some View {
        let accent = Look.accent(state.hue)
        VStack(spacing: 5) {
            if let s = span {
                ProgressView(timerInterval: s, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(accent)
            } else {
                ProgressView(value: min(max(state.elapsed, 0), max(state.duration, 1)), total: max(state.duration, 1))
                    .progressViewStyle(.linear)
                    .tint(accent)
            }
            HStack {
                if let s = span {
                    Text(timerInterval: s, pauseTime: nil, countsDown: false, showsHours: false)
                        .monospacedDigit()
                        .frame(width: 44, alignment: .leading)
                } else {
                    Text(clockText(state.elapsed))
                        .monospacedDigit()
                        .frame(width: 44, alignment: .leading)
                }
                Spacer(minLength: 0)
                Text(clockText(state.duration)).monospacedDigit()
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Look.sub(state.hue))
        }
    }
}

// MARK: - Lock screen / banner presentation

private struct NowPlayingLiveView: View {
    let state: NowPlayingAttributes.ContentState

    var body: some View {
        let accent = Look.accent(state.hue)
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Artwork(hue: state.hue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title.isEmpty ? "ARZET" : state.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(state.artist.isEmpty ? "ARZET" : state.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(Look.sub(state.hue))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Equalizer(hue: state.hue, on: state.playing)
            }
            Progress(state: state)
        }
        .padding(16)
        .activityBackgroundTint(Look.surface(state.hue))
        .activitySystemActionForegroundColor(accent)
    }
}

// MARK: - Live activity

struct NowPlayingLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NowPlayingAttributes.self) { ctx in
            NowPlayingLiveView(state: ctx.state)
        } dynamicIsland: { ctx in
            let accent = Look.accent(ctx.state.hue)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Artwork(hue: ctx.state.hue, side: 48)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Equalizer(hue: ctx.state.hue, on: ctx.state.playing)
                        .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ctx.state.title.isEmpty ? "ARZET" : ctx.state.title)
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(1)
                        Text(ctx.state.artist.isEmpty ? "ARZET" : ctx.state.artist)
                            .font(.system(size: 13))
                            .foregroundStyle(Look.sub(ctx.state.hue))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Progress(state: ctx.state)
                        .padding(.horizontal, 4)
                        .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: "music.note")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
            } compactTrailing: {
                Equalizer(hue: ctx.state.hue, on: ctx.state.playing)
                    .scaleEffect(0.7)
                    .frame(width: 18)
            } minimal: {
                Image(systemName: "music.note")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .keylineTint(accent)
        }
    }
}

// MARK: - Home screen widget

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

struct ArzetGlanceView: View {
    @Environment(\.widgetFamily) private var family
    let g: ArzetGlance

    private var accent: Color { Look.accent(g.hue) }
    private var sub: Color { Look.sub(g.hue) }
    private var ru: Bool { g.lang.lowercased().hasPrefix("ru") }

    private func t(_ en: String, _ ruText: String) -> String { ru ? ruText : en }

    private func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        let a = n % 100
        let b = n % 10
        if a >= 11 && a <= 14 { return many }
        if b == 1 { return one }
        if b >= 2 && b <= 4 { return few }
        return many
    }

    private func count(_ n: Int, _ en: (String, String), _ rus: (String, String, String)) -> String {
        if ru { return "\(n) " + plural(n, rus.0, rus.1, rus.2) }
        return "\(n) " + (n == 1 ? en.0 : en.1)
    }

    private var unreadLine: String {
        if g.unread == 0 { return t("All caught up", "Всё прочитано") }
        return count(g.unread, ("message", "messages"), ("сообщение", "сообщения", "сообщений"))
    }

    private var taskLine: String {
        if g.tasks == 0 { return g.note.isEmpty ? t("No open tasks", "Нет открытых задач") : g.note }
        return count(g.tasks, ("task", "tasks"), ("задача", "задачи", "задач"))
    }

    private var brand: some View {
        HStack(spacing: 5) {
            Circle().fill(accent).frame(width: 6, height: 6)
            Text("ARZET")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(sub)
            Spacer(minLength: 0)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
            Spacer(minLength: 6)
            Text("\(g.unread)")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(g.unread > 0 ? Color.white : sub)
            Text(unreadLine)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(sub)
                .lineLimit(2)
            Spacer(minLength: 6)
            HStack(spacing: 5) {
                Image(systemName: "checklist")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                Text(taskLine)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(sub)
                    .lineLimit(1)
            }
        }
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                brand
                Spacer(minLength: 4)
                Text("\(g.unread)")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(g.unread > 0 ? Color.white : sub)
                Text(unreadLine)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(sub)
                    .lineLimit(2)
            }
            .frame(maxWidth: 96, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                if g.chat.isEmpty {
                    Text(t("No chats yet", "Чатов пока нет"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(sub)
                } else {
                    Text(g.chat)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(g.preview)
                        .font(.system(size: 12))
                        .foregroundStyle(sub)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    Image(systemName: "checklist")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                    Text(taskLine)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(sub)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    var body: some View {
        Group {
            if family == .systemMedium { medium } else { small }
        }
        .containerBackground(for: .widget) {
            ZStack {
                Look.surface(g.hue)
                LinearGradient(colors: [accent.opacity(0.22), Color.clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

struct ArzetGlanceWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ArzetGlance", provider: GlanceProvider()) { entry in
            ArzetGlanceView(g: entry.data)
        }
        .configurationDisplayName("ARZET")
        .description("Unread messages, open tasks and the last chat.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct ARZETWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ArzetGlanceWidget()
        NowPlayingLive()
    }
}
