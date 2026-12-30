import Foundation
import SwiftData
import TasksCore

/// A move into a list whose required details some of its items lack, waiting for them to be
/// chosen: the items, the list, the details any of them lacks, whether it asks who they're
/// waiting for, the move's name, and the move itself, given who they're waiting for when that's
/// asked.
struct RequiredAsk {
    let items: [Item]
    let bucket: Bucket
    let fields: [ItemField]
    let asksWaitingFor: Bool
    let name: String
    let move: (String?) -> Void
}

extension AppModel {
    /// Makes `move` at once when none of `items` moving into `bucket` lacks a detail required
    /// there, or when there's no `bucket`; otherwise asks for those details first, with who they're
    /// waiting for when `asksWaitingFor`, and makes it once they're chosen (`fill(_:with:waitingFor:)`).
    /// True when it moved them at once.
    @discardableResult
    func requiring(
        _ items: [Item], into bucket: Bucket?, named name: String, asksWaitingFor: Bool = false, _ move: @escaping (String?) -> Void
    ) -> Bool {
        guard let bucket else {
            move(nil)
            return true
        }
        let fields = RequiredDetails.current(in: context).missing(of: items, into: bucket)
        guard !fields.isEmpty else {
            move(nil)
            return true
        }
        askingRequired = RequiredAsk(
            items: items.filter { $0.list != bucket }, bucket: bucket, fields: fields, asksWaitingFor: asksWaitingFor, name: name, move: move)
        return false
    }

    /// Gives the items `ask` is moving the details in `values` that each lacks, then makes its
    /// move, with `person` as who they're waiting for when it asked, as one decision that can be
    /// undone.
    func fill(_ ask: RequiredAsk, with values: DetailValues, waitingFor person: String?) {
        askingRequired = nil
        let required = RequiredDetails.current(in: context)
        let lacking = required.lacking(ask.items, into: ask.bucket)
        grouping(named: ask.name) {
            apply(lacking, named: ask.name) { item in RequiredDetails.fill(item, required.missing(of: item, in: ask.bucket), from: values) }
            ask.move(person)
        }
    }

    /// Puts new `items` in the Inbox, before they're saved, when any of them lacks a detail
    /// required in `bucket`, and gives back those it put there, to be asked about with
    /// `askToMove(_:to:)` once they're saved. Subtasks stay under their tasks.
    func holdInInbox(_ items: [Item], bound bucket: Bucket) -> [Item] {
        let required = RequiredDetails.current(in: context)
        let placed = items.filter { $0.parent == nil }
        guard placed.contains(where: { !required.missing(of: $0, in: bucket).isEmpty }) else { return [] }
        for item in placed { item.bucket = .inbox }
        return placed
    }

    /// Asks for the details `items` in the Inbox lack to go in `bucket`, and who they're waiting
    /// for when it's Waiting and one has no one, then moves them there, as Move To does.
    func askToMove(_ items: [Item], to bucket: Bucket) {
        guard !items.isEmpty else { return }
        let asks = bucket == .waiting && items.contains { $0.waitingFor == nil }
        requiring(items, into: bucket, named: "Move to \(bucket.listName)", asksWaitingFor: asks) { [weak self] person in
            guard let self else { return }
            if let person {
                moveToWaiting(items, for: person)
            } else {
                perform(.move(bucket), items)
            }
        }
    }
}
