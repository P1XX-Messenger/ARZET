import SwiftUI
import Foundation

// MARK: - what a group allows its members

/// The rules of a group beside its permissions: what is stopped before it is published, and what happens to the one
/// who tried. A word list, addresses, shouting, a flood of messages and the first hours of a new member are the things
/// a group of many people needs; a moderator is not always there to delete them by hand.
struct ModRules: Codable, Equatable {
    /// Words or phrases that may not appear: a message with one of them is dealt with before anyone reads it.
    var words: [String] = []
    /// What is done with such a message. 0 hides it under the notice of the moderators, 1 deletes it, 2 hides it and
    /// counts a warning for its author.
    var action: Int = 0
    /// Addresses of the web in the messages of the members: an invite, a shop, a scam. Moderators are not limited.
    var links: Bool = false
    /// A group that is read by everyone: only moderators and above may write.
    var readOnly: Bool = false
    /// A MESSAGE WRITTEN LIKE THIS is stopped: shouting is not a way to be heard.
    var caps: Bool = false
    /// How many messages a member may send in half a minute before the next ones are held back. 0 turns it off.
    var flood: Int = 0
    /// How many hours a member who has just joined may not send media or addresses. 0 turns it off.
    var newcomers: Int = 0
    /// How many warnings an author collects before a mute, and how long that mute lasts.
    var warnLimit: Int = 3
    var muteHours: Int = 24

    var wordActionTitle: String {
        switch action {
        case 1: return tx("Delete")
        case 2: return tx("Hide and warn")
        default: return tx("Hide")
        }
    }
}

extension Chat {
    var modNow: ModRules { mod ?? ModRules() }
    /// Whether the chat is read by the members and written by the team only.
    var isReadOnly: Bool { modNow.readOnly }
}

extension Member {
    /// A mute that ends by itself: the member was silenced for a time rather than for good.
    var mutedNow: Bool { muted || (mutedUntil.map { $0 > Date() } ?? false) }
    /// How long the mute has left, in whole hours, when it was given for a time.
    var muteLeftHours: Int {
        guard let u = mutedUntil, u > Date() else { return 0 }
        return max(1, Int(ceil(u.timeIntervalSinceNow / 3600)))
    }
}

// MARK: - the filter itself

/// The verdict on one message before it is published: what, if anything, is wrong with it, and what the author is told.
enum ModVerdict: Equatable {
    case ok
    /// The message carries a word of the list: it is not published as it is.
    case word(String)
    /// An address in the message of somebody who is not allowed to send one.
    case link
    /// Shouting.
    case caps
    /// Too many messages at once.
    case flood
    /// A member in their first hours, sending what they may not yet.
    case newcomer

    var title: String {
        switch self {
        case .ok: return ""
        case .word(let w): return tx("This word is not allowed") + ": " + w
        case .link: return tx("Links are not allowed here")
        case .caps: return tx("Please do not write in capitals")
        case .flood: return tx("Too many messages at once")
        case .newcomer: return tx("New members cannot send this yet")
        }
    }
}

enum ModFilter {
    static let addr = try? NSRegularExpression(pattern: "(?i)(https?://|www\\.|[a-z0-9-]{2,}\\.[a-z]{2,}(/|\\s|$)|t\\.me/)")

    /// Everything a group stops before a message is published. The verdict is about the message that is going out
    /// from this account; `flood` is how many it already sent in the last half minute.
    static func check(_ m: Msg, _ ch: Chat, _ rules: ModRules, flood: Int) -> ModVerdict {
        let t = m.shown.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rules.words.isEmpty, !t.isEmpty {
            let low = t.lowercased()
            for w in rules.words where !w.isEmpty {
                if low.contains(w.lowercased()) { return .word(w) }
            }
        }
        let late = rules.newcomers > 0 && isNewcomer(ch)
        if rules.links, hasAddress(t), !t.isEmpty { return .link }
        if late, hasMedia(m) || (late && !t.isEmpty && hasAddress(t)) { return .newcomer }
        if rules.caps, shouting(t) { return .caps }
        if rules.flood > 0, flood >= rules.flood { return .flood }
        return .ok
    }

    /// Whether this account is still in the first hours of the chat.
    static func isNewcomer(_ ch: Chat) -> Bool {
        guard let me = ch.myMember, me.role < .moderator else { return false }
        return Date().timeIntervalSince(me.joined) < Double(max(ch.modNow.newcomers, 0)) * 3600
    }

    static func hasAddress(_ s: String) -> Bool {
        guard let re = addr else { return s.contains("http") }
        return re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// A line of a few letters is not shouting, and neither are the short words people write in capitals on purpose.
    static func shouting(_ s: String) -> Bool {
        let letters = s.filter { $0.isLetter }
        guard letters.count >= 8 else { return false }
        let upper = letters.filter { $0.isUppercase }
        return Double(upper.count) / Double(letters.count) > 0.7
    }

    /// Whether a message carries media of any kind: a photo, a clip, a file, a voice note, a sticker or a song.
    static func hasMedia(_ m: Msg) -> Bool {
        !m.atts.isEmpty || m.voice != nil || m.gif != nil || m.sticker != nil || m.stickerFile != nil || m.music != nil || m.frame != nil
    }
}

// MARK: - moderation of a chat

extension AppState {
    func setMod(_ cid: UUID, _ f: (inout ModRules) -> Void) {
        guard let i = idx(cid), chats[i].can(.info) else {
            toast("Not allowed")
            return
        }
        var r = chats[i].mod ?? ModRules()
        let old = r
        f(&r)
        guard r != old else { return }
        withAnimation(Anim.soft) { chats[i].mod = r }
    }

    func setReadOnly(_ cid: UUID, _ on: Bool) {
        guard let i = idx(cid), chats[i].can(.info) else {
            toast("Not allowed")
            return
        }
        setMod(cid) { $0.readOnly = on }
        logAct(cid, (on ? tx("Enabled") : tx("Disabled")) + ": " + tx("Only moderators can write"))
        toast(on ? "Members can only read now" : "Members can write again")
    }

    /// Adds words to the list of the chat: the field takes several of them at once, separated by commas or lines.
    @discardableResult
    func addWords(_ cid: UUID, _ raw: String) -> Int {
        guard let i = idx(cid), chats[i].can(.info) else { return 0 }
        let parts = raw
            .components(separatedBy: CharacterSet(charactersIn: ",\n;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        var list = chats[i].mod?.words ?? []
        var added = 0
        for p in parts where !list.contains(p) {
            list.append(p)
            added += 1
        }
        guard added > 0 else {
            toast("These words are already in the list")
            return 0
        }
        var r = chats[i].mod ?? ModRules()
        r.words = list
        withAnimation(Anim.soft) { chats[i].mod = r }
        logAct(cid, tx("Word filter") + ": +\(added)")
        toast(added == 1 ? "Word added" : "Words added")
        return added
    }

    func removeWord(_ cid: UUID, _ w: String) {
        guard let i = idx(cid), chats[i].can(.info) else { return }
        var r = chats[i].mod ?? ModRules()
        r.words.removeAll { $0 == w }
        withAnimation(Anim.soft) { chats[i].mod = r }
    }

    /// A warning for one author of a message. A member who collects as many warnings as the chat allows is silenced for
    /// the length the chat sets, so the team does not have to watch the counter by hand.
    func warnUser(_ cid: UUID, _ uid: String, reason: String = "") {
        guard let i = idx(cid), chats[i].can(.moderate), uid != Identity.id else {
            toast("Not allowed")
            return
        }
        materialize(i)
        guard let k = chats[i].roster?.firstIndex(where: { $0.id == uid }) else {
            toast("This member is not in the chat")
            return
        }
        let rules = chats[i].modNow
        let name = memberName(chats[i].roster?[k] ?? Member(id: uid, name: "", hue: 0))
        let warns = (chats[i].roster?[k].warns ?? 0) + 1
        withAnimation(Anim.soft) { chats[i].roster?[k].warns = warns }
        logAct(cid, tx("Warning") + ": " + name + (reason.isEmpty ? "" : " — " + reason))
        if rules.warnLimit > 0 && warns >= rules.warnLimit {
            muteFor(cid, uid, hours: rules.muteHours)
            withAnimation(Anim.soft) { chats[i].roster?[k].warns = 0 }
            logAct(cid, tx("Muted for the warnings") + ": " + name)
            toast("Muted for the warnings")
        } else {
            toast(tx("Warning") + " \(warns)" + (rules.warnLimit > 0 ? " / \(rules.warnLimit)" : ""))
        }
    }

    /// A warning the chat gives by itself: the rules of a group stop a message, and its author collects one. The team
    /// warns people by hand with `warnUser`; this one is the same counting, for the account that wrote the message.
    func autoWarn(_ cid: UUID, reason: String) {
        guard let i = idx(cid), chats[i].kind != .direct else { return }
        let rules = chats[i].modNow
        guard rules.warnLimit > 0 else { return }
        materialize(i)
        guard let k = chats[i].roster?.firstIndex(where: { $0.id == Identity.id }) else { return }
        let warns = (chats[i].roster?[k].warns ?? 0) + 1
        withAnimation(Anim.soft) { chats[i].roster?[k].warns = warns }
        logAct(cid, tx("Warning") + ": " + reason)
        guard warns >= rules.warnLimit else { return }
        withAnimation(Anim.soft) {
            chats[i].roster?[k].warns = 0
            chats[i].roster?[k].muted = rules.muteHours <= 0
            chats[i].roster?[k].mutedUntil = rules.muteHours > 0
                ? Date().addingTimeInterval(Double(rules.muteHours) * 3600)
                : nil
        }
        logAct(cid, tx("Muted for the warnings"))
        toast("Muted for the warnings")
    }

    /// Silences a member for a number of hours; 0 silences them until somebody lifts it.
    func muteFor(_ cid: UUID, _ uid: String, hours: Int) {
        guard let i = idx(cid), chats[i].can(.kick) else {
            toast("Not allowed")
            return
        }
        materialize(i)
        guard let k = chats[i].roster?.firstIndex(where: { $0.id == uid }),
              let t = chats[i].roster?[k], chats[i].canRemove(t) else {
            toast("Not allowed")
            return
        }
        let name = memberName(t)
        withAnimation(Anim.soft) {
            chats[i].roster?[k].muted = hours <= 0
            chats[i].roster?[k].mutedUntil = hours > 0 ? Date().addingTimeInterval(Double(hours) * 3600) : nil
        }
        logAct(cid, tx("Muted") + ": " + name + (hours > 0 ? " · \(hours) \(tx("h"))" : ""))
        toast(hours > 0 ? tx("Muted") + ": \(hours) \(tx("h"))" : "Member muted")
    }

    func unmuteMember(_ cid: UUID, _ uid: String) {
        guard let i = idx(cid), chats[i].can(.kick) else { return }
        materialize(i)
        guard let k = chats[i].roster?.firstIndex(where: { $0.id == uid }) else { return }
        withAnimation(Anim.soft) {
            chats[i].roster?[k].muted = false
            chats[i].roster?[k].mutedUntil = nil
        }
        toast("Member unmuted")
    }

    /// The number of messages this account sent into a chat in the last half minute, for the flood limit.
    func floodCount(_ key: String) -> Int {
        let now = Date()
        let list = (floodLog[key] ?? []).filter { now.timeIntervalSince($0) < 30 }
        floodLog[key] = list
        return list.count
    }

    /// The cleanup of a group: what a moderator removes in one move rather than message by message.
    enum Purge: CaseIterable {
        case links, media, files, voice, stickers, mine, all

        var title: String {
            switch self {
            case .links: return tx("Links")
            case .media: return tx("Photos and video")
            case .files: return tx("Files")
            case .voice: return tx("Voice messages")
            case .stickers: return tx("GIF and stickers")
            case .mine: return tx("My messages")
            case .all: return tx("Everything")
            }
        }
    }

    func matches(_ p: Purge, _ m: Msg) -> Bool {
        switch p {
        case .links: return ModFilter.hasAddress(m.searchText)
        case .media: return m.atts.contains { $0.kind == .photo || $0.kind == .video }
        case .files: return m.atts.contains { $0.kind == .file }
        case .voice: return m.voice != nil
        case .stickers: return m.sticker != nil || m.stickerFile != nil || m.gif != nil
        case .mine: return m.mine || m.authorKey == Identity.id
        case .all: return true
        }
    }

    /// Removes every message of a chat that matches what was chosen, with the same dissolve a single deletion has.
    /// Only what the role of this account may delete is touched: its own messages, or those of others as well when the
    /// role allows deleting them.
    @discardableResult
    func purge(_ cid: UUID, _ p: Purge, from uid: String? = nil) -> Int {
        guard let i = idx(cid), chats[i].can(.delete) else {
            toast("Not allowed")
            return 0
        }
        let targets = chats[i].msgs.filter { m in
            if let u = uid, m.authorKey != u { return false }
            return matches(p, m)
        }
        guard !targets.isEmpty else {
            toast("Nothing to delete")
            return 0
        }
        let ids = Set(targets.map { $0.id })
        for m in targets { dropMedia(m) }
        withAnimation(Anim.soft) {
            chats[i].msgs.removeAll { ids.contains($0.id) }
            chats[i].pins.removeAll { ids.contains($0) }
        }
        logAct(cid, tx("Cleanup") + ": " + p.title + " · \(targets.count)")
        toast(tx("Deleted") + ": \(targets.count)")
        return targets.count
    }
}

// MARK: - moderation settings of a group

/// Everything a group is moderated by, on one page: who of the team answers for it, what the members may do, which
/// words and addresses are stopped, what the author of a stopped message is told, and the way to clean the chat up.
struct GroupModerationView: View {
    let cid: UUID
    @EnvironmentObject var st: AppState
    @Environment(\.m3) var c
    @State var word = ""
    @State var purge: AppState.Purge? = nil
    @State var confirmPurge = false

    var chat: Chat? { st.chats.first { $0.id == cid } }

    var body: some View {
        if let ch = chat { page(ch) } else { Color.clear }
    }

    func switchRow(_ ic: Ic, _ t: String, _ sub: String, _ on: Bool, _ set: @escaping (Bool) -> Void) -> some View {
        ToggleRow(icon: ic, title: t, sub: sub, on: Binding(get: { on }, set: { set($0) }))
    }

    @ViewBuilder func moderators(_ ch: Chat) -> some View {
        let team = st.roster(ch).filter { $0.role >= .moderator }
        Panel(tx("Moderators") + "  \(team.count)") {
            if team.isEmpty {
                NoteText(text: tx("No moderators yet"))
            }
            ForEach(team) { m in
                HStack(spacing: 14) {
                    if m.id == Identity.id { OwnAvatar(size: 38) } else { Avatar(name: st.memberName(m), hue: m.hue, size: 38) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(st.memberName(m)).font(F(16)).foregroundColor(c.onSurface).lineLimit(1)
                        Text(m.role.title).font(F(12)).foregroundColor(c.onSurfaceVariant)
                    }
                    Spacer()
                    if m.warns > 0 {
                        Text("⚠︎ \(m.warns)").font(F(12, .semibold)).foregroundColor(c.error)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 7)
            }
            if ch.can(.admins) {
                M3Button(title: tx("Appoint a moderator"), icon: .shield, style: .tonal, full: true) {
                    st.push(.members(ch.id))
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
        }
    }

    @ViewBuilder func restrictions(_ ch: Chat) -> some View {
        Panel(tx("Restrictions")) {
            switchRow(.lock, tx("Only moderators can write"), tx("The group is read by everyone and written by the team"), ch.isReadOnly) { st.setReadOnly(ch.id, $0) }
            switchRow(.link, tx("Links are not allowed"), tx("An address in a message of a member is stopped"), ch.modNow.links) { v in st.setMod(cid) { $0.links = v } }
            switchRow(.text, tx("No shouting"), tx("A message written in capitals is stopped"), ch.modNow.caps) { v in st.setMod(cid) { $0.caps = v } }
            VStack(alignment: .leading, spacing: 10) {
                Text(tx("Flood")).font(F(16)).foregroundColor(c.onSurface)
                Text(tx("How many messages a member may send in half a minute. The next ones wait.")).font(F(13)).foregroundColor(c.onSurfaceVariant)
                Seg(items: [tx("Off"), "3", "5", "10", "20"], sel: Binding<Int>(get: {
                    [0, 3, 5, 10, 20].firstIndex(of: ch.modNow.flood) ?? 0
                }, set: { v in
                    let vals = [0, 3, 5, 10, 20]
                    st.setMod(cid) { $0.flood = vals[min(max(v, 0), vals.count - 1)] }
                }))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            VStack(alignment: .leading, spacing: 10) {
                Text(tx("New members")).font(F(16)).foregroundColor(c.onSurface)
                Text(tx("The first hours of a member: media and addresses are held back until they are over.")).font(F(13)).foregroundColor(c.onSurfaceVariant)
                Seg(items: [tx("Off"), "1 \(tx("h"))", "24 \(tx("h"))", "7 " + tx("days")], sel: Binding<Int>(get: {
                    [0, 1, 24, 168].firstIndex(of: ch.modNow.newcomers) ?? 0
                }, set: { v in
                    let vals = [0, 1, 24, 168]
                    st.setMod(cid) { $0.newcomers = vals[min(max(v, 0), vals.count - 1)] }
                }))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder func words(_ ch: Chat) -> some View {
        let rules = ch.modNow
        Panel(tx("Word filter") + "  \(rules.words.count)") {
            Text(tx("A message with one of these words is dealt with before the members read it. Words are compared without the case and inside longer words too."))
                .font(F(13))
                .foregroundColor(c.onSurfaceVariant)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                M3Field(label: tx("A word, or several separated by commas"), text: $word, icon: .text)
                IconBtn(ic: .plus, bg: c.primaryContainer, fg: c.onPrimaryContainer) {
                    let t = word
                    word = ""
                    _ = st.addWords(cid, t)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            if rules.words.isEmpty {
                NoteText(text: tx("The list is empty"))
            } else {
                VStack(spacing: 0) {
                    ForEach(rules.words, id: \.self) { w in
                        HStack(spacing: 12) {
                            Text(w).font(F(15)).foregroundColor(c.onSurface).lineLimit(1)
                            Spacer(minLength: 6)
                            IconView(ic: .close, size: 16, color: c.onSurfaceVariant)
                                .frame(width: 34, height: 34)
                                .contentShape(Rectangle())
                                .onTapGesture { st.removeWord(cid, w) }
                        }
                        .padding(.horizontal, 20)
                        .frame(height: 42)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(tx("What happens to such a message")).font(F(16)).foregroundColor(c.onSurface)
                Seg(items: [tx("Hide"), tx("Delete"), tx("Hide and warn")], sel: Binding<Int>(get: {
                    min(max(rules.action, 0), 2)
                }, set: { v in
                    st.setMod(cid) { $0.action = min(max(v, 0), 2) }
                }))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder func warnings(_ ch: Chat) -> some View {
        let rules = ch.modNow
        Panel(tx("Warnings")) {
            Text(tx("A warning is counted for the author of a stopped message. As many warnings as the chat allows and the author is silenced for a while."))
                .font(F(13))
                .foregroundColor(c.onSurfaceVariant)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 10) {
                Text(tx("Warnings before a mute")).font(F(16)).foregroundColor(c.onSurface)
                Seg(items: [tx("Off"), "1", "2", "3", "5"], sel: Binding<Int>(get: {
                    [0, 1, 2, 3, 5].firstIndex(of: rules.warnLimit) ?? 3
                }, set: { v in
                    let vals = [0, 1, 2, 3, 5]
                    st.setMod(cid) { $0.warnLimit = vals[min(max(v, 0), vals.count - 1)] }
                }))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            VStack(alignment: .leading, spacing: 10) {
                Text(tx("Length of the mute")).font(F(16)).foregroundColor(c.onSurface)
                Seg(items: [tx("Forever"), "1 \(tx("h"))", "8 \(tx("h"))", "24 \(tx("h"))", "7 " + tx("days")], sel: Binding<Int>(get: {
                    [0, 1, 8, 24, 168].firstIndex(of: rules.muteHours) ?? 3
                }, set: { v in
                    let vals = [0, 1, 8, 24, 168]
                    st.setMod(cid) { $0.muteHours = vals[min(max(v, 0), vals.count - 1)] }
                }))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder func cleanup(_ ch: Chat) -> some View {
        Panel(tx("Cleanup")) {
            Text(tx("Removes what is chosen in one move, with the same dissolve a single message has. What the role of this account may not delete stays."))
                .font(F(13))
                .foregroundColor(c.onSurfaceVariant)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AppState.Purge.allCases, id: \.self) { p in
                        MiniAction(title: p.title) {
                            purge = p
                            confirmPurge = true
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 12)
        }
    }

    @ViewBuilder func banned(_ ch: Chat) -> some View {
        if !(ch.bans ?? []).isEmpty {
            Panel(tx("Banned")) {
                ForEach(ch.bans ?? []) { b in
                    HStack(spacing: 14) {
                        Avatar(name: tx(b.name), hue: b.hue, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tx(b.name)).font(F(16)).foregroundColor(c.onSurface).lineLimit(1)
                            if !b.reason.isEmpty { Text(b.reason).font(F(12)).foregroundColor(c.onSurfaceVariant).lineLimit(1) }
                        }
                        Spacer()
                        if ch.can(.moderate) { MiniAction(title: tx("Unban")) { st.unban(ch.id, b.id) } }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 7)
                }
            }
        }
    }

    @ViewBuilder func journal(_ ch: Chat) -> some View {
        let acts = Array((ch.adminLog ?? []).prefix(6))
        if !acts.isEmpty {
            Panel(tx("Action log")) {
                ForEach(acts) { a in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.text).font(F(14)).foregroundColor(c.onSurface).fixedSize(horizontal: false, vertical: true)
                        Text(a.actor + " · " + a.date.formatted(date: .abbreviated, time: .shortened))
                            .font(F(12))
                            .foregroundColor(c.onSurfaceVariant)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if ch.can(.info) {
                    LinkRow(icon: .info, title: tx("The whole log"), sub: "\((ch.adminLog ?? []).count)") { st.push(.adminLog(ch.id)) }
                }
            }
        }
    }

    func page(_ ch: Chat) -> some View {
        let editable = ch.can(.info)
        return ArzetPage(tx("Moderation")) {
            Panel(ch.kind == .channel ? tx("Channel") : tx("Group")) {
                HStack(spacing: 14) {
                    IconView(ic: .shield, size: 24, color: c.onPrimaryContainer)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(c.primaryContainer))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ch.title).font(F(16, .semibold)).foregroundColor(c.onSurface).lineLimit(1)
                        Text(tx("You are") + ": " + ch.myRole.title).font(F(13)).foregroundColor(c.onSurfaceVariant)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            moderators(ch)
            restrictions(ch)
                .opacity(editable ? 1 : 0.55)
                .allowsHitTesting(editable)
            words(ch)
                .opacity(editable ? 1 : 0.55)
                .allowsHitTesting(editable)
            warnings(ch)
                .opacity(editable ? 1 : 0.55)
                .allowsHitTesting(editable)
            cleanup(ch)
            banned(ch)
            journal(ch)
            M3Button(title: tx("Reports and the queue"), icon: .info, style: .tonal, full: true) { st.push(.modQueue(ch.id)) }
                .padding(.horizontal, 20)
            if !editable {
                NoteText(text: tx("Only admins can change permissions"))
            }
        }
        .sheet(isPresented: $confirmPurge) {
            ConfirmSheet(
                title: tx("Cleanup") + ": " + (purge?.title ?? ""),
                message: tx("The messages are deleted from this chat for good."),
                confirm: tx("Delete"),
                destructive: true,
                onConfirm: {
                    confirmPurge = false
                    if let p = purge { _ = st.purge(cid, p) }
                    purge = nil
                },
                onCancel: {
                    confirmPurge = false
                    purge = nil
                }
            )
        }
    }
}
