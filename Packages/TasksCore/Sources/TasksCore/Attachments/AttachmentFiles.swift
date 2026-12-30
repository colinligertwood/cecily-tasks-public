import Foundation
import UniformTypeIdentifiers

/// Where attachments' files are written outside the store: those being added, each in a folder of
/// its own until it's read, and those written for Quick Look, other apps and sharing.
public enum AttachmentFiles {
    /// Where files being added are copied while they're read.
    public static let incoming = FileManager.default.temporaryDirectory.appending(path: "Incoming", directoryHint: .isDirectory)
    /// Where attachments' files are written to be opened, shown or shared.
    public static let shown = FileManager.default.temporaryDirectory.appending(path: "Attachments", directoryHint: .isDirectory)

    /// Copies the file at `url` into a folder of its own in `incoming`, as `name`, or keeping its
    /// own name.
    public static func copy(_ url: URL, named name: String? = nil) throws -> URL {
        let copy = try folder().appending(path: name ?? url.lastPathComponent)
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }

    /// Writes `data` into a folder of its own in `incoming`, as a file named `name`.
    public static func write(_ data: Data, named name: String) throws -> URL {
        let file = try folder().appending(path: FullExport.safeFilename(name))
        try data.write(to: file)
        return file
    }

    /// Whether `url` is a file `copy` or `write` put in `incoming`.
    public static func isIncoming(_ url: URL) -> Bool {
        url.deletingLastPathComponent().deletingLastPathComponent().standardizedFileURL.path == incoming.standardizedFileURL.path
    }

    /// A file's name from the name another app gave it, `suggested`, with `type`'s extension, or
    /// else the name of the file at `url`.
    public static func name(_ suggested: String?, url: URL, type: UTType) -> String {
        guard let suggested, !suggested.isEmpty else { return url.lastPathComponent }
        guard let ext = type.preferredFilenameExtension, !suggested.lowercased().hasSuffix(".\(ext.lowercased())") else { return suggested }
        return "\(suggested).\(ext)"
    }

    private static func folder() throws -> URL {
        let folder = incoming.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
