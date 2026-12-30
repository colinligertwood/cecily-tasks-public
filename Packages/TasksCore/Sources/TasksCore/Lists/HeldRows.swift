import Foundation

/// Where some of a list's rows were shown, by part, so they can be shown there again after a
/// change that would move them or take them out of the list. Parts are told apart by a key of
/// type `Key`.
public struct HeldPlaces<Part, Key: Hashable> {
    fileprivate struct Place {
        let part: Part
        let key: Key
        /// Where the part was among the parts.
        let partIndex: Int
        /// Where the row was in its part.
        let index: Int
        /// The row shown just before it in its part, and the one just after what's nested under it.
        let after: UUID?
        let before: UUID?
        /// The row, then what was nested under it.
        let rows: [ListRow]
    }

    /// Each place, in the order the rows were shown.
    fileprivate let places: [Place]

    /// No row is held.
    public var isEmpty: Bool { places.isEmpty }

    public init() {
        places = []
    }

    fileprivate init(_ places: [Place]) {
        self.places = places
    }
}

extension ListRow {
    /// Where the rows of the items in `held` are among `parts`, each with what's nested under it.
    /// An item shown in several parts has a place in each. A held row nested under another held
    /// row goes with it.
    public static func places<Part, Key: Hashable>(of held: Set<UUID>, in parts: [(Part, [ListRow])], key: (Part) -> Key) -> HeldPlaces<Part, Key> {
        var places: [HeldPlaces<Part, Key>.Place] = []
        for (partIndex, (part, rows)) in parts.enumerated() {
            var position = 0
            while position < rows.count {
                let row = rows[position]
                let end = blockEnd(rows, from: position)
                if held.contains(row.id) {
                    places.append(
                        .init(
                            part: part, key: key(part), partIndex: partIndex, index: position, after: position > 0 ? rows[position - 1].id : nil,
                            before: end < rows.count ? rows[end].id : nil, rows: Array(rows[position..<end])))
                    position = end
                } else {
                    position += 1
                }
            }
        }
        return HeldPlaces(places)
    }

    /// `parts` with each held row where `places` says it was, wherever the change put it now or
    /// even if it's no longer there, with its details as they are now. Each is taken out of every
    /// part it's in now, with what's nested under it, and put back after the row it followed, or
    /// before the one that followed it, or failing both at the same place in its part. What's
    /// nested under it is what's under it now, or what was when it's no longer there. A part
    /// that's gone is put back for it, where it was.
    public static func holding<Part, Key: Hashable>(_ parts: [(Part, [ListRow])], at places: HeldPlaces<Part, Key>, key: (Part) -> Key)
        -> [(Part, [ListRow])]
    {
        guard !places.isEmpty else { return parts }
        let held = Set(places.places.map { $0.rows[0].id })
        var result = parts
        var nowNested: [UUID: [ListRow]] = [:]
        for index in result.indices {
            let rows = result[index].1
            var kept: [ListRow] = []
            var position = 0
            while position < rows.count {
                let row = rows[position]
                let end = blockEnd(rows, from: position)
                if held.contains(row.id) {
                    if nowNested[row.id] == nil { nowNested[row.id] = Array(rows[position..<end]) }
                    position = end
                } else {
                    kept.append(row)
                    position += 1
                }
            }
            result[index].1 = kept
        }
        for place in places.places {
            let was = place.rows[0]
            let block: [ListRow]
            if let now = nowNested[was.id] {
                let shift = was.depth - now[0].depth
                block =
                    [ListRow(item: was.item, depth: was.depth, under: was.under, isDimmed: now[0].isDimmed)]
                    + now.dropFirst().map { ListRow(item: $0.item, depth: $0.depth + shift, under: $0.under, isDimmed: $0.isDimmed) }
            } else {
                let shown = Set(result.flatMap { $0.1.map(\.id) })
                block = [was] + place.rows.dropFirst().filter { !shown.contains($0.id) }
            }
            let target: Int
            if let found = result.firstIndex(where: { key($0.0) == place.key }) {
                target = found
            } else {
                target = min(place.partIndex, result.count)
                result.insert((place.part, []), at: target)
            }
            let rows = result[target].1
            var at: Int
            if let after = place.after, let index = rows.firstIndex(where: { $0.id == after }) {
                at = index + 1
                while at < rows.count, rows[at].depth > was.depth { at += 1 }
            } else if let before = place.before, let index = rows.firstIndex(where: { $0.id == before }) {
                at = index
            } else {
                at = place.after == nil ? 0 : min(place.index, rows.count)
            }
            result[target].1.insert(contentsOf: block, at: at)
        }
        return result
    }

    /// The end of the row at `position` and what's nested under it.
    private static func blockEnd(_ rows: [ListRow], from position: Int) -> Int {
        var end = position + 1
        while end < rows.count, rows[end].depth > rows[position].depth { end += 1 }
        return end
    }
}
