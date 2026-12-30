import AppKit
import CecilyKit
import SwiftUI
import TasksCore

/// A colour behind a page or part of one, filling an `NSBox` as a tile's card is filled, so it
/// draws as the tiles and a table's background do: in dark mode the lane's grey is darker than a
/// view filled with it. `lane` is the grey behind a board, and `strip` a tile's white, behind the
/// strip of letters or headings at the top of a page.
struct BoxBackground: NSViewRepresentable {
    let color: NSColor

    static let lane = BoxBackground(color: ItemRowView.lane)
    static let strip = BoxBackground(color: ItemRowView.card)

    func makeNSView(context: NSViewRepresentableContext<Self>) -> NSBox {
        let box = NSBox()
        box.boxType = .custom
        updateNSView(box, context: context)
        return box
    }

    func updateNSView(_ box: NSBox, context: NSViewRepresentableContext<Self>) {
        box.borderWidth = 0
        if box.fillColor != color { box.fillColor = color }
    }
}
