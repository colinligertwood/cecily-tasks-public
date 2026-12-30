import Foundation
import SwiftData
import TasksCore
import UniformTypeIdentifiers

/// Why files couldn't be added to an item.
struct AttachmentProblem: Equatable {
    let itemID: UUID
    let message: String
}

extension AppModel {
    /// The attachment's file, written where Quick Look and other apps can open it.
    func fileURL(for attachment: Attachment) -> URL? {
        try? attachment.writeFile(in: AttachmentFiles.shown)
    }

    /// Adds the files at `urls` to `item`, each with its thumbnail, as one step that can be undone.
    /// A file that can't be added is left out, and why is said. Copies in `AttachmentFiles.incoming` are
    /// deleted once they're read.
    func attach(_ urls: [URL], to item: Item, problems: [String] = []) async {
        let (files, unread) = await AttachedFile.read(urls)
        for url in urls where AttachmentFiles.isIncoming(url) {
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
        let problems = problems + unread
        attachmentProblem = problems.isEmpty ? nil : AttachmentProblem(itemID: item.id, message: problems.joined(separator: " "))
        guard !files.isEmpty, item.modelContext != nil, !item.isDeleted else { return }
        let added = files.map { item.attach($0) }
        save()
        UndoSteps.registerAdding(added, named: added.count == 1 ? "Add Attachment" : "Add Attachments", in: context, with: undoManager) {
            [weak self] in self?.save()
        }
    }

    /// Adds what was dropped or pasted onto `item`: files, and pictures and documents from other
    /// apps.
    func attach(_ providers: [NSItemProvider], to item: Item) {
        Task {
            var urls: [URL] = []
            for provider in providers {
                if let url = await Self.incomingFile(provider) { urls.append(url) }
            }
            await attach(urls, to: item)
        }
    }

    /// Adds `data` to `item` as a file named `name`, such as a photo just taken or a page scanned.
    @discardableResult
    func attach(_ data: Data, named name: String, to item: Item) -> Task<Void, Never> {
        attach([PastedFile(name: name, data: data)], to: item)
    }

    /// Adds files pasted or dropped into the notes to `item`; one without its contents was too big.
    @discardableResult
    func attach(_ files: [PastedFile], to item: Item) -> Task<Void, Never> {
        var urls: [URL] = []
        var problems: [String] = []
        for file in files {
            guard let data = file.data else {
                problems.append(AttachedFile.message(for: AttachedFile.Problem.tooLarge(file.name)))
                continue
            }
            do {
                urls.append(try AttachmentFiles.write(data, named: file.name))
            } catch {
                problems.append(AttachedFile.message(for: error))
            }
        }
        return Task { await attach(urls, to: item, problems: problems) }
    }

    /// Deletes the attachment, as a step that can be undone.
    func delete(_ attachment: Attachment) {
        UndoSteps.deleteAttachments([attachment], named: "Delete Attachment", in: context, with: undoManager) { [weak self] in self?.save() }
    }

    /// Whether what's being dragged has something that can be added as an attachment: a file, or
    /// a picture or document, but not the app's own rows or text.
    nonisolated static func canAttach(_ providers: [NSItemProvider]) -> Bool {
        providers.contains { attachableType($0) != nil }
    }

    /// What a drop takes as attachments: files, and pictures and PDFs dragged without one.
    nonisolated static let droppedFileTypes: [UTType] = [.fileURL, .png, .jpeg, .tiff, .heic, .gif, .pdf]

    /// The type to read from `provider` to add it as a file: a file's location, or else the first
    /// of its types that's a file's contents. Text counts only when it comes with a file's name,
    /// and the app's own dragged rows never do.
    nonisolated static func attachableType(_ provider: NSItemProvider) -> UTType? {
        let types = provider.registeredContentTypes
        if types.contains(.tasksItems) { return nil }
        if types.contains(where: { $0.conforms(to: .fileURL) }) { return .fileURL }
        return types.first { type in
            type.conforms(to: .data) && !type.conforms(to: .url) && (!type.conforms(to: .text) || provider.suggestedName != nil)
        }
    }

    /// A copy of what `provider` holds, as a file in `AttachmentFiles.incoming`; nil when it can't be read.
    nonisolated private static func incomingFile(_ provider: NSItemProvider) async -> URL? {
        guard let type = attachableType(provider) else { return nil }
        if type == .fileURL {
            let url: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
            }
            guard let url else { return nil }
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            return try? AttachmentFiles.copy(url)
        }
        let suggested = provider.suggestedName
        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(for: type, openInPlace: false) { url, _, _ in
                continuation.resume(
                    returning: url.flatMap { try? AttachmentFiles.copy($0, named: AttachmentFiles.name(suggested, url: $0, type: type)) })
            }
        }
    }
}
