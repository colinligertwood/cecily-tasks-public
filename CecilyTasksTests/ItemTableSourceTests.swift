import AppKit
import Testing

@testable import CecilyTasks

struct ItemTableSourceTests {
    @Test(arguments: [
        #selector(NSTableViewDataSource.tableView(_:pasteboardWriterForRow:)),
        #selector(NSTableViewDataSource.tableView(_:draggingSession:willBeginAt:forRowIndexes:)),
        #selector(NSTableViewDataSource.tableView(_:validateDrop:proposedRow:proposedDropOperation:)),
        #selector(NSTableViewDataSource.tableView(_:acceptDrop:row:dropOperation:)),
    ])
    func answersTheTablesDragMessages(_ selector: Selector) {
        #expect(ItemTableSource.instancesRespond(to: selector))
    }
}
