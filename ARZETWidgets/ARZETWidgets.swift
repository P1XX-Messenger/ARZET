import SwiftUI
import WidgetKit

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

/// The app's theme is built from a single hue, so the widget follows it instead of shipping a fixed colour.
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
    }
}
