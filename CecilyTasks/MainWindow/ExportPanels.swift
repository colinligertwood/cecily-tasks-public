import AppKit
import CecilyKit
import SwiftUI
import TasksCore
import UniformTypeIdentifiers

/// The save panel for a backup or a Markdown export, in the window it was asked for in.
private struct ExportSavePanels: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var path

    func body(content: Content) -> some View {
        content
            .fileExporter(isPresented: isExportingAll, document: folder, contentType: .folder, defaultFilename: folder?.url.lastPathComponent) { _ in
                model.exporting = nil
            }
            .fileExporter(isPresented: isExportingMarkdown, document: markdown, contentType: MarkdownFile.type, defaultFilename: markdown?.name) {
                _ in
                model.exporting = nil
            }
    }

    private var shows: Bool { model.showsItemSheets(in: path) }

    private var folder: ExportFolder? {
        if shows, case .all(let url) = model.exporting { ExportFolder(url: url) } else { nil }
    }

    private var markdown: MarkdownFile? {
        if shows, case .markdown(let name, let text) = model.exporting { MarkdownFile(name: name, text: text) } else { nil }
    }

    private var isExportingAll: Binding<Bool> {
        Binding(get: { folder != nil }, set: { if !$0, folder != nil { model.exporting = nil } })
    }

    private var isExportingMarkdown: Binding<Bool> {
        Binding(get: { markdown != nil }, set: { if !$0, markdown != nil { model.exporting = nil } })
    }
}

/// The panel to choose a backup to restore, asking before it replaces everything, and what came
/// of a restore or a backup.
private struct ExportPanels: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content
            .fileImporter(isPresented: $model.isChoosingRestore, allowedContentTypes: [.folder]) { result in
                if case .success(let folder) = result { model.chooseRestore(from: folder) }
            }
            .alert("Replace Everything with the Backup?", isPresented: isConfirmingRestore, presenting: model.pendingRestore) { _ in
                Button(SheetWords.dont("Replace Everything"), role: .cancel) { model.cancelRestore() }
                Button("Replace Everything", role: .destructive) { model.confirmRestore() }
            } message: { pending in
                Text(Self.replacing(pending, syncs: model.cloudSync.isOn))
            }
            .alert("Restored", isPresented: isShowingRestored, presenting: model.restored) { result in
                Button("Show Backup in Finder") { NSWorkspace.shared.activateFileViewerSelecting([result.before]) }
                Button("OK") { model.restored = nil }
            } message: { result in
                Text(
                    (result.items == 1 ? "1 item is back." : "\(result.items) items are back.")
                        + " What was here before is in the backup “\(result.before.lastPathComponent)”.")
            }
            .alert(model.exportProblem?.title ?? "", isPresented: isShowingProblem) {
                Button("OK") { model.exportProblem = nil }
            } message: {
                Text(model.exportProblem?.message ?? "")
            }
    }

    /// What Restore will do: "Your 214 items, 6 areas, and 9 contexts will be replaced by the
    /// backup's 198 items, …"
    static func replacing(_ pending: PendingRestore, syncs: Bool) -> String {
        let made = pending.made.formatted(date: .abbreviated, time: .shortened)
        let sync = syncs ? " The change goes to your other devices through iCloud." : ""
        return "Your \(pending.current.description) will be replaced by the backup's \(pending.backup.description), from \(made). "
            + "What's here now is backed up first, so it can be restored again.\(sync)"
    }

    private var isConfirmingRestore: Binding<Bool> {
        Binding(get: { model.pendingRestore != nil }, set: { if !$0, model.pendingRestore != nil { model.cancelRestore() } })
    }

    private var isShowingRestored: Binding<Bool> {
        Binding(get: { model.restored != nil }, set: { if !$0 { model.restored = nil } })
    }

    private var isShowingProblem: Binding<Bool> {
        Binding(get: { model.exportProblem != nil }, set: { if !$0 { model.exportProblem = nil } })
    }
}

extension View {
    /// Restoring, and what came of a restore or a backup: the main window's.
    func exportPanels() -> some View {
        modifier(ExportPanels())
    }

    /// The save panel for a backup or a Markdown export, in the window it was asked for in.
    func exportSavePanels() -> some View {
        modifier(ExportSavePanels())
    }
}

/// A backup's folder, as written to the temporary folder, for the save panel.
nonisolated struct ExportFolder: FileDocument {
    static let readableContentTypes: [UTType] = [.folder]
    let url: URL

    init(url: URL) {
        self.url = url
    }

    init(configuration: ReadConfiguration) throws {
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: url)
    }
}

/// A Markdown file, for the save panel.
nonisolated struct MarkdownFile: FileDocument {
    static let type = UTType("net.daringfireball.markdown") ?? .plainText
    static let readableContentTypes: [UTType] = [type]
    let name: String
    let text: String

    init(name: String, text: String) {
        self.name = name.isEmpty ? "Untitled" : name
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        name = configuration.file.filename ?? "Untitled"
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
