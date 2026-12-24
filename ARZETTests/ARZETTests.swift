//
//  ARZETTests.swift
//  ARZETTests
//

import Testing
@testable import ARZET

struct ARZETTests {

    @MainActor @Test func chatFollowsNewMessagesWithoutInterruptingHistory() {
        #expect(ChatScroll.followsAppend(previous: 4, count: 5, mine: true, atEnd: false, searching: false))
        #expect(ChatScroll.followsAppend(previous: 4, count: 5, mine: false, atEnd: true, searching: false))
        #expect(!ChatScroll.followsAppend(previous: 4, count: 5, mine: false, atEnd: false, searching: false))
        #expect(!ChatScroll.followsAppend(previous: 4, count: 5, mine: false, atEnd: true, searching: true))
        #expect(!ChatScroll.followsAppend(previous: 4, count: 3, mine: true, atEnd: false, searching: false))
    }

    @MainActor @Test func lockedNotesOnlyMatchByTitle() {
        var note = Note(title: "Планы", body: "Поездка", tone: 0, date: "", tags: ["лето"], items: [CheckItem(text: "Билет")])
        for term in ["поездка", "лето", "билет"] {
            #expect(note.matchesSearch(term))
        }
        note.locked = true
        #expect(note.matchesSearch("планы"))
        for term in ["поездка", "лето", "билет"] {
            #expect(!note.matchesSearch(term))
        }
    }

}
