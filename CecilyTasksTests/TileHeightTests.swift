import AppKit
import Foundation
import SwiftData
import Testing

@testable import CecilyTasks
@testable import TasksCore

/// A tile's height worked out from what it shows is the height it's laid out at, so a column's
/// tiles can be given their heights without being laid out.
@MainActor
struct TileHeightTests {
    let model: AppModel

    init() throws {
        model = try Store.open().get().model
    }

    enum Tile: String, CaseIterable, CustomTestStringConvertible {
        case bare, longTitle, underATask, manyDetails, withAge

        var testDescription: String { rawValue }
    }

    /// An item for `tile`, and the age its tile shows.
    func make(_ tile: Tile) -> (Item, String?) {
        let item = Item(title: "Ring the vet", bucket: .action)
        model.context.insert(item)
        var age: String?
        switch tile {
        case .bare:
            break
        case .longTitle:
            item.title = "Ask the school about the trip forms, the dates for the spring concert and who's driving on Thursday"
        case .underATask:
            let task = Item(title: "Kitchen refit", bucket: .action)
            model.context.insert(task)
            item.parent = task
            item.timeEstimate = .fifteenMinutes
        case .manyDetails:
            item.title = "Ring the vet about the booster, the flea treatment and the appointment for the cat"
            let task = Item(title: "Kitchen refit", bucket: .action)
            model.context.insert(task)
            item.parent = task
            let calls = Context(name: "Calls", symbol: "phone")
            let errands = Context(name: "Errands", symbol: "bag")
            let area = Area(name: "Home")
            for record in [calls, errands, area] as [any PersistentModel] { model.context.insert(record) }
            item.contexts = [calls, errands]
            item.area = area
            item.timeEstimate = .fifteenMinutes
            item.energy = .low
            item.setDay(model.today.adding(days: 3), for: .due)
            let attachment = TasksCore.Attachment(filename: "form.pdf", contentType: "com.adobe.pdf", data: Data([1, 2, 3]))
            model.context.insert(attachment)
            attachment.item = item
        case .withAge:
            item.title = "Quote for the fence from the new place on the high street"
            item.waitingOn = "Dave"
            age = "3 weeks"
        }
        model.save()
        return (item, age)
    }

    func value(_ item: Item, age: String?) -> RowValue {
        RowValue(ItemDetails(showing: item, today: model.today), age: age, showsHidden: false, narrowedToArea: false, tile: .actions)
    }

    func laidOut(_ item: Item, age: String?, width: CGFloat) -> CGFloat {
        let cell = ItemRowCell()
        cell.isTile = true
        cell.show(ItemRowContent(item: item, age: age), value: value(item, age: age), model: model)
        return cell.place(width: width)
    }

    @Test(arguments: Tile.allCases, [150, 255] as [CGFloat])
    func aTilesHeightIsTheHeightItsLaidOutAt(_ tile: Tile, _ width: CGFloat) {
        let (item, age) = make(tile)
        #expect(laidOut(item, age: age, width: width) == ItemRowCell.tileHeight(value(item, age: age), showsUndo: false, width: width))
    }

    @Test func aTileIsAtLeastTheLeastHeightAndGrowsPastItWithWhatItShows() {
        let (bare, _) = make(.bare)
        let (long, _) = make(.longTitle)
        let (full, _) = make(.manyDetails)
        #expect(laidOut(bare, age: nil, width: 200) == ItemRowCell.leastTileHeight)
        #expect(laidOut(long, age: nil, width: 200) == ItemRowCell.leastTileHeight)
        #expect(ItemRowCell.tileCells(value(full, age: nil)) == 7, "each context, time, energy, due, area and the attachments")
        let allDetails = laidOut(full, age: nil, width: 200)
        #expect(allDetails > ItemRowCell.leastTileHeight)
        #expect(allDetails == laidOut(full, age: nil, width: 120), "a title stops at two lines")
        full.contexts = Array(full.contexts?.prefix(1) ?? [])
        model.save()
        #expect(laidOut(full, age: nil, width: 200) == allDetails - TagMetrics.height, "a line of details fewer")
    }
}
