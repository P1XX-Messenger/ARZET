import SwiftUI
import UIKit
import Foundation

// MARK: - links: one way in for every address of the app

/// What an address of the app asks for: a theme to look at, a chat to join, a profile to open.
enum LinkRoute {
    case theme(ThemePack)
    case join(code: String, name: String?, hue: Double?, kind: Kind?)
    case profile(String)
}

/// Reads the addresses the app hands out and the ones it accepts back: its own scheme, the addresses of the web that
/// stand for the same thing, a bare username and a code of an invite. Every way in — a scanned code, a pasted link, a
/// link inside a message, an address that opened the app — goes through here, so all of them behave the same way.
enum LinkParser {
    static let hosts = ["arzet.app", "www.arzet.app", "arzet.link", "www.arzet.link"]

    static func route(_ raw: String) -> LinkRoute? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let t = ThemePack.parse(text) { return .theme(t) }
        let low = text.lowercased()
        let own = low.hasPrefix("arzet://") || low.hasPrefix("p1xx://")
        let web = hosts.contains { low.hasPrefix("https://" + $0) || low.hasPrefix("http://" + $0) }
        if own || web {
            guard let c = URLComponents(string: text) else { return nil }
            var parts: [String] = []
            if own, let h = c.host, !h.isEmpty { parts.append(h.lowercased()) }
            for p in c.path.split(separator: "/") where !p.isEmpty { parts.append(String(p)) }
            guard let first = parts.first else { return nil }
            let items = c.queryItems ?? []
            func q(_ n: String) -> String? { items.first { $0.name == n }?.value }
            if first == "join", parts.count >= 2 {
                return .join(code: parts[1],
                             name: q("n"),
                             hue: Double(q("h") ?? ""),
                             kind: q("k").flatMap { Kind(rawValue: $0) })
            }
            if (first == "u" || first == "user"), parts.count >= 2 { return .profile(parts[1]) }
            if first.hasPrefix("@") { return .profile(String(first.dropFirst())) }
            if web, parts.count == 1 { return .profile(first) }
        }
        if let u = QR.parse(text) { return .profile(u) }
        return nil
    }
}

/// An address that opened the app before it was ready to act on it. The window is not up yet when the system hands the
/// address over, so it waits here and is taken by the first screen that can show the result.
final class PendingLink: ObservableObject {
    static let shared = PendingLink()
    @Published var url: String? = nil
    func take() -> String? {
        let u = url
        url = nil
        return u
    }
}

extension AppState {
    /// The address of one invite link: the code, and the chat it belongs to, so a link that arrives on another phone
    /// can make that chat there and put the person in it. Nothing personal is carried: the name, the colour and the
    /// kind of the chat are what its own profile shows anyway.
    func inviteLink(_ ch: Chat, _ inv: Invite) -> String {
        var c = URLComponents()
        c.scheme = "arzet"
        c.host = "join"
        c.path = "/" + inv.code
        c.queryItems = [
            URLQueryItem(name: "n", value: ch.name),
            URLQueryItem(name: "h", value: String(Int(ch.hue))),
            URLQueryItem(name: "k", value: ch.kind.rawValue)
        ]
        return c.string ?? inv.link
    }

    /// Opens whatever an address of the app asks for. Returns false for an address that is not the app's own, so the
    /// browser can have it.
    @discardableResult
    func openLink(_ raw: String) -> Bool {
        guard let r = LinkParser.route(raw) else { return false }
        switch r {
        case .theme(let p):
            if themeOffer == nil { withAnimation(Anim.sheet) { themeOffer = p } }
            return true
        case .join(let code, let name, let hue, let kind):
            return joinByCode(code, name: name, hue: hue, kind: kind ?? .group)
        case .profile(let u):
            openProfile(u)
            return true
        }
    }

    /// The page of a person by username: the chat with them when there is one, the profile of the chat when it is a
    /// group or a channel, and a new conversation when the name is not known yet.
    func openProfile(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "@", with: "")
            .lowercased()
        guard !clean.isEmpty else { return }
        if clean == username.lowercased() {
            toast("This is your own profile")
            push(.myProfile)
            return
        }
        if let ch = chats.first(where: { $0.handle.lowercased() == "@" + clean }) {
            if ch.kind == .direct { openChat(ch.id) } else { openInfo(ch.id) }
            return
        }
        if let ch = chats.first(where: { $0.kind == .direct && $0.name.lowercased() == clean }) {
            openChat(ch.id)
            return
        }
        var hue = 0
        for s in clean.unicodeScalars { hue = (hue &* 31 &+ Int(s.value)) % 360 }
        let name = clean.prefix(1).uppercased() + String(clean.dropFirst())
        let ch = Chat(name: name, kind: .direct, hue: Double(hue), about: "", handle: "@" + clean, members: 2)
        withAnimation(Anim.soft) { chats.insert(ch, at: 0) }
        toast("Profile found")
        openInfo(ch.id)
    }
}

// MARK: - people, private chats and groups

extension AppState {
    /// Everyone the app already knows by name: the people of the private chats, the members of the groups and channels
    /// and the handful of people the app comes with. A person appears once, whatever brought them in.
    var directory: [Member] {
        var seen: Set<String> = []
        var out: [Member] = []
        func add(_ m: Member) {
            guard m.id != Identity.id, seen.insert(m.id).inserted else { return }
            out.append(m)
        }
        for ch in chats {
            if ch.kind == .direct {
                add(Member(id: "user:" + ch.name.lowercased(), name: ch.name, hue: ch.hue))
            } else {
                for m in roster(ch) { add(m) }
            }
        }
        for p in AppState.people {
            add(Member(id: "user:" + p.0.lowercased(), name: p.0, hue: p.1))
        }
        return out
    }

    func directChat(with m: Member) -> Chat? {
        chats.first { $0.kind == .direct && $0.name.caseInsensitiveCompare(m.name) == .orderedSame }
    }

    /// One person and one conversation with them: the chat that already exists is opened, and a name that is not known
    /// yet gets a conversation of its own. The conversation is the same one every time, so two taps on the same person
    /// never make two chats.
    @discardableResult
    func startDirect(_ raw: String, hue: Double? = nil, handle: String? = nil) -> UUID? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let slug = name.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
        let h = handle ?? ("@" + (slug.isEmpty ? "user" + String(Int.random(in: 1000...9999)) : slug))
        if let ch = chats.first(where: {
            $0.kind == .direct && ($0.handle.caseInsensitiveCompare(h) == .orderedSame || $0.name.caseInsensitiveCompare(name) == .orderedSame)
        }) {
            withAnimation(Anim.sheet) { newSheet = false }
            DispatchQueue.main.async { self.showChat(ch.id) }
            return ch.id
        }
        var derived = hue
        if derived == nil {
            var x = 0
            for s in name.unicodeScalars { x = (x &* 31 &+ Int(s.value)) % 360 }
            derived = Double(x)
        }
        let ch = Chat(name: name, kind: .direct, hue: derived ?? 200, about: "", handle: h, members: 2)
        withAnimation(Anim.soft) {
            chats.insert(ch, at: 0)
            newSheet = false
        }
        DispatchQueue.main.async { self.showChat(ch.id) }
        return ch.id
    }

    /// A group or a channel of one's own: the account is its owner, the people picked are its first members, and the
    /// permissions are the usual ones of its kind. A public username is made from the name and kept unique.
    @discardableResult
    func createGroup(_ raw: String, kind: Kind, members chosen: [Member] = []) -> UUID? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        var slug = name.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
        if slug.isEmpty { slug = String(Int.random(in: 100000...999999)) }
        var handle = "@" + slug
        if handle.count < 6 { handle += String(Int.random(in: 100...999)) }
        let root = handle
        var n = 1
        while chats.contains(where: { $0.handle.lowercased() == handle.lowercased() }) {
            n += 1
            handle = root + String(n)
        }
        var ch = Chat(name: name, kind: kind, hue: Double.random(in: 0..<360),
                      about: tx("Created by you"), handle: handle, members: 1 + chosen.count, owner: true)
        ch.roster = [Member(id: Identity.id, name: "", hue: 0, role: .owner, joined: Date())]
        for m in chosen {
            ch.roster?.append(Member(id: m.id, name: m.name, hue: m.hue, role: .member, joined: Date()))
        }
        ch.rights = Rights.standard(kind)
        ch.adminLog = [AdminAct(actor: self.name.isEmpty ? tx("You") : self.name, text: tx("Chat created"))]
        withAnimation(Anim.soft) {
            chats.insert(ch, at: 0)
            newSheet = false
        }
        DispatchQueue.main.async { self.showChat(ch.id) }
        return ch.id
    }

    /// Lets a member in who came by an invite link that asks for the confirmation of the team. The role they are
    /// given is the plain one of the chat; the count of the chat does not change, since they were already in it.
    func approveMember(_ cid: UUID, _ uid: String) {
        guard let i = idx(cid), chats[i].can(.moderate) else {
            toast("Not allowed")
            return
        }
        materialize(i)
        guard let k = chats[i].roster?.firstIndex(where: { $0.id == uid }) else { return }
        let who = memberName(chats[i].roster?[k] ?? Member(id: uid, name: "", hue: 0))
        withAnimation(Anim.soft) {
            chats[i].roster?[k].pending = false
            chats[i].roster?[k].role = .member
        }
        logAct(cid, tx("Member approved") + ": " + who)
        toast("Member approved")
    }

    /// The people of a chat who asked to be let in and are waiting for the team to decide.
    func pendingMembers(_ ch: Chat) -> [Member] {
        roster(ch).filter { $0.pending }
    }

    /// Adds people to a group as its members. Every one of them is added once, and the count of the chat follows the
    /// list rather than a number typed by hand.
    @discardableResult
    func addMembers(_ cid: UUID, _ list: [Member]) -> Int {
        guard let i = idx(cid), chats[i].kind != .direct, chats[i].can(.invite) else {
            toast("Not allowed")
            return 0
        }
        materialize(i)
        let have = Set((chats[i].roster ?? []).map { $0.id })
        let fresh = list.filter { $0.id != Identity.id && !have.contains($0.id) && !chats[i].isBanned($0.id) }
        guard !fresh.isEmpty else {
            toast("Everyone is already here")
            return 0
        }
        withAnimation(Anim.soft) {
            for m in fresh {
                chats[i].roster?.append(Member(id: m.id, name: m.name, hue: m.hue, role: .member, joined: Date()))
            }
            chats[i].members = max(chats[i].members, chats[i].roster?.count ?? 0)
        }
        let names = fresh.map { tx($0.name) }.joined(separator: ", ")
        logAct(cid, tx("Members added") + ": " + names)
        toast(fresh.count == 1 ? "Member added" : "Members added")
        return fresh.count
    }
}

/// The people of the app to add to a group: the ones already known, and a name typed by hand for somebody who is not
/// in the list yet. The chosen ones are added together, with one line in the journal for the whole batch.
struct AddMembersSheet: View {
    let cid: UUID
    @EnvironmentObject var st: AppState
    @Environment(\.m3) var c
    @Environment(\.dismiss) var dismiss
    @State var q = ""
    @State var picked: Set<String> = []
    @State var manual = ""

    var chat: Chat? { st.chats.first { $0.id == cid } }

    var list: [Member] {
        guard let ch = chat else { return [] }
        let have = Set(st.roster(ch).map { $0.id })
        let pool = st.directory.filter { !have.contains($0.id) && !st.isBlocked($0.id) && !ch.isBanned($0.id) }
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return pool }
        return pool.filter { $0.name.localizedCaseInsensitiveContains(t) }
    }

    var typed: Member? {
        let n = manual.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "@", with: "")
        guard !n.isEmpty else { return nil }
        let id = "user:" + n.lowercased()
        guard !st.roster(chat ?? Chat(name: "", kind: .group, hue: 0)).contains(where: { $0.id == id }) else { return nil }
        return Member(id: id, name: n, hue: Double(abs(n.hashValue % 360)), role: .member)
    }

    func add() {
        var people = st.directory.filter { picked.contains($0.id) }
        if let m = typed { people.append(m) }
        let n = st.addMembers(cid, people)
        if n > 0 { dismiss() }
    }

    var body: some View {
        SheetFrame(tx("Add members")) {
            SearchBar(text: $q, hint: tx("Search people"))
            M3Field(label: tx("Or type a name or @username"), text: $manual, icon: .at, raw: true)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    if let m = typed {
                        HStack(spacing: 12) {
                            Avatar(name: m.name, hue: m.hue, size: 38)
                            Text(m.name).font(F(16)).foregroundColor(c.onSurface).lineLimit(1)
                            Spacer()
                            IconView(ic: .plus, size: 18, color: c.primary)
                        }
                        .padding(.horizontal, 4)
                        .frame(height: 52)
                    }
                    ForEach(list) { m in
                        HStack(spacing: 12) {
                            Avatar(name: m.name, hue: m.hue, size: 38)
                            Text(tx(m.name)).font(F(16)).foregroundColor(c.onSurface).lineLimit(1)
                            Spacer()
                            ZStack {
                                Circle().fill(picked.contains(m.id) ? c.primary : Color.clear).frame(width: 24, height: 24)
                                Circle().stroke(picked.contains(m.id) ? Color.clear : c.outline, lineWidth: 2).frame(width: 24, height: 24)
                                if picked.contains(m.id) { IconView(ic: .check, size: 15, color: c.onPrimary, w: 3) }
                            }
                        }
                        .padding(.horizontal, 4)
                        .frame(height: 52)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Haptic.select()
                            if picked.contains(m.id) { picked.remove(m.id) } else { picked.insert(m.id) }
                        }
                    }
                    if list.isEmpty && typed == nil {
                        NoteText(text: tx("Nothing found"))
                    }
                }
            }
            .frame(maxHeight: 300)
            M3Button(title: tx("Add"), icon: .plus, full: true, enabled: !picked.isEmpty || typed != nil) { add() }
            M3Button(title: tx("Cancel"), style: .outlined, full: true) { dismiss() }
        }
    }
}

// MARK: - music in a chat

/// A song sent into a conversation: what the bubble needs to draw it, and where it came from so a tap can play it
/// again from the library.
struct MusicShare: Codable, Equatable {
    var title: String
    var artist: String
    var dur: Double
    var hue: Double
    var trackID: String? = nil
}

extension AppState {
    /// Sends a song of the library into a chat. The message carries the song rather than its file, so the chat stays
    /// small and the song is played from the library it already has.
    func sendMusic(_ t: Track, to cid: UUID) {
        guard let i = idx(cid), chats[i].can(.write) else {
            toast("Not allowed")
            return
        }
        var m = Msg(text: "", mine: true, who: "You", whoHue: hue, time: stamp())
        m.music = MusicShare(title: t.title, artist: t.artist, dur: t.duration, hue: t.hue, trackID: t.id.uuidString)
        post(cid, m) { }
        toast("Song sent")
    }
}

/// A song inside a bubble: the cover, the name and the artist, and a tap that plays it from the library.
struct MusicCardView: View {
    @EnvironmentObject var st: AppState
    @Environment(\.m3) var c
    let s: MusicShare
    let fg: Color
    let sub: Color
    let mine: Bool

    func play() {
        guard let t = st.playable.first(where: { $0.id.uuidString == s.trackID || $0.title == s.title }) else {
            Haptic.error()
            st.toast("This song is not in the library")
            return
        }
        Haptic.tap()
        Player.shared.start(t)
        st.push(.player)
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(c.mono(s.hue))
                IconView(ic: .play, size: 18, color: c.onMono(s.hue), solid: true)
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.title).font(F(14, .semibold)).foregroundColor(fg).lineLimit(1)
                Text((s.artist.isEmpty ? tx("Unknown artist") : s.artist) + " · " + clock(s.dur))
                    .font(F(12)).foregroundColor(sub).lineLimit(1)
            }
            Spacer(minLength: 6)
            IconView(ic: .music, size: 15, color: sub)
        }
        .frame(width: 224)
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(c.primary.opacity(mine ? 0.16 : 0.1)))
        .contentShape(Rectangle())
        .onTapGesture { play() }
    }
}

/// The chats a song can be sent to: the conversations that take messages, searched by name.
struct ChatPickerSheet: View {
    @EnvironmentObject var st: AppState
    @Environment(\.m3) var c
    let title: String
    let onPick: (UUID) -> Void
    @State var q = ""

    var list: [Chat] {
        let base = st.activeChats.filter { $0.kind != .channel && st.lockMode($0) == .none }
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return base }
        return base.filter { $0.title.localizedCaseInsensitiveContains(t) }
    }

    var body: some View {
        SheetFrame(title) {
            SearchBar(text: $q, hint: tx("Search chats"))
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(list) { ch in
                        HStack(spacing: 12) {
                            Avatar(name: ch.title, hue: ch.hue, kind: ch.kind, size: 40)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ch.title).font(F(16)).foregroundColor(c.onSurface).lineLimit(1)
                                Text(subtitle(ch, st.onlineStatus)).font(F(12)).foregroundColor(c.onSurfaceVariant).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 4)
                        .frame(height: 54)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Haptic.select()
                            onPick(ch.id)
                        }
                    }
                    if list.isEmpty { NoteText(text: tx("Nothing found")) }
                }
            }
            .frame(maxHeight: 360)
        }
    }
}

/// How many people are picked for a group, in the words of the app.
func memberCountText(_ n: Int) -> String {
    n == 1 ? tx("1 member") : membersText(n)
}
