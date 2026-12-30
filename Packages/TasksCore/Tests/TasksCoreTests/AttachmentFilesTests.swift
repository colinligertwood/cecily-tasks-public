import Foundation
import Testing
import UniformTypeIdentifiers

@testable import TasksCore

/// Files being added as attachments: each copied or written into a folder of its own, and named
/// from what the app they came from called them.
struct AttachmentFilesTests {
    @Test(arguments: [
        ("Scan" as String?, "image.png", UTType.png, "Scan.png"), ("Scan.PNG", "image.png", .png, "Scan.PNG"), (nil, "image.png", .png, "image.png"),
        ("", "notes.pdf", .pdf, "notes.pdf"),
    ])
    func aFilesName(suggested: String?, file: String, type: UTType, name: String) {
        #expect(AttachmentFiles.name(suggested, url: URL(filePath: "/tmp/\(file)"), type: type) == name)
    }

    @Test func eachFileHasAFolderOfItsOwnInIncoming() throws {
        let written = try AttachmentFiles.write(Data("one".utf8), named: "Note.txt")
        let copied = try AttachmentFiles.copy(written, named: "Copy.txt")
        defer {
            try? FileManager.default.removeItem(at: written.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: copied.deletingLastPathComponent())
        }
        #expect(written.lastPathComponent == "Note.txt")
        #expect(copied.lastPathComponent == "Copy.txt")
        #expect(written.deletingLastPathComponent() != copied.deletingLastPathComponent())
        #expect(AttachmentFiles.isIncoming(written) && AttachmentFiles.isIncoming(copied))
        #expect(!AttachmentFiles.isIncoming(URL(filePath: "/tmp/Note.txt")))
        #expect(try Data(contentsOf: copied) == Data("one".utf8))
    }
}
