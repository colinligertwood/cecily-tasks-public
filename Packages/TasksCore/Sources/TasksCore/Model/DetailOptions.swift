import Foundation
import SwiftData

extension ItemField {
    /// What Edit ▸ Undo calls a change to it: "Undo Change Due Date".
    public var undoName: String {
        switch self {
        case .due: "Change Due Date"
        case .scheduled: "Change Scheduled Date"
        case .followUp: "Change Follow-Up Date"
        case .hideUntil: "Change Hide Until Date"
        case .repeats: "Change Repeat"
        case .meeting: "Change Event"
        case .project: "Move Under"
        case .fromMeeting: "Change Meeting"
        case .raiseAt: "Change Raise At"
        case .contexts: "Change Contexts"
        case .waitingFor: "Change Waiting"
        case .promisedTo: "Change Who It's For"
        case .area: "Change Area"
        case .timeEstimate: "Change Time"
        case .energy: "Change Energy"
        }
    }

    /// The menu item that makes a new one, for the details chosen from a list.
    public var newTitle: String {
        switch self {
        case .contexts: "New Context…"
        case .area: "New Area…"
        case .waitingFor, .promisedTo: "New Person…"
        default: ""
        }
    }

    /// The button that adds the new one, in its sheet.
    public var addTitle: String {
        switch self {
        case .contexts: "Add Context"
        case .area: "Add Area"
        case .waitingFor, .promisedTo: "Add Person"
        default: ""
        }
    }
}

/// One choice for a detail of some items, as an inspector or a row's tag offers it: its name,
/// whether every item has it, and the change that chooses it, made with the items' setters.
public struct DetailOption {
    public let name: String
    public let isOn: Bool
    public let change: (Item) -> Void

    public init(_ name: String, isOn: Bool, change: @escaping (Item) -> Void) {
        self.name = name
        self.isOn = isOn
        self.change = change
    }
}

/// The choices for a detail of `items` chosen from a list: the task they're under, the meeting
/// they're from, their contexts, area, time, energy, and who they're waiting for or for, each on
/// while every item has it; nil
/// for a detail that isn't chosen from a list. Naming a new area, context or person is the
/// app's, after these (`ItemField.newTitle`).
@MainActor
public enum DetailOptions {
    public static func options(for field: ItemField, of items: [Item], in context: ModelContext) -> [DetailOption]? {
        let none: (Bool, @escaping (Item) -> Void) -> DetailOption = { isOn, clear in DetailOption("None", isOn: isOn, change: clear) }
        switch field {
        case .project:
            let open = FetchDescriptor<Item>(
                predicate: #Predicate { $0.statusRaw == "open" && $0.bucketRaw != "trash" && $0.trashedAt == nil }, sortBy: [SortDescriptor(\.title)])
            let candidates = ((try? context.fetch(open)) ?? []).filter { project in
                project.takesSubtasks && items.allSatisfy { Clarifier.canMake($0, aSubItemOf: project) || $0.parent?.id == project.id }
            }
            return [none(items.allSatisfy { $0.project == nil }) { $0.setProject(nil) }]
                + candidates.map { project in
                    DetailOption(project.displayTitle, isOn: items.allSatisfy { $0.project?.id == project.id }) { $0.setProject(project) }
                }
        case .fromMeeting:
            let meetings = Raisings.meetings(in: context).filter { meeting in !items.contains { $0.id == meeting.id } }
            return [none(items.allSatisfy { $0.fromMeeting == nil }) { $0.setFromMeeting(nil) }]
                + meetings.map { meeting in
                    DetailOption(meeting.displayTitle, isOn: items.allSatisfy { $0.fromMeeting?.id == meeting.id }) { $0.setFromMeeting(meeting) }
                }
        case .contexts:
            let contexts = (try? context.fetch(FetchDescriptor<Context>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
            return contexts.filter { !$0.isHidden }.map { each in
                let has = items.allSatisfy { $0.contexts?.contains { $0.id == each.id } ?? false }
                return DetailOption(each.name, isOn: has) { $0.setContext(each, !has) }
            }
        case .area:
            let areas = (try? context.fetch(FetchDescriptor<Area>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
            return [none(items.allSatisfy { $0.area == nil }) { $0.setArea(nil) }]
                + areas.map { area in DetailOption(area.displayName, isOn: items.allSatisfy { $0.area?.id == area.id }) { $0.setArea(area) } }
        case .timeEstimate:
            return [none(items.allSatisfy { $0.timeEstimate == nil }) { $0.setTimeEstimate(nil) }]
                + TimeEstimate.allCases.map { time in
                    DetailOption(time.longName, isOn: items.allSatisfy { $0.timeEstimate == time }) { $0.setTimeEstimate(time) }
                }
        case .energy:
            return [none(items.allSatisfy { $0.energy == nil }) { $0.setEnergy(nil) }]
                + Energy.allCases.map { energy in
                    DetailOption(energy.name, isOn: items.allSatisfy { $0.energy == energy }) { $0.setEnergy(energy) }
                }
        case .waitingFor:
            return [none(items.allSatisfy { $0.waitingOn == nil }) { $0.setWaitingFor("") }]
                + people(in: context).map { person in
                    DetailOption(person, isOn: items.allSatisfy { $0.waitingOn == person }) { $0.setWaitingFor(person) }
                }
        case .promisedTo:
            return people(in: context).map { person in
                let has = items.allSatisfy { item in item.promisedTo.contains { $0.lowercased() == person.lowercased() } }
                return DetailOption(person, isOn: has) { $0.setPromisedTo(person, !has) }
            }
        default:
            return nil
        }
    }

    /// The people items not in the Trash are waiting for or are for.
    public static func people(in context: ModelContext) -> [String] {
        let live = FetchDescriptor<Item>(predicate: #Predicate { $0.bucketRaw != "trash" && $0.trashedAt == nil })
        return WaitingList.people((try? context.fetch(live)) ?? [])
    }
}
