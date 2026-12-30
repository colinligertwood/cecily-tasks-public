import Foundation
import SwiftData

/// Values for the details that can be required: a default for new items, or what's chosen for
/// items that lack them. Areas and contexts are held by their IDs.
public struct DetailValues: Equatable, Sendable, Codable {
    public var area: UUID?
    /// Who it's for.
    public var promisedTo: [String] = []
    public var contexts: [UUID] = []
    public var timeEstimate: TimeEstimate?
    public var energy: Energy?

    public init(area: UUID? = nil, promisedTo: [String] = [], contexts: [UUID] = [], timeEstimate: TimeEstimate? = nil, energy: Energy? = nil) {
        self.area = area
        self.promisedTo = promisedTo
        self.contexts = contexts
        self.timeEstimate = timeEstimate
        self.energy = energy
    }

    /// Whether `field` has a value here.
    public func has(_ field: ItemField) -> Bool {
        switch field {
        case .area: area != nil
        case .promisedTo: !promisedTo.isEmpty
        case .contexts: !contexts.isEmpty
        case .timeEstimate: timeEstimate != nil
        case .energy: energy != nil
        default: false
        }
    }
}

/// The details an item must have in Tasks, Waiting or Someday, and a note in Reference, which has
/// only its area of them; and the default each detail gives a new item, whether it's required or
/// not. The Inbox needs none. Kept in the settings record.
public struct RequiredDetails: Equatable, Sendable {
    /// The details that can be required, in the order they're shown.
    public static let fields: [ItemField] = [.area, .promisedTo, .contexts, .timeEstimate, .energy]

    public var required: Set<ItemField> = []
    public var defaults = DetailValues()

    public init(required: Set<ItemField> = [], defaults: DetailValues = DetailValues()) {
        self.required = required
        self.defaults = defaults
    }

    /// The settings record's required details and defaults; none without a record.
    public init(_ settings: AppSettings?) {
        guard let settings else { return }
        required = Set(settings.requiredRaw.compactMap(ItemField.init(rawValue:)).filter(Self.fields.contains))
        if let json = settings.defaultsJSON, let data = json.data(using: .utf8),
            let values = try? JSONDecoder().decode(DetailValues.self, from: data)
        {
            defaults = values
        }
    }

    /// The required details and defaults of the settings record in `context`.
    public static func current(in context: ModelContext) -> RequiredDetails {
        RequiredDetails(try? context.fetch(FetchDescriptor<AppSettings>()).first)
    }

    /// Writes these into `settings`, setting its `modifiedAt` when anything changes.
    public func write(to settings: AppSettings, at now: Date = .now) {
        let raw = Self.fields.filter(required.contains).map(\.rawValue)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = defaults == DetailValues() ? nil : (try? encoder.encode(defaults)).flatMap { String(data: $0, encoding: .utf8) }
        guard raw != settings.requiredRaw || json != settings.defaultsJSON else { return }
        settings.requiredRaw = raw
        settings.defaultsJSON = json
        settings.modifiedAt = now
    }

    /// The required details an item in `bucket` must have, in the order they're shown: every one
    /// in Tasks, Waiting and Someday, the area alone in Reference, and none elsewhere.
    public func fields(in bucket: Bucket) -> [ItemField] {
        switch bucket {
        case .action, .waiting, .someday: Self.fields.filter(required.contains)
        case .reference: required.contains(.area) ? [.area] : []
        case .inbox, .trash: []
        }
    }

    /// The required details `item` lacks to be in `bucket`.
    public func missing(of item: Item, in bucket: Bucket) -> [ItemField] {
        fields(in: bucket).filter { !Self.has(item, $0) }
    }

    /// The items moving into `bucket`, those not in it already, that lack a required detail there.
    public func lacking(_ items: [Item], into bucket: Bucket) -> [Item] {
        items.filter { $0.list != bucket && !missing(of: $0, in: bucket).isEmpty }
    }

    /// The required details any of the items moving into `bucket` lacks, in the order they're
    /// shown.
    public func missing(of items: [Item], into bucket: Bucket) -> [ItemField] {
        let lacking = Set(lacking(items, into: bucket).flatMap { missing(of: $0, in: bucket) })
        return Self.fields.filter(lacking.contains)
    }

    /// Gives each item moving into `bucket` the defaults of the required details it lacks there,
    /// without saving, and gives back the undos that put back those it changed. Details with no
    /// default stay as they are.
    @discardableResult
    public func fillDefaults(_ items: [Item], into bucket: Bucket, at now: Date = .now) -> [Clarifier.Undo] {
        lacking(items, into: bucket).compactMap { item in
            let before = item.modifiedAt
            let undo = Clarifier.Undo([item], title: item.title)
            Self.fill(item, missing(of: item, in: bucket), from: defaults, at: now)
            return item.modifiedAt == before ? nil : undo
        }
    }

    /// Gives a new item the default of each detail it has none of, of the details it can have,
    /// except those in `skipping`, without saving. A default that's an area or context since
    /// deleted gives nothing.
    public func applyDefaults(to item: Item, skipping: Set<ItemField> = [], at now: Date = .now) {
        let fields = Self.fields.filter { !skipping.contains($0) && item.inspectableFields.contains($0) && !Self.has(item, $0) }
        Self.fill(item, fields, from: defaults, at: now)
    }

    /// Whether `item` has `field`.
    public static func has(_ item: Item, _ field: ItemField) -> Bool {
        switch field {
        case .area: item.area != nil
        case .promisedTo: !item.promisedTo.isEmpty
        case .contexts: !(item.contexts ?? []).isEmpty
        case .timeEstimate: item.timeEstimate != nil
        case .energy: item.energy != nil
        default: true
        }
    }

    /// Gives `item` the value in `values` of each of `fields` it lacks, without saving; one with
    /// no value there, or naming an area or context that's gone, stays as it is.
    public static func fill(_ item: Item, _ fields: [ItemField], from values: DetailValues, at now: Date = .now) {
        guard let context = item.modelContext else { return }
        for field in fields where !has(item, field) && values.has(field) {
            switch field {
            case .area:
                guard let id = values.area else { continue }
                if let area = try? context.fetch(FetchDescriptor<Area>(predicate: #Predicate { $0.id == id })).first {
                    item.setArea(area, at: now)
                }
            case .promisedTo:
                item.setPromisedTo(values.promisedTo, at: now)
            case .contexts:
                let all = (try? context.fetch(FetchDescriptor<Context>())) ?? []
                for id in values.contexts {
                    if let each = all.first(where: { $0.id == id }) { item.setContext(each, true, at: now) }
                }
            case .timeEstimate:
                item.setTimeEstimate(values.timeEstimate, at: now)
            case .energy:
                item.setEnergy(values.energy, at: now)
            default:
                continue
            }
        }
    }
}

extension ClarifyOutcome.Destination {
    /// The list filing puts an item in, for the details required there; nil for the Trash, Done,
    /// and under another item.
    public var list: Bucket? {
        switch self {
        case .action, .scheduled: .action
        case .someday: .someday
        case .reference: .reference
        case .waiting: .waiting
        default: nil
        }
    }
}

/// A choice for a detail in `DetailValues`, as Settings and the sheet asking for required details
/// show it in a menu: its name, whether it's what's chosen, and the change choosing it makes.
public struct DetailValueOption: Sendable {
    public let name: String
    public let isOn: Bool
    public let change: @Sendable (inout DetailValues) -> Void
}

extension DetailValues {
    /// The choices for `field`: None then each area, time or energy; each person (those items are
    /// waiting for or are for) or each context shown, to tick one or several.
    @MainActor
    public func options(for field: ItemField, in context: ModelContext) -> [DetailValueOption] {
        switch field {
        case .area:
            let areas = (try? context.fetch(FetchDescriptor<Area>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
            return [DetailValueOption(name: "None", isOn: area == nil) { $0.area = nil }]
                + areas.map { each in
                    let id = each.id
                    return DetailValueOption(name: each.displayName, isOn: area == id) { $0.area = id }
                }
        case .promisedTo:
            let known = DetailOptions.people(in: context)
            let people = known + promisedTo.filter { name in !known.contains { $0.lowercased() == name.lowercased() } }
            return people.map { person in
                let isOn = promisedTo.contains { $0.lowercased() == person.lowercased() }
                return DetailValueOption(name: person, isOn: isOn) { values in
                    values.promisedTo.removeAll { $0.lowercased() == person.lowercased() }
                    if !isOn { values.promisedTo.append(person) }
                }
            }
        case .contexts:
            let all = (try? context.fetch(FetchDescriptor<Context>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
            return all.filter { !$0.isHidden || contexts.contains($0.id) }.map { each in
                let id = each.id
                let isOn = contexts.contains(id)
                return DetailValueOption(name: each.name, isOn: isOn) { values in
                    values.contexts.removeAll { $0 == id }
                    if !isOn { values.contexts.append(id) }
                }
            }
        case .timeEstimate:
            return [DetailValueOption(name: "None", isOn: timeEstimate == nil) { $0.timeEstimate = nil }]
                + TimeEstimate.allCases.map { time in
                    DetailValueOption(name: time.longName, isOn: timeEstimate == time) { $0.timeEstimate = time }
                }
        case .energy:
            return [DetailValueOption(name: "None", isOn: energy == nil) { $0.energy = nil }]
                + Energy.allCases.map { each in DetailValueOption(name: each.name, isOn: energy == each) { $0.energy = each } }
        default:
            return []
        }
    }

    /// `field`'s value in words, as a detail's button shows it; nil when it has none, or names an
    /// area or context that's gone.
    public func describe(_ field: ItemField, in context: ModelContext) -> String? {
        switch field {
        case .area:
            guard let id = area else { return nil }
            return (try? context.fetch(FetchDescriptor<Area>(predicate: #Predicate { $0.id == id })).first)?.displayName
        case .promisedTo:
            return promisedTo.isEmpty ? nil : promisedTo.sorted().joined(separator: ", ")
        case .contexts:
            let all = (try? context.fetch(FetchDescriptor<Context>())) ?? []
            let names = contexts.compactMap { id in all.first { $0.id == id }?.name }.sorted()
            return names.isEmpty ? nil : names.joined(separator: ", ")
        case .timeEstimate:
            return timeEstimate?.longName
        case .energy:
            return energy?.name
        default:
            return nil
        }
    }
}
