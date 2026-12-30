import Foundation
import SwiftData
import TasksCore

extension AppModel {
    /// Adds each line of `text` to the Inbox, or to `list`'s place, in the area the lists are
    /// narrowed to. Added to Waiting, they're in Tasks until they're given who they're waiting
    /// for, which is asked. When one lacks a detail required there, they're in the Inbox until
    /// it's chosen, which is asked. The number of items added.
    @discardableResult
    func capture(_ text: String, source: ItemSource = .quickAdd, to list: Page = .inbox) -> Int {
        let (bucket, scheduled) = list.newItemPlace(today: today)
        let items = Capture.add(text, source: source, today: today, area: area, bucket: bucket, scheduled: scheduled, in: context)
        guard !items.isEmpty else { return 0 }
        let target = list == .waiting ? Bucket.waiting : bucket
        let held = holdInInbox(items, bound: target)
        save()
        if !held.isEmpty {
            askToMove(held, to: target)
        } else if list == .waiting {
            askingWaitingFor = items.filter { $0.list != .waiting }
        }
        return items.count
    }

    /// Adds quick entry's item, as a decision that can be undone: its first line the title, the
    /// rest its notes, with `details`, or else what its first line names, or else `defaults`, in
    /// the area the lists are narrowed to unless another's chosen (`Capture.add(entry:)`), and
    /// marked done with `done`, as moving it to Done Today would. One for Waiting with no one named
    /// asks who it's waiting for. One lacking a detail required in its list is in the Inbox until
    /// it's chosen, which is asked. False when its first line has no title.
    @discardableResult
    func add(entry text: String, details: CaptureDetails, defaults: CaptureDetails = CaptureDetails(), done: Bool = false) -> Bool {
        guard let item = Capture.add(entry: text, details: details, defaults: defaults, area: area, source: .quickAdd, today: today, in: context)
        else { return false }
        let bucket = details.bucket.or(nil, else: defaults.bucket)
        let target = bucket == .waiting ? Bucket.waiting : item.list
        let held = holdInInbox([item], bound: target)
        let marked = done ? MoveSteps.make([.markDone], to: item, today: today).undos : []
        save()
        register(
            [Clarifier.Undo([item], made: [item.recordID], title: item.title)] + marked,
            named: item.parent == nil ? "New Item" : item.takesDone ? "New Subtask" : "New Note")
        if !held.isEmpty {
            askToMove(held, to: target)
        } else if bucket == .waiting, !item.isWaiting {
            askingWaitingFor = [item]
        }
        return true
    }

    /// The task open in the list's place.
    var openTask: Item? {
        guard let id = openItem else { return nil }
        return try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
    }

    /// Whether New Item has somewhere to add to: not the Trash or Meetings, which are made from
    /// their events, unless a task is open.
    var canAdd: Bool { (page != .trash && page != .meetings) || openTask != nil }

    /// The task New Subtask is for: the one that's open, or the one row selected.
    var subtaskTarget: Item? {
        if let task = openTask { return task }
        guard selection.count == 1, let id = selection.first else { return nil }
        return try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.id == id })).first
    }

    /// Starts a new subtask of `task` at the end of its subtasks: on the Mac in quick entry, and
    /// elsewhere in its card, which it opens.
    func newSubtask(of task: Item) {
        newSubItem(of: task)
    }

    /// Starts a new item for `list`, or for the list showing (a subtask of the open task when
    /// one's open), in the area the lists are narrowed to: for the Inbox while the Overview
    /// shows. On Agenda it starts on the first of the days picked, or today when that has passed, and on a
    /// list the filters narrow, with the context, time and energy they're narrowed to. It's
    /// started in quick entry, with those details.
    func newItem(in list: Page? = nil) {
        if list == nil, let task = openTask {
            newSubItem(of: task)
            return
        }
        let target = list ?? page
        guard target != .trash else { return }
        var (bucket, scheduled) = target.newItemPlace(today: today)
        if target == .agenda { scheduled = max(days.first, today) }
        let filter = target.isFiltered ? actionsFilter : ActionsFilter()
        QuickEntryPanel.shared.show(defaults: filter.defaults(in: bucket, scheduled: scheduled), from: target)
    }

    /// Starts a new subtask at the end of `item`'s in quick entry, with a copy of its details; for
    /// a meeting, which has nothing under it, a new task from the meeting.
    func newSubItem(of item: Item) {
        if item.isMeeting { return newTask(from: item) }
        guard NewItemDraft.subtask(of: item) != nil else { return }
        QuickEntryPanel.shared.show(defaults: .subtask(of: item))
    }

    /// Starts a new task from `meeting` in quick entry.
    func newTask(from meeting: Item) {
        QuickEntryPanel.shared.show(defaults: .task(from: meeting))
    }

    /// Starts a new task from the meeting linked to `event`, making its item when there's none.
    func newTask(from event: CalendarEvent) {
        let found = AgendaEvents.note(for: event, in: context)
        record(found.undo, named: "New Item")
        newTask(from: found.note)
    }
}
