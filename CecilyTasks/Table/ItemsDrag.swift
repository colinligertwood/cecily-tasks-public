import AppKit
import CoreTransferable
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Rows being dragged: their items' IDs, in a type of the app's own, so only the app's lists take
/// them, as JSON.
nonisolated struct ItemsDrag: Codable, Sendable, Transferable {
    let ids: [UUID]

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .tasksItems, encoder: JSONEncoder(), decoder: JSONDecoder())
    }
}

extension ItemsDrag {
    /// Its type on a pasteboard.
    static let pasteboardType = NSPasteboard.PasteboardType(UTType.tasksItems.identifier)

    /// The rows dragged on `pasteboard`, from each of its items.
    static func read(from pasteboard: NSPasteboard) -> [ItemsDrag] {
        (pasteboard.pasteboardItems ?? []).compactMap { item in
            item.data(forType: pasteboardType).flatMap { try? JSONDecoder().decode(ItemsDrag.self, from: $0) }
        }
    }
}

/// How a place shows that rows dragged over it will land there: the accent colour filling it
/// faintly, and outlining it.
enum DropLook {
    static let fill = NSColor.controlAccentColor.withAlphaComponent(0.12)
    static let outline = NSColor.controlAccentColor
    static let outlineWidth: CGFloat = 2
}

extension UTType {
    /// Items dragged in Cecily Tasks, declared in its Info.plist.
    nonisolated static let tasksItems = UTType(exportedAs: "com.ligertwood.cecily.tasks.items")
}

extension View {
    /// Drops in the view move rows dragged within the app, and copy what's dragged in from
    /// elsewhere.
    @ViewBuilder func dropsMoveItems() -> some View {
        dropConfiguration { session in DropConfiguration(operation: session.localSession == nil ? .copy : .move) }
    }
}
