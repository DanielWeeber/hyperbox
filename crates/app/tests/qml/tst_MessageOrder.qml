import QtQuick
import QtQuick.Layouts
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. Settings › Appearance, Message order: with "Newest first" the
// thread opens at its top with the newest message there, the older ones and the fold below it.
// A fold's steps show the next older messages in the fold's place, new mail does not move the
// reader, and your own message on its way is above the messages older than it.
Item {
    id: test
    readonly property bool busy: driver.busy
    width: 1000
    height: 800
    TestEvent { id: input }
    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }

    function thread(count) {
        return Array.from({ length: count }, (_, i) => ({
            id: 1 + i, from: "Person " + i % 4, sender: { name: "Person " + i % 4, email: "p" + i % 4 + "@example.com" },
            images_from: "", to_line: "to you", date: 1794000000 + i * 3600, size: 0, snippet: "Message " + (i + 1),
            body: [{ kind: "text", level: 0, text: "Message " + (i + 1), fold: 0 }], html: false, plain: false,
            remote_content: false, attachments: [], unread: false, starred: false, loading: false }))
    }
    function open(id, messages) {
        reading.threadId = id
        reading.observe(id, messages)
        stack.messages = messages
        pane.follow()
    }
    function find(item, match) {
        if (!item) return null
        if (match(item)) return item
        for (const child of item.children) {
            const found = find(child, match)
            if (found) return found
        }
        return null
    }
    function fold() { return find(stack, i => i.foldIndex !== undefined && i.visible && i.count > 0 && i.opacity === 1) }
    function topOf(item) { return item.mapToItem(pane.flickable, 0, 0).y }
    // The ids of the cards and rows, from the top of the page.
    function shown() { return Array.from(stack.liveCards).sort((a, b) => topOf(a) - topOf(b)).map(c => c.messageId) }
    function falling(ids) { return ids.every((id, i) => i === 0 || id < ids[i - 1]) }
    function settled() { return stack.firstCard === 0 && stack.lastCard === stack.items.length }
    function atTop() { return Math.abs(pane.flickable.contentY - pane.flickable.originY) < 0.5 }

    ReaderState { id: reading }
    ReaderPane {
        id: pane
        width: test.width
        height: test.height
        topItem: y => stack.itemAt(y)
        anchor: stack.newestCard
        MessageStack {
            id: stack
            Layout.fillWidth: true
            newestFirst: true
            history: reading
            openMessages: reading.current?.open ?? ({})
            flickable: pane.flickable
            onUnfolded: fold => pane.hold(fold)
        }
    }

    property var messages: []
    property int folded: 0
    property real foldTop: 0
    property real newestTop: 0
    StepDriver {
        id: driver
        steps: [
            { what: "a long thread opens", then: () => { test.messages = test.thread(40); test.open(1, test.messages) } },
            { what: "its cards are there", until: () => test.settled() && test.fold() !== null, then: () => {
                  const ids = test.shown()
                  check(ids[0] === 40 && ids[ids.length - 1] === 1, "the newest at the top, the oldest at the end, got " + ids)
                  check(test.falling(ids), "newest to oldest, got " + ids)
                  check(stack.newestCard?.messageId === 40 && stack.newestItem.messageId === 40, "the newest card is message 40")
                  check(test.atTop(), "the thread opens at its top")
                  test.folded = test.fold().count
                  test.foldTop = test.topOf(test.fold())
                  test.fold().unfold()
              } },
            { what: "a step shows the next older messages", until: () => test.fold() !== null && test.fold().count === test.folded - 10, then: () => {
                  const ids = test.shown()
                  const rows = Array.from(stack.liveCards).filter(c => c.unfoldedRow).sort((a, b) => test.topOf(a) - test.topOf(b))
                  check(test.falling(ids), "newest to oldest after a step, got " + ids)
                  check(rows.length === 10 && Math.abs(test.topOf(rows[0]) - test.foldTop) < 1, "the rows take the fold's place at "
                        + test.foldTop + ", got " + rows.length + " at " + test.topOf(rows[0]))
                  check(test.topOf(test.fold()) > test.topOf(rows[9]), "the fold is below its rows")
                  const above = rows[9].messageId
                  const below = ids[ids.indexOf(above) + 1]
                  check(above - below === test.fold().count + 1, "the fold stands between " + above + " and " + below)
                  test.fold().unfoldAll()
              } },
            { what: "Show all empties the fold", until: () => test.fold() === null && stack.liveCards.size === 40, then: () => {
                  check(test.shown().join() === Array.from({ length: 40 }, (_, i) => 40 - i).join(), "every message, newest first, got " + test.shown())
              } },
            { what: "new mail comes in", then: () => {
                  pane.stay()
                  test.newestTop = test.topOf(stack.newestCard)
                  test.messages = test.thread(41)
                  reading.observe(1, test.messages)
                  stack.messages = test.messages
              } },
            { what: "it is at the top, and the reader did not move", until: () => stack.newestCard?.messageId === 41, then: () => {
                  check(test.shown()[0] === 41, "message 41 is at the top, got " + test.shown())
                  const read = Array.from(stack.liveCards).find(c => c.messageId === 40)
                  check(Math.abs(test.topOf(read) - test.newestTop) < 1, "message 40 stays at " + test.newestTop + ", got " + test.topOf(read))
              } },
            { what: "the other order", then: () => { stack.newestFirst = false; pane.follow() } },
            { what: "the oldest is at the top again", until: () => test.settled() && stack.liveCards.size === 41, then: () => {
                  const ids = test.shown()
                  check(ids[0] === 1 && ids[ids.length - 1] === 41 && test.falling(ids.slice().reverse()), "oldest to newest, got " + ids)
                  check(stack.newestCard?.messageId === 41 && !test.atTop(), "the reader shows the newest at the end")
                  stack.newestFirst = true
              } },
            { what: "two messages of yours on their way", then: () => {
                  test.open(2, test.thread(2))
                  // They left before and after message 2.
                  const dates = stack.messages.map(m => m.date * 1000)
                  const own = [{ kind: "outgoing", key: "o5", messageId: -6, at: dates[1] + 1000 },
                               { kind: "outgoing", key: "o4", messageId: -5, at: dates[0] + 1000 }]
                  stack.outgoing = own
                  const keys = stack.items.map(item => item.key).join()
                  check(keys === "o5,m2,o4,m1", "each above the messages older than it, got " + keys)
                  check(stack.newestItem.key === "o5", "yours is the newest item")
                  stack.outgoing = []
              } },
        ]
    }
}
