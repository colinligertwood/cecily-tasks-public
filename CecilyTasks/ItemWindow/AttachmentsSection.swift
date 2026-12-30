import AppKit
import CecilyKit
import QuickLook
import SwiftUI
import TasksCore
import UniformTypeIdentifiers

/// An open item's attachments, in a row between its subtasks and its notes, only when it has
/// some: images as pictures, other files as their icon, name and size. Choosing one opens it in
/// Quick Look, with the item's others beside it. Under them is why files couldn't be added, when
/// they couldn't.
struct AttachmentsSection: View {
    let item: Item
    @Environment(AppModel.self) private var model
    @State private var preview: URL?
    @State private var previews: [URL] = []

    var body: some View {
        let attachments = item.attachmentsInOrder
        if !attachments.isEmpty || problem != nil {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                if !attachments.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: Spacing.small) {
                            ForEach(attachments) { attachment in
                                AttachmentTile(attachment: attachment) { open(attachment, among: attachments) }
                            }
                        }
                        .padding(.vertical, Spacing.hairline)
                    }
                    .scrollIndicators(.never)
                }
                if let problem {
                    Text(problem)
                        .font(.text(.detail))
                        .foregroundStyle(.secondary)
                }
            }
            .quickLookPreview($preview, in: previews)
            .onDisappear {
                if model.attachmentProblem?.itemID == item.id { model.attachmentProblem = nil }
            }
        }
    }

    private var problem: String? {
        model.attachmentProblem?.itemID == item.id ? model.attachmentProblem?.message : nil
    }

    private func open(_ attachment: Attachment, among attachments: [Attachment]) {
        previews = attachments.compactMap(model.fileURL)
        preview = model.fileURL(for: attachment)
    }
}

/// One attachment: an image's picture, or a file's icon with its name and size; a button that
/// opens it, with a menu to open it in another app, save or share it, or delete it.
private struct AttachmentTile: View {
    let attachment: Attachment
    let open: () -> Void
    @Environment(AppModel.self) private var model
    @State private var picture: CGImage?

    static let height: CGFloat = 56

    var body: some View {
        Button(action: open) {
            if attachment.isImage, let picture {
                Image(decorative: picture, scale: 2)
                    .resizable()
                    .scaledToFill()
                    .frame(width: min(Self.height * 2, Self.height * aspect(picture)), height: Self.height)
                    .clipShape(.rect(cornerRadius: Spacing.small))
                    .overlay { RoundedRectangle(cornerRadius: Spacing.small).strokeBorder(.separator) }
            } else {
                chip
            }
        }
        .buttonStyle(.plain)
        .help(attachment.filename)
        .accessibilityLabel("\(attachment.filename), \(attachment.sizeText)")
        .contextMenu { menu }
        .task(id: attachment.id) { picture = await Self.picture(of: attachment) }
    }

    private var chip: some View {
        HStack(spacing: Spacing.small) {
            icon
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(attachment.filename)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(attachment.sizeText)
                    .font(.text(.detail))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 180, alignment: .leading)
        }
        .padding(.horizontal, Spacing.small)
        .frame(height: Self.height)
        .background(.fill.tertiary, in: .rect(cornerRadius: Spacing.small))
    }

    @ViewBuilder private var icon: some View {
        if let picture {
            Image(decorative: picture, scale: 2)
                .resizable()
                .scaledToFit()
        } else {
            Image(nsImage: NSWorkspace.shared.icon(for: attachment.type))
                .resizable()
                .scaledToFit()
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Quick Look", systemImage: "eye", action: open)
        Menu("Open With") {
            ForEach(NSWorkspace.shared.urlsForApplications(toOpen: attachment.type), id: \.self) { app in
                Button {
                    if let url = model.fileURL(for: attachment) {
                        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                    }
                } label: {
                    Label {
                        Text(FileManager.default.displayName(atPath: app.path(percentEncoded: false)).replacing(/\.app$/, with: ""))
                    } icon: {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.path(percentEncoded: false)))
                    }
                }
            }
        }
        Button("Save As…", systemImage: "square.and.arrow.down", action: saveAs)
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive) { model.delete(attachment) }
    }

    private func saveAs() {
        guard let source = model.fileURL(for: attachment) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = attachment.filename
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let destination = panel.url else { return }
            try? FileManager.default.removeItem(at: destination)
            try? FileManager.default.copyItem(at: source, to: destination)
        }
    }

    private func aspect(_ image: CGImage) -> CGFloat {
        image.height > 0 ? CGFloat(image.width) / CGFloat(image.height) : 1
    }

    /// Its thumbnail, or for an image without one, the image made smaller.
    private static func picture(of attachment: Attachment) async -> CGImage? {
        let pixels = Int(Thumbnail.size) * 2
        if let thumbnail = attachment.thumbnail {
            return await Task.detached { Thumbnail.image(from: thumbnail, pixels: pixels) }.value
        }
        guard attachment.isImage, let data = attachment.data else { return nil }
        return await Task.detached { Thumbnail.image(from: data, pixels: pixels) }.value
    }
}

/// Takes files dropped onto an item as its attachments, saying while they're over it.
private struct AttachmentDrop: DropDelegate {
    let item: Item?
    let model: AppModel
    @Binding var isTargeted: Bool

    func validateDrop(info: DropInfo) -> Bool {
        item?.isTrashed == false && AppModel.canAttach(info.itemProviders(for: AppModel.droppedFileTypes))
    }

    func dropEntered(info: DropInfo) {
        isTargeted = validateDrop(info: info)
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        let providers = info.itemProviders(for: AppModel.droppedFileTypes).filter { AppModel.attachableType($0) != nil }
        guard let item, !providers.isEmpty else { return false }
        model.attach(providers, to: item)
        return true
    }
}

/// The panel for adding attachments, choosing files; and why files couldn't be added when no open
/// item says it.
private struct AttachmentPanels: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(WindowState.self) private var path

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: isPresenting(\.attachingTo), allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
                guard let item = model.attachingTo, case .success(let urls) = result else { return }
                Task { await model.attach(urls, to: item) }
            }
            .alert("Couldn't Add That", isPresented: isShowingProblem) {
                Button("OK") { model.attachmentProblem = nil }
            } message: {
                Text(model.attachmentProblem?.message ?? "")
            }
    }

    private func isPresenting(_ request: ReferenceWritableKeyPath<AppModel, Item?>) -> Binding<Bool> {
        Binding(
            get: { model[keyPath: request] != nil && model.showsItemSheets(in: path) },
            set: { if !$0 { model[keyPath: request] = nil } })
    }

    private var isShowingProblem: Binding<Bool> {
        Binding(
            get: {
                guard let problem = model.attachmentProblem, model.showsItemSheets(in: path) else { return false }
                if case .item(let id) = path.opened.last { return problem.itemID != id }
                return true
            },
            set: { if !$0 { model.attachmentProblem = nil } })
    }

}

extension View {
    /// Takes files dropped onto the view as `item`'s attachments, or none while there's no item;
    /// `isTargeted` says while they're over it.
    func attachmentDrops(onto item: Item?, model: AppModel, isTargeted: Binding<Bool>) -> some View {
        onDrop(of: AppModel.droppedFileTypes, delegate: AttachmentDrop(item: item, model: model, isTargeted: isTargeted))
    }

    /// The panels for adding attachments.
    func attachmentPanels() -> some View {
        modifier(AttachmentPanels())
    }
}
