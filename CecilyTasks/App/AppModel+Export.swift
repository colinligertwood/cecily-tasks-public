import AppKit
import Foundation
import SwiftData
import TasksCore

/// What's being exported, while the save panel is open.
enum ExportRequest {
    /// Everything, as a folder.
    case all(URL)
    /// An item or a list, as a Markdown file.
    case markdown(name: String, text: String)
}

extension AppModel {
    /// The item Export as Markdown exports: the open item, or the one selected.
    var markdownItem: Item? {
        guard let id = openItem ?? (selection.count == 1 ? selection.first : nil) else { return nil }
        return try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
    }

    /// The list a page shows, if it's one that exports as Markdown.
    static func markdownBucket(_ page: Page) -> Bucket? {
        switch page {
        case .inbox: .inbox
        case .actions: .action
        case .waiting: .waiting
        case .someday: .someday
        case .reference: .reference
        case .overview, .agenda, .meetings, .journal, .trash: nil
        }
    }

    var canExportMarkdown: Bool { markdownItem != nil || Self.markdownBucket(page) != nil }

    /// Opens the save panel for the open or selected item as Markdown, or else the list showing.
    func exportMarkdown() {
        if let item = markdownItem {
            exportMarkdown(item)
        } else {
            exportMarkdown(list: page)
        }
    }

    /// Opens the save panel for a page's list as Markdown, with its open items in the area chosen.
    func exportMarkdown(list page: Page) {
        if let bucket = Self.markdownBucket(page) {
            let items = (try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.statusRaw == "open" }))) ?? []
            let shown = items.filter { $0.list == bucket && (area == nil || ($0.area ?? $0.project?.area)?.id == area) }
            let title = bucket.title
            exporting = .markdown(name: title, text: MarkdownExport.markdown(list: title, items: shown))
        }
    }

    func exportMarkdown(_ item: Item) {
        exporting = .markdown(name: item.title, text: MarkdownExport.markdown(for: item))
    }

    /// Writes everything to a folder in the temporary folder, in place of the last export there,
    /// and opens the save panel for it.
    func exportAll() {
        let exports = FileManager.default.temporaryDirectory.appending(path: "Export", directoryHint: .isDirectory)
        let folder = exports.appending(path: "Cecily Tasks backup \(LocalDate(.now, in: .current))", directoryHint: .isDirectory)
        do {
            try? FileManager.default.removeItem(at: exports)
            try FullExport.write(context, to: folder)
            exporting = .all(folder)
        } catch {
            exportProblem = ExportProblem("Couldn't Back Up", "Couldn't back up your tasks. \(error.localizedDescription)")
        }
    }

    /// Reads the backup in `folder` and asks before restoring it, with what it has and what the
    /// store has now.
    func chooseRestore(from folder: URL) {
        let isScoped = folder.startAccessingSecurityScopedResource()
        do {
            let contents = try FullExport.read(folder)
            pendingRestore = PendingRestore(
                folder: folder, isScoped: isScoped, made: contents.exportedAt, backup: FullExport.counts(in: contents),
                current: try FullExport.counts(in: context))
        } catch {
            if isScoped { folder.stopAccessingSecurityScopedResource() }
            exportProblem = ExportProblem("Couldn't Restore", error.localizedDescription)
        }
    }

    /// Puts down the backup chosen, without restoring it.
    func cancelRestore() {
        guard let pending = pendingRestore else { return }
        pendingRestore = nil
        if pending.isScoped { pending.folder.stopAccessingSecurityScopedResource() }
    }

    /// Backs up what's in the store to `Backups` beside it, then makes the store match the chosen
    /// backup (`FullExport.restore(from:into:)`). Nothing is replaced when the store can't be
    /// backed up first.
    func confirmRestore() {
        guard let pending = pendingRestore else { return }
        pendingRestore = nil
        defer { if pending.isScoped { pending.folder.stopAccessingSecurityScopedResource() } }
        let stamp =
            Date.now.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits)) + " at "
            + Date.now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)).replacing(":", with: ".")
        let before = Self.unused("Before Restore \(stamp)", in: backupsFolder)
        do {
            try FullExport.write(context, to: before)
        } catch {
            exportProblem = ExportProblem(
                "Couldn't Restore", "Couldn't back up your tasks first, so nothing was replaced. \(error.localizedDescription)")
            return
        }
        do {
            try context.asUpkeep { try FullExport.restore(from: pending.folder, into: context) }
            undoManager?.removeAllActions()
            refreshToday()
            refreshReview()
            updateNotifications()
            selection = []
            exportProblem = nil
            restored = RestoreResult(items: (try? context.fetchCount(FetchDescriptor<Item>())) ?? 0, before: before)
        } catch {
            context.rollback()
            exportProblem = ExportProblem("Couldn't Restore", error.localizedDescription)
        }
    }

    /// A folder in `folder` named `name`, or with a number after it when that's taken.
    static func unused(_ name: String, in folder: URL) -> URL {
        var candidate = folder.appending(path: name, directoryHint: .isDirectory)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path(percentEncoded: false)) {
            candidate = folder.appending(path: "\(name) \(number)", directoryHint: .isDirectory)
            number += 1
        }
        return candidate
    }

    /// Where the backups made before a restore are kept: beside the store.
    var backupsFolder: URL {
        let store = container.configurations.first?.url
        let folder = store.map { $0.path == "/dev/null" ? FileManager.default.temporaryDirectory : $0.deletingLastPathComponent() }
        return (folder ?? FileManager.default.temporaryDirectory).appending(path: "Backups", directoryHint: .isDirectory)
    }

    /// Copies an item's open subtasks to the clipboard as a Markdown checklist.
    func copyOpenSubtasks(of item: Item) {
        copy(MarkdownExport.openSubtasks(of: item))
    }

    /// Copies `items` to the clipboard as Markdown, under the name of the list showing.
    func copyMarkdown(_ items: [Item]) {
        copy(MarkdownExport.markdown(copying: items, from: page.rawValue))
    }

    /// Puts `text` on the clipboard.
    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// A backup chosen to restore: its folder, which is kept open to read until it's restored or put
/// down, when it was made, and what it and the store have.
struct PendingRestore {
    let folder: URL
    let isScoped: Bool
    let made: Date
    let backup: FullExport.Counts
    let current: FullExport.Counts
}

/// What a restore did: how many items there are now, and the backup of what was there before.
struct RestoreResult: Equatable {
    let items: Int
    let before: URL
}
