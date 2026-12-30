# Cecily Tasks

A task and notes app for the Mac, with a small iPhone app for capturing and for looking through your lists. Everything that has your attention goes into the Inbox, gets decided on and put in its place, is gone over once a week, and is there to choose from when you have a moment. It's one of the Cecily apps, with Cecily Budget and Cecily Cards.

## What it does

- **Capture:** add to the Inbox from the window, a quick-entry panel that opens over any app (⌃⌥Space), or the Share menu, and write in your journal from any app (⌃⌥J). Quick capture reads tokens such as `@errands`, `#project` and `due:fri`.
- **Required details:** choose in Settings which details every task needs (its area, who it's for, contexts, time and energy), each with a default that new items start with. Filing an item into a list of tasks without one asks for it first.
- **Decide:** file each item to Tasks, Waiting, Someday, Notes or the Trash, or schedule it for a day, from its menu or the keyboard. Every decision can be undone.
- **The lists:** Tasks grouped by context, project or area; the Inbox, Tasks and Someday filtered by context, time, energy and what's due, from a bar across their top; Waiting by who it's waiting for; Someday; Notes and Meetings, each narrowed by the words typed in its filter field; and the Trash, which empties itself after 30 days and has a filter field too.
- **Agenda:** what's scheduled, due or to follow up today, or on any days you pick.
- **The calendar:** a month at the window's right, beside every list, where you pick a day or several in a row, with those days' events from your calendars under it: one day to scale, or several in a list. Dots show what's on each day, and a task dropped on a day is scheduled for it.
- **The Journal:** what you wrote and what you did on the days picked, one or several, and a journal for each item of its own.
- **Meetings:** a note linked to a recurring calendar event is a meeting, listed in Meetings. It has a To Raise list, where anything can be raised at as many meetings as it needs and stays in its own list, and the tasks that came out of it, each a task like any other that says which meeting it came from.
- **Tasks with subtasks,** and subtasks of their own, done in any order or one at a time; notes in Markdown, with links to other items; attachments; repeats on a schedule or after each is done; hiding an item until a day; areas and contexts.
- **The Overview:** Agenda shown as a board, from the View menu: the day in columns of tiles: the Inbox, the actions you could do, what's due or scheduled today, what's waiting on others, and what's done today, as many columns as the window has room for. A tile dragged to another column moves there, to where it's dropped, with whatever that takes. Each column's tiles show first what matters there.
- **The weekly review:** a mode that ticks off each list as you go through it, with a reminder.
- **Search,** copying items as Markdown, Export as Markdown…, and Back Up… and Restore from Backup….
- **iCloud:** your tasks sync between your Macs and your iPhone, in your private iCloud database.
- **On iPhone:** add to the Inbox from the app, the Share menu, Siri, Shortcuts or the Action button ("Add to Cecily Tasks"); look at Agenda, today, this week, next week, and later, with your calendars' events, and mark items done there; search; go through every other list, marking items done or moving them to the Trash; see what's to do today on the app's icon; work through the Inbox, filing each item to Tasks, Someday, Notes or the Trash, or marking it done; and open an item to change its title, its notes (shown formatted, edited as Markdown), its details and its subtasks, and to open, add and delete its attachments: photos taken or chosen, documents scanned, and files. Every change on iPhone can be undone, by shaking it or from the bar that says what was just done. Making and changing repeats, areas' and contexts' settings, the weekly review and settings beyond sync are on the Mac.

## Requirements

- macOS 27 or later to run it, and iOS 26 or later for the iPhone app.
- Xcode 27 to build it. Xcode fetches its packages from outside this repository, from GitHub: CecilyKit (shared by the Cecily apps), and Apple's swift-markdown, which reads notes' Markdown for both apps and brings swift-cmark.
- Node.js and npm only to rebuild the notes editor.

## Building

Open `CecilyTasks.xcodeproj` in Xcode, or build from the command line without signing:

```bash
xcodebuild -scheme 'Cecily Tasks' -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -scheme 'Cecily Tasks iPhone' -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

An unsigned build keeps everything on the device: iCloud needs a signed build with its entitlements.

### Signing with your own team

`Signing.xcconfig` is every target's base configuration, and includes `Local.xcconfig` beside it, which Git ignores. Make one with your Apple developer team:

```
DEVELOPMENT_TEAM = <your team ID>
```

The identifiers below belong to the published app, so a build of your own needs its own. Change each to something under your own reverse domain:

| What | Identifier | Where it's set |
| --- | --- | --- |
| The app | `com.ligertwood.cecily.tasks` | `PRODUCT_BUNDLE_IDENTIFIER` in the project |
| The Share extension | `com.ligertwood.cecily.tasks.Share` | the same |
| The tests | `com.ligertwood.cecily.tasks.tests` | the same |
| The App Group, where the store is kept so the Share extension can add to it | `group.com.ligertwood.cecily.tasks` | `CecilyTasks.entitlements`, `CecilyTasksPhone.entitlements`, `Share.entitlements`, `Share-iOS.entitlements` and `StoreFolder.appGroup` |
| The iCloud container | `iCloud.com.ligertwood.cecily.tasks` | `CecilyTasks.entitlements`, `CecilyTasksPhone.entitlements` and `CloudSync.containerID` |

Xcode's automatic signing then registers them for your team.

### iCloud

A debug build, run from Xcode, syncs with the container's Development environment and keeps a store of its own, "Cecily Tasks (Development)" in the App Group's folder, so it never touches a release build's tasks. Before sync can work in a new container, run the app from Xcode once with `-tasks-cloudkit-schema` (in the Cecily Tasks scheme's arguments, unticked): it writes every record type and field into the Development schema and quits. Deploy the schema to Production in CloudKit Console before shipping a release build.

## Tests

```bash
swift test --package-path Packages/TasksCore
xcodebuild test -scheme 'Cecily Tasks' -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
```

TasksCore's tests cover the model, repeats, the lists' rules, capture, export and sync, the last against a stand-in for CloudKit. The app's tests run inside the app, in a store in memory. Swift is formatted with `swift format` and the repository's `.swift-format`:

```bash
swift format lint --strict --recursive --parallel CecilyTasks CecilyTasksTests Share Packages/TasksCore/Sources Packages/TasksCore/Tests
```

GitHub Actions runs all of these on each push to `main` and each pull request (`.github/workflows/tests.yml`). Warnings fail the build.

## The notes editor

Notes are edited in a web view with CodeMirror 6 and ProseMark. Its source is `Editor/src/editor.js`; the bundle the app loads, `CecilyTasks/Notes/editor.js`, is committed, so building the app doesn't need npm. After changing the source or its packages, rebuild the bundle:

```bash
cd Editor && npm ci && npm run build
```

## How it's built

- **App** (`CecilyTasks/`): the Mac app, an AppKit app for macOS 27.0 and later, with SwiftUI where it's the native choice: the inspector, the sheets, Settings' panes, quick entry and the Journal. A folder for each part, and after them a map of what draws each part of each window:
  - `App/`: `main` starts it with `AppDelegate`, which opens the store (`Store`, in the App Group container, with a store of its own for a debug build, which syncs with iCloud's Development environment) and builds the menu bar. `AppModel` is the store the windows share, with its commands in extensions by area (`AppModel+Capture`, `+Filing`, `+Items`, `+Subtasks`, `+Undo` and the others); each window's own state, what's open in it, its selection and its undo manager, is its `WindowState`, which the model refers to. `Notifier` keeps the pending notifications, `LinkApps` the apps that open web and email links, `InFront` which window is in front, `Brand` the app's name and tagline for CecilyKit's About window, and `PreviewRecords` a few made-up records for previews.
  - `MainWindow/`: the main window (`MainWindowController`, a split view), its sidebar (`Sidebar`, an AppKit source list, in the column `SidebarColumn`, in `MainColumns`), toolbar (`MainToolbar`), list column (`ListColumn`, which shows each page in a controller of its own, with the window's sheets, `MainPresentations`) and calendar (`CalendarColumn`, a month that picks the days the window is on, over their events), the weekly review's bar (`ReviewViews`), the welcome sheet, and the backup and export panels.
  - `Lists/`: the list pages, each a `ListPageController` whose `content()` gives its table its parts, with what its rows are worked out from the store (`ListFeed`): `AgendaPage`, `InboxPage`, `ActionsPage` (Tasks), `WaitingPage`, `SomedayPage`, `ReferencePage` (Notes and Meetings), `TrashPage` and `SearchPage`; what the calendar shows its events in: a day to scale (`DayView`), and several days in a list (`EventListView`), under the month that picks them (`MonthGridView`), with each event a block (`DayBlock`, in an `EventBlocksView`); the strip above a page (`StripView`), the filter bar (`FilterBar`), the empty page (`EmptyPage`), and what every list does with its rows (`ListActions`).
  - `Table/`: the item table every list is drawn in: `ItemTableController`, an AppKit table fed by `ItemTableList`, with its rows as AppKit cells (`ItemRowCell`, `EventRowCell`, `HeaderCell`, on `TableRowCell`), their tags (`TagButton`), its context menu (`RowMenu`), dragging and dropping rows (`ItemsDrag`, `DragChip`), editing a row's details on it (`RowDetailEditor`), and `ItemTable`, the same table in SwiftUI.
  - `Overview/`: the Overview, Agenda shown as a board of tiles (`OverviewController`, its columns `BoardColumnView`s, each an item table under its heading or folded to a strip, their rows worked out by `BoardRows`).
  - `Journal/`: the Journal page (`JournalView`), its table (`JournalTable`), an item's journal (`JournalSection`), what they're worked out from (`JournalFeed`), and the days with something in them, for the calendar (`JournalDays`); both are kept up to date by a `JournalWatch`.
  - `ItemWindow/`: an item's or event's window (`ItemWindowController`), the open item (`ItemPage`) and event (`EventPage`), their sections (`SubtasksSection`, `ToRaiseSection`, `MeetingTasksSection`, `AttachmentsSection`), and a journal entry's window.
  - `Inspector/`: an item's window's inspector (`SelectionInspector`, in `Inspector`) and an event's (`EventInspector`), the editors for a detail (`DetailEditor`, `DayEditor`, `RepeatEditor`, `DetailChoices`), and the sheets that ask for one (`DetailSheet`, `NewRecordSheet`, `WaitingForSheet`, `RequiredDetailsSheet`).
  - `Capture/`: quick entry (`QuickEntryView`, in the floating `QuickEntryPanel`, with the system-wide shortcut that opens it), and writing a journal entry in it (`UpdateEntryView`).
  - `Notes/`: the Markdown editor (`MarkdownWebEditor`, a web view, with `EditorPool` keeping one loaded and waiting), its page (`editor.html`, and `editor.js`, built from the top-level `Editor/` folder), and the notes of an item or event in it (`ItemNotes`). Notes being read are drawn by `NotesMarkdown`, in `Shared/`.
  - `Settings/`: the Settings window (`SettingsWindow`, a tab for each pane) and its panes.
  - `Menus/`: the menu bar (`MainMenu`, run and checked by `MenuCommands`), every key (`KeyCommand`) and the card that shows them (`KeyCard`).
  - `Common/`: the app's text roles, its sizes beside CecilyKit's spacing scale, its colours (`Style`, `Tone`), and the small controls every part uses (`DoneTypingField`, a field that saves what's typed when it's done, `FillInList`, `NumberField`).
  - `Sync/`: writing the CloudKit schema from a debug build.
- **What draws each part of the Mac app.** AppKit draws the windows, the lists and the board, and SwiftUI the forms and panels where it's the Mac's own choice. Every SwiftUI view in an AppKit window is hosted by `StoreContent`, which gives it the store, its window's `WindowState` and the rest of its environment.

  | Part | Drawn by | Its data |
  | --- | --- | --- |
  | The main window, its split view, toolbar and sidebar | AppKit (`MainWindowController`, `MainToolbar`, `Sidebar`) | `AppModel`, and the main window's `WindowState` |
  | A list page and its strip | AppKit (a `ListPageController` and its `ItemTableController`; `StripView`, `FilterBar`) | the page's `ListFeed`, worked out from the store; the page gives its rows to its window's state |
  | The calendar | AppKit (`CalendarColumn`: a `DayView`, an `EventListView` and a `MonthGridView`) | the calendars' events, from `CalendarFeed`, the days picked, from `AppModel`, and the days the page has something on, from a `ListFeed` or `JournalDays` |
  | The Overview | AppKit (`OverviewController`, an `ItemTableController` for each column) | `BoardRows`, from its `ListFeed` |
  | The Journal page | SwiftUI (`JournalView`) in AppKit's table (`JournalTable`) | `JournalFeed` |
  | An item's or event's window's inspector | SwiftUI (`SelectionInspector`, `EventInspector`) | what's open in the window, or the subtasks selected in it, read with SwiftData's `@Query` |
  | An item's or event's window | AppKit (`ItemWindowController`), its page SwiftUI (`ItemPage`, `EventPage`) with item tables for its sections | the window's own `WindowState` |
  | A detail's editor on a row, and the sheets | SwiftUI in an AppKit popover or sheet | the store, through `AppModel` |
  | Quick entry | SwiftUI (`QuickEntryView`) in an AppKit panel (`QuickEntryPanel`) | `QuickEntryDraft` |
  | Notes being edited | a web view (`MarkdownWebEditor`) | TasksCore's `NoteDraft` |
  | Settings | AppKit's tabs (`SettingsWindow`), each pane SwiftUI | the store, and the app's defaults |
  | The menu bar | AppKit (`MainMenu`, `MenuCommands`) | the window in front's state, through `AppModel` |

  Every change is a command of `AppModel`, made in the store and registered as one step to undo through TasksCore's `UndoSteps`; what a drop does is TasksCore's (`Clarifier.drop`), for the Mac's lists and board and the iPhone's lists alike.
- **Shared** (`Shared/`): what both apps build: the calendars (`CalendarFeed`), an event's details (`CalendarFeed+Details`, with the invitees' names from Contacts on the Mac, and `EventDetail`, the details each app lists) and its calendar notes as plain text (`EventNotes+PlainText`), `ItemDetails(showing:today:)`, which looks up the title of an item's event, the icon's badge (`IconBadge`), notes drawn from their Markdown (`NotesMarkdown`, read by swift-markdown and set by `NotesText` in the notes' type, `NotesStyle`, which the editor's headings share), and the app's icon (`AppIcon.icon`).
- **iPhone app** (`Phone/`): a separate SwiftUI target for iOS 26.0 and later, iPhone only (on iPad it runs as the iPhone app), with the same bundle ID and data as the Mac app. `PhoneScreens` shows Agenda, the Inbox and More as tabs, with Search and the other lists under More; `PhoneStore` opens the store in the App Group container (`TasksSchema.open(in:)`) with its sync, and adds captured lines; the day it is comes from TasksCore's `TasksDay`, as the Mac's does. `PhoneAgendaView` is Agenda a stop at a time (Today, This Week, Next Week, and Later): the calendars' events when they're shown, then what's scheduled, due and to follow up, marked done with a swipe. `PhoneLists` has Waiting, Tasks, Someday, Notes, Meetings and the Trash, over one `PhoneList`. `IconBadge`, in `Shared/`, keeps how many items are past their due date on the app's icon, on both. `PhoneInboxView` is the Inbox by when items came in. Every item's row swipes the same way (`PhoneSwipe.standard`, in `PhoneSwipes`): to the right to mark it done, and to the left to move it to the Trash, into Actions from the Inbox, Waiting or Someday, or to the list chosen with Move To… (`PhoneMoveToSheet`), or, in the Trash, to put it back. `PhoneItemView` shows an item, with its title edited in place, its notes drawn as text from their Markdown (`NotesMarkdown`, in `Shared/`, keeping lines as typed and showing no pictures) and edited as their source through TasksCore's `NoteDraft`, its attachments opened in Quick Look, deleted, and added from the camera, the document scanner, the photo picker or Files (`PhoneAttachments`, `PhoneCamera`), and its subtasks ticked, added, swiped and dragged; `PhoneEventView` opens an event as the Mac does, with its note's notes and subtasks (the first saved making the note), Join, and its details in a sheet; `PhoneInspector` has its details in a sheet, chosen from TasksCore's `DetailOptions`. `PhoneUndo` makes each change a step of the window's undo manager through TasksCore's `UndoSteps`, with a bar that says what was done. `PhoneNewItemView` makes a new item, with its title and notes, and `PhoneSettingsView` has iCloud sync whether Agenda shows the calendars' events, and how far ahead each shows. `AddToInboxIntent` is the App Intent for Siri, Shortcuts and the Action button.
- **Share Sheet** (`Share/`): an app extension for the Mac and iPhone, embedded in both apps. `ShareInput` reads what was shared (a link, text or a file), `ShareView` shows it with its title to change, and `ShareStore` adds it to the store in the App Group container as an Inbox item. It never syncs: the app picks its saves up when it comes to the front (`AppModel.readOutsideSaves`) and syncs them. It refuses to add anything until the app has moved its store to the App Group.
- **Editor** (`Editor/`): the Markdown editor's page script, `src/editor.js`, and its npm packages (CodeMirror 6 and ProseMark). `npm ci && npm run build` there writes `CecilyTasks/Notes/editor.js`, which is committed.
- **TasksCore** (`Packages/TasksCore/`): logic with no screen, tested with `swift test`.
  - `Model/`: the SwiftData model (`Item`, `Area`, `Context`, `Repetition`, `Attachment`, `Raising`, `ReviewRecord`, `AppSettings`, `ItemDay`, `JournalEntry`), and `ConflictedCopy`, kept on the device only. An `ItemDay` is what was done to one item on one day, on one device: what changed and when, where the item was, and its notes on a day they changed. A `JournalEntry` is an entry in an item's journal, or the day's: something written, or a change to the item, logged as it was made with what each changed detail was set to. Both hold the item's ID rather than the item, so they're kept after the item is deleted. A task's subtasks are its `children`. An item is stored in the list it was put in (`Item.bucket`: Inbox, Actions, Someday or Reference, called Tasks and Notes on screen), and its details decide the rest (`Item.list`): trashed (`trashedAt`), it's in the Trash; in Actions with someone it's waiting for, it's in Waiting. Anything in Reference is a note; one linked to a calendar series is a meeting, which has nothing under it, and a task from a meeting links to it with `fromMeeting`, apart from the task it's under. `TasksSchema.bringAcross` moves items stored in Waiting or the Trash by earlier versions into their lists on launch. `AreasAndContexts` renames, orders, hides and deletes areas and contexts, and gives items one by its name, made if there's none, with the undo that deletes what was made. `ItemEditing` says which details each list's items have, how items sit in the tree (`project`, the task an item is under; `depth`, `ancestors`, `descendants`), makes new items and subtasks, and sets details. `Shared`: what several items have for one detail, for the combined inspector. `DetailOptions`: the choices offered for a detail chosen from a list, and the details' names for undo and New…, for both apps' inspectors. `RequiredDetails`: the details an item must have in each list and each detail's default for new items, kept in `AppSettings`. `StoreFolder`: the store's folder in the App Group container, and the one-time copy into it.
  - `Attachments/`: `AttachedFile`, a file to keep as an attachment, read with its type and refused over 50 MB (several at once with their thumbnails, and what's said about the ones that couldn't be), named for when a photo was taken or a page scanned, attaching it to an item, and putting a deleted one back (`Attachment.Kept`); `Thumbnail`, a file's thumbnail from Quick Look, and an image made smaller to show.
  - `Capture/`: `CaptureParser` reads quick-capture text and its tokens; `Capture` adds it to the Inbox, one item per line, or for quick entry one item with its first line the title and the rest notes, in the list or under the task chosen, with the details chosen for it over its defaults (`CaptureDetails`); `SharedItem` makes an Inbox item from what the Share Sheet was given.
  - `Clarify/`: `ClarifyOutcome`, where an item is filed and what's filled in; `Clarifier`, which files an item and undoes it, and `Decisions`, a task's Someday and Drop, hiding, and making subtasks by dragging, undone the same way (an undo holds the earlier fields of each record it changed, and once settled how the change left them, so undoing puts back only what's still as it left them; it can say how they are now, for redo); `UndoSteps`, which registers undos with an `UndoManager` for both apps; and `Moving`, moving items between lists by the lists' rules (`Clarifier.move`), and what can wait for someone (`Item.canWait`).
  - `Lists/`: `DayRun`, days in a row, as they're picked in the calendar; `EmptyWords`, what each empty screen says, a set for each weekday and for Saturday and Sunday in each season, chosen by the day; `RowValue`, what an item's row shows, as plain values, and a tile's on the Overview; `RowBudget`, which of a row's details each kind of list shows (planned work, what's still to plan, reference), on its title's line and the line under it; `TileDetails`, which details a tile shows first in each column, and their short tags; `RowTags`, which details an item has to show, with `RowTag` and `ItemDetails`, an item's details as tags, a near day in a word ("Today", "Wed"), and the fields' and lists' names; `TrashList`, what's in the Trash, Put Back, Empty Trash and deleting after 30 days; `DayBoundary`, when each day starts (04:00 unless set otherwise); `ListRules`, what puts an item in a list on a given day: hidden until a later day, stalled (a task with subtasks, none of them a next step), and in Actions (every action, waiting or starting later included, and those ready now); `ListRows`, a list's items as rows with subtasks under their task (those open or done today), a list's order (`Item.inListOrder`, `Item.putInOrder`) and grouping by area; `Timeline`, Agenda's stops, where each item is on them, each stop's parts, and the next four weeks for the weekly review; `CalendarEvents`, a calendar's events (`CalendarEvent`, `CalendarReach`) and which stops they're on, the meeting note an event's series is linked to, the repeating series to choose from, and linking and New Note as decisions that can be undone (`AgendaEvents`); `ActionsList`, Actions' groups (by context, project, area, who each is for, or none), which the Inbox and Someday can be grouped by too, filters (`ActionsFilter`: time, energy, due within a week and context, and the details a new action starts with under them) and the weekly review's unchanged actions; `WaitingList`, Waiting's groups, with Nudge and Take Back; `SomedayList`, Someday's groups, with Activate; `EventLocation`, an event's location without its rooms' names or its meeting's service and link; `ReferenceList`, Reference's groups by area and project.
  - `Export/`: `FullExport`, everything as a folder (the records as JSON, attachments as files, and Markdown), and restoring it in place of what's in the store; `MarkdownExport`, an item or a list as Markdown, and a task's open subtasks as a checklist.
  - `Notes/`: `NoteDraft`, an item's notes as Markdown being edited, saved two seconds after typing stops, when the editor loses the cursor, before a sync and when the editor goes, which can make its item on the first save; what the editor types comes in through `typed(_:)`, kept apart from what views watch, so a keystroke redraws nothing. `MarkdownText`, notes' Markdown as one line of plain words, for a row's preview and search; `NoteLink`, links in notes to items and areas, the ones to offer and their current titles.
  - `Lists/ToRaise`: what a meeting's To Raise list shows, and `Raisings`, which raises items at meetings, ticks them, and arranges the list, each with its undo.
  - `Lists/ListSelection`: a list's selection as its rows change. `Lists/HeldRows`: rows held where they showed (`HeldPlaces`).
  - `Lists/Overview`: which of the Overview's columns each item is in, the furthest along of those it's in. `Clarify/MoveSteps`: the one rule for every move, the steps that put an item in a list, on Agenda's Today or in a column, and making them, each with its undo. `Clarify/NoteTree`: keeps what's under a note in Reference a note, as items go under others and move between lists, and as the store opens.
  - `Search/ItemSearch`: finding items by the starts of the words in their titles, notes, attachments' names and who they're for or waiting for, with filters, grouped by list, and calendar events by their titles; `RecentSearches`, the last searches.
  - `Search/SearchIndex`: a full-text index (SQLite FTS5) of the store's words, kept on the device beside the store and worked out from it, which search and the lists' filters read; `SearchIndexing` keeps it current after each save, away from the main thread. Both apps' search reads it.
  - `Notify/NotificationPlan`: the notifications wanted from the items and the settings, soonest first, at most 60, and the weekly review's reminders.
  - `Review/WeeklyReview`: the weekly review: the lists in it (`ReviewList`), the review open, starting, ticking and finishing, whether it's missed, and when the reminder comes.
  - `History/HistoryRecorder`: keeps each item's `ItemDay` records and logged `JournalEntry`s, from the store's change history: what this device's saves changed in each item on each day, and in each save, leaving out sync's writes, the app's upkeep (named with `ModelContext.asUpkeep`: restoring a backup, the store's upkeep as it opens, deleting what's been in the Trash for 30 days) and its own saves. How far it's read, and the device's ID in its records, are a `HistoryState` kept in the store and not synced. `History/HistoryRecording`, which each app starts with its store, records a second after each save, and at once when the app asks, as it comes to the front and as it goes. The first time it runs on a store, it copies every item's notes, for later days' to be compared with.
  - `Journal/Journal`: writes an entry about an item or the day, and reads a day's or an item's journal: entries close together on one device as one, what each detail was before, and the lines added to and taken out of the notes on each day.
  - `Repeat/`: `LocalDate`, a calendar day with no time or time zone, with day and month arithmetic; `Recurrence`, a repeat on a schedule, read from and written as an RRULE (`FREQ` daily to yearly, `INTERVAL`, `BYDAY` with ordinals, `BYMONTHDAY`, `BYMONTH`, `BYSETPOS`, `COUNT`, `UNTIL`, `WKST`); `Occurrences`, the dates a rule falls on, period by period; `RepeatRule`, the two repeat modes (on a schedule, or after completion), show early, end date and remaining count, and the next copy's date; `RepeatCopies`, the next copy a repeating item makes when it's done, taken back when it's opened again, with `Clarifier.toggleDone` and `Item.setRepeat`, and skipping a copy and changing the rule for this one or all upcoming (`RepeatCopies.skip`, `RepeatCopies.change`); `RepeatChoices`, a rule as the repeat form's choices and back, the rule in words, its next dates and its first date, and a rule pinned to a copy's day.
  - `Sync/`: sync with the private iCloud database. `SyncState` tracks each record's server values and pending fields, and settles conflicts field by field; a list that only grows (a review's `stepsDone`, a `SyncField` marked merged) takes what arrives added to what's here, even while its own change waits to be sent. `TasksSync` reads local edits from SwiftData's history and writes what arrives. `CloudKitSyncEngine` runs `CKSyncEngine`, and `CloudKitSchema` codes records. `MemoryServer` stands in for iCloud in tests. `OutsideSaves` notices what the extensions saved, by their author name.

## Licence

The code is under the MIT licence in [LICENSE](LICENSE). The Cecily name, mark and icons aren't: see [NOTICE](NOTICE). The notes editor and the iPhone app use open-source packages listed, with their copyright lines, in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Issues

Bug reports and ideas are welcome as issues; pull requests aren't accepted. See [CONTRIBUTING.md](CONTRIBUTING.md), and [SECURITY.md](SECURITY.md) for reporting a security problem.
