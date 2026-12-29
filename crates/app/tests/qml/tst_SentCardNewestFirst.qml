import QtCore
import QtQuick
import QtTest
import Hyperbox
import Hyperbox.Ui
import "../../../ui/tests/support"

// Run by crates/app/tests/qml.rs. Settings › Appearance, Message order "Newest first": your reply's
// card joins the thread above the message it answers, and a reader at the top of the thread shows
// it there, both from the pill (Undo send on) and straight from the reply box (Undo send off). The
// reader's anchor stays the newest message of the thread.
Item {
    id: test
    readonly property bool busy: driver.busy
    readonly property int timeout: 60000

    readonly property var compose: shell.compose
    readonly property var sends: compose.sends
    readonly property var stack: shell.messageStack
    readonly property var pane: shell.readerPane
    readonly property var reply: compose.replyEditor
    readonly property string subject: "Flight change for Friday"
    property Item newest: null

    function check(ok, what) { if (!ok) console.error("FAIL: " + what) }
    TestEvent { id: events }
    function key(k, modifiers) { events.keyClick(k, modifiers ?? Qt.NoModifier, -1) }
    function type(text) { for (const c of text) events.keyClickChar(c, Qt.NoModifier, -1) }
    function topOf(item) { return item.mapToItem(pane.flickable, 0, 0).y }
    function atRest(sent) {
        return sends.records.length === sent && sends.records.every(r => r.shown === "delivered") && compose.stage.idle
            && stack.outgoingCards.length === sent && stack.outgoingCards.every(c => c.visible && c.pageReady)
    }
    // The cards of the replies are above the message they answer, the last one at the top, in view.
    function placed(sent, what) {
        const cards = stack.outgoingCards.slice().sort((a, b) => topOf(a) - topOf(b))
        check(cards.every((c, i) => i === 0 || c.outbox < cards[i - 1].outbox), what + ": the last reply is the first card")
        check(cards.every(c => topOf(c) < topOf(test.newest)), what + ": above the message it answers")
        check(pane.flickable.atYBeginning, what + ": the reader is at the top, got " + pane.flickable.contentY)
        check(topOf(cards[0]) >= 0 && topOf(cards[0]) < pane.flickable.height, what + ": its card is in view, got " + topOf(cards[0]))
        check(stack.newestItem.kind === "outgoing" && stack.newestItem.messageId === cards[0].messageId, what + ": it is the newest item")
        check(pane.anchor === test.newest && stack.newestCard === test.newest, what + ": the anchor is the newest message of the thread")
    }

    Settings { id: composeFile; location: AppInfo.settingsFile; category: "compose" }
    Item {
        width: 1280
        height: 800
        AppShell { id: shell; anchors.fill: parent; newestFirst: true }
    }

    StepDriver {
        id: driver
        timeout: 15000
        steps: [
            { what: "the demo thread opens at its top",
              until: () => shell.thread?.subject === test.subject && shell.messages.length === 3 && stack.newestCard?.pageReady && pane.anchor === stack.newestCard,
              then: () => {
                  test.newest = stack.newestCard
                  check(test.newest.messageId === shell.messages[2].id && stack.items[0].messageId === test.newest.messageId, "the newest message is first")
                  check(pane.flickable.atYBeginning, "the reader is at the top")
                  composeFile.setValue("undoSend", 5)
                  key(Qt.Key_R)
              } },
            { what: "R opens the box", until: () => compose.replying && reply.editor.activeFocus,
              then: () => {
                  check(compose.replyMessage === test.newest.messageId, "R answers the newest message")
                  type("Booked the car for 9.")
                  key(Qt.Key_Return, Qt.ControlModifier)
              } },
            { what: "it leaves from the pill", until: () => test.atRest(1),
              then: () => {
                  test.placed(1, "with Undo send")
                  composeFile.setValue("undoSend", 0)
                  compose.answer("reply", test.newest.messageId)
              } },
            { what: "the box opens again", until: () => compose.replying && reply.editor.activeFocus,
              then: () => {
                  pane.flickable.contentY = pane.flickable.originY
                  type("And the hotel.")
                  key(Qt.Key_Return, Qt.ControlModifier)
              } },
            { what: "it rises from the box", until: () => test.atRest(2),
              then: () => test.placed(2, "with no Undo send") }
        ]
    }
}
