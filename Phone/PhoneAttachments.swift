import CecilyKit
import PDFKit
import PhotosUI
import QuickLook
import SwiftData
import SwiftUI
import TasksCore
import UniformTypeIdentifiers
import VisionKit

/// What an item's page is doing with its attachments: the picker or camera it's showing, and why
/// files weren't added.
@Observable
final class PhoneAttachmentState {
    enum Source {
        case camera, scan, photos, files
    }

    var source: Source?
    var photos: [PhotosPickerItem] = []
    var problem: String?

    /// A binding that's true while `source` is `shown`.
    func isShowing(_ shown: Source) -> Binding<Bool> {
        Binding(get: { self.source == shown }, set: { if !$0, self.source == shown { self.source = nil } })
    }
}

/// An item's attachments, oldest first, below its notes: each with its thumbnail, name and size,
/// opened in Quick Look with a tap and deleted with a swipe, and Add Attachment to take a photo,
/// scan a document, or choose photos or files. An item in the Trash shows its attachments, opened
/// but not changed, and none at all when it has none.
struct PhoneAttachments: View {
    let item: Item
    let state: PhoneAttachmentState
    @Environment(\.modelContext) private var context
    @Environment(PhoneUndo.self) private var undo

    var body: some View {
        let attachments = item.attachmentsInOrder
        let isLocked = item.isInTrash
        if !attachments.isEmpty || !isLocked {
            Section("Attachments") {
                ForEach(attachments) { attachment in
                    Button {
                        open(attachment, among: attachments)
                    } label: {
                        PhoneAttachmentRow(attachment: attachment)
                    }
                    .swipeActions {
                        if !isLocked {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                undo.delete([attachment], named: "Delete Attachment", saying: "Attachment deleted", in: context)
                            }
                        }
                    }
                }
                if !isLocked {
                    Menu {
                        ForEach(PhoneAttachmentState.Source.available, id: \.self) { source in
                            Button(source.title, systemImage: source.symbol) { state.source = source }
                        }
                    } label: {
                        Label("Add Attachment", systemImage: "plus")
                    }
                }
            }
        }
    }

    private func open(_ attachment: Attachment, among attachments: [Attachment]) {
        let files = attachments.compactMap { try? $0.writeFile(in: AttachmentFiles.shown) }
        guard let shown = try? attachment.writeFile(in: AttachmentFiles.shown) else { return }
        PhoneQuickLook.show(files, at: files.firstIndex(of: shown) ?? 0)
    }
}

/// An attachment's row: its thumbnail, a picture filling the square and a document's page fitted
/// in it, or its kind's symbol when it has none; its name; and its size.
private struct PhoneAttachmentRow: View {
    let attachment: Attachment
    @ScaledMetric private var side = 44.0

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
                .frame(width: side, height: side)
                .clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.filename)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(Color.primary)
                Text(attachment.sizeText)
                    .font(.role(.detail))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let data = attachment.thumbnail, let image = UIImage(data: data) {
            if attachment.isImage {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .overlay(Rectangle().stroke(.separator, lineWidth: 0.5))
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.fill.tertiary)
            }
        } else {
            Image(systemName: Self.symbol(for: attachment.type))
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.fill.tertiary)
        }
    }

    private static func symbol(for type: UTType) -> String {
        if type.conforms(to: .image) { return "photo" }
        if type.conforms(to: .movie) { return "film" }
        if type.conforms(to: .audio) { return "waveform" }
        if type.conforms(to: .pdf) { return "doc.richtext" }
        if type.conforms(to: .archive) { return "doc.zipper" }
        if type.conforms(to: .text) { return "doc.text" }
        return "doc"
    }
}

extension PhoneAttachmentState.Source {
    /// The ways this iPhone can add an attachment, in the order Add Attachment lists them.
    static var available: [Self] {
        (UIImagePickerController.isSourceTypeAvailable(.camera) ? [.camera] : [])
            + (VNDocumentCameraViewController.isSupported ? [.scan] : []) + [.photos, .files]
    }

    var title: String {
        switch self {
        case .camera: "Take Photo"
        case .scan: "Scan Document"
        case .photos: "Choose Photos"
        case .files: "Choose Files"
        }
    }

    var symbol: String {
        switch self {
        case .camera: "camera"
        case .scan: "doc.viewfinder"
        case .photos: "photo.on.rectangle"
        case .files: "folder"
        }
    }
}

/// The item page's camera, scanner and pickers for its attachments, shown from the
/// page rather than a row, so a row going off the screen doesn't close them. What they give is
/// added to the item as one step that can be undone.
struct PhoneAttachmentSheets: ViewModifier {
    let item: Item?
    @Bindable var state: PhoneAttachmentState
    @Environment(\.modelContext) private var context
    @Environment(PhoneUndo.self) private var undo

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: state.isShowing(.files), allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { add(urls) }
            }
            .photosPicker(
                isPresented: state.isShowing(.photos), selection: $state.photos, matching: .any(of: [.images, .videos]),
                photoLibrary: .shared()
            )
            .onChange(of: state.photos) { _, picked in
                guard !picked.isEmpty else { return }
                state.photos = []
                addPhotos(picked)
            }
            .fullScreenCover(isPresented: state.isShowing(.camera)) {
                PhoneCamera { image in
                    state.source = nil
                    guard let image else { return }
                    if let data = image.heicData() {
                        add(data, named: AttachedFile.name("Photo", at: .now, pathExtension: "heic"))
                    } else if let data = image.jpegData(compressionQuality: 0.9) {
                        add(data, named: AttachedFile.name("Photo", at: .now, pathExtension: "jpg"))
                    }
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: state.isShowing(.scan)) {
                PhoneScanner { pages in
                    state.source = nil
                    guard !pages.isEmpty, let data = Self.pdf(of: pages) else { return }
                    add(data, named: AttachedFile.name("Scan", at: .now, pathExtension: "pdf"))
                }
                .ignoresSafeArea()
            }
            .alert(
                "Not Added", isPresented: Binding(get: { state.problem != nil }, set: { if !$0 { state.problem = nil } }),
                presenting: state.problem
            ) { _ in
                Button("OK") {}
            } message: { problem in
                Text(problem)
            }
    }

    /// Adds the files at `urls`, then deletes the folders in `copies` they were copied to.
    private func add(_ urls: [URL], copies: [URL] = [], problems: [String] = []) {
        Task {
            let (files, unread) = await AttachedFile.read(urls)
            for folder in copies { try? FileManager.default.removeItem(at: folder) }
            if let item { undo.attach(files, to: item, in: context) }
            let problems = problems + unread
            if !problems.isEmpty { state.problem = problems.joined(separator: " ") }
        }
    }

    /// Adds `data` as a file named `name`, such as a photo just taken or a document scanned.
    private func add(_ data: Data, named name: String) {
        do {
            let url = try AttachmentFiles.write(data, named: name)
            add([url], copies: [url.deletingLastPathComponent()])
        } catch {
            state.problem = AttachedFile.message(for: error)
        }
    }

    /// Adds the photos and videos chosen, each as its own file.
    private func addPhotos(_ picked: [PhotosPickerItem]) {
        Task {
            var urls: [URL] = []
            var problems: [String] = []
            for photo in picked {
                do {
                    guard let file = try await photo.loadTransferable(type: PickedFile.self) else { throw CocoaError(.fileReadUnknown) }
                    urls.append(file.url)
                } catch {
                    problems.append(AttachedFile.message(for: error))
                }
            }
            add(urls, copies: urls.map { $0.deletingLastPathComponent() }, problems: problems)
        }
    }

    /// The pages as a PDF, one to a page.
    private static func pdf(of pages: [UIImage]) -> Data? {
        let document = PDFDocument()
        for page in pages {
            guard let pdfPage = PDFPage(image: page) else { continue }
            document.insert(pdfPage, at: document.pageCount)
        }
        return document.pageCount > 0 ? document.dataRepresentation() : nil
    }
}

extension View {
    /// The camera, scanner and pickers for `item`'s attachments.
    func attachmentSheets(for item: Item?, state: PhoneAttachmentState) -> some View {
        modifier(PhoneAttachmentSheets(item: item, state: state))
    }
}

/// A photo or video from the photo picker, copied as its own file.
private nonisolated struct PickedFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in try PickedFile(url: AttachmentFiles.copy(received.file)) }
        FileRepresentation(importedContentType: .movie) { received in try PickedFile(url: AttachmentFiles.copy(received.file)) }
    }
}

extension PhoneUndo {
    /// Adds `files` to `item`, saved in `context`, as one step that can be undone, saying so in
    /// the bar.
    func attach(_ files: [AttachedFile], to item: Item, in context: ModelContext) {
        guard !files.isEmpty, item.modelContext != nil, !item.isDeleted else { return }
        let added = files.map { item.attach($0) }
        try? context.save()
        UndoSteps.registerAdding(added, named: added.count == 1 ? "Add Attachment" : "Add Attachments", in: context, with: undoManager) {
            try? context.save()
        }
        show(added.count == 1 ? "Attachment added" : "\(added.count) attachments added")
    }

    /// Deletes `attachments`, saved in `context`, as one step named `name` that puts them back
    /// when it's undone, saying `message` in the bar when there is one.
    func delete(_ attachments: [Attachment], named name: String, saying message: String? = nil, in context: ModelContext) {
        guard UndoSteps.deleteAttachments(attachments, named: name, in: context, with: undoManager, save: { try? context.save() }) else { return }
        show(message)
    }
}

/// Quick Look over the attachments, shown and shared but not marked up, since what's shown is a
/// copy of each.
final class PhoneQuickLook: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
    private static var shown: PhoneQuickLook?
    private let files: [URL]

    private init(files: [URL]) {
        self.files = files
    }

    /// Shows `files` over everything on screen, starting at the one at `index`.
    static func show(_ files: [URL], at index: Int) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        guard !files.isEmpty, var top = scene?.keyWindow?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let quickLook = PhoneQuickLook(files: files)
        let controller = QLPreviewController()
        controller.dataSource = quickLook
        controller.delegate = quickLook
        controller.currentPreviewItemIndex = index
        shown = quickLook
        top.present(controller, animated: true)
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
        files.count
    }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
        files[index] as NSURL
    }

    func previewController(_ controller: QLPreviewController, editingModeFor previewItem: any QLPreviewItem) -> QLPreviewItemEditingMode {
        .disabled
    }

    func previewControllerDidDismiss(_ controller: QLPreviewController) {
        Self.shown = nil
    }
}
