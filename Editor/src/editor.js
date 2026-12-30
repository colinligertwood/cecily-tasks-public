// The Markdown editor Cecily Tasks shows in a web view: CodeMirror 6 with ProseMark, which hides
// Markdown's symbols except where the cursor is, and draws bullets and task boxes in their place.
// The text is never changed by showing it: what's stored is what was typed.
//
// The app talks to it through `window.cecily` (setText, getText, setTheme, setPlaceholder, setSubmitsOnReturn, focus,
// format, selectAll, find, and the answers below) and hears back through the `cecily` message handler:
// {type: "ready"}, {type: "change", text}, {type: "focus"}, {type: "blur"}, {type: "escape"}, {type: "submit"}
// and {type: "openLink", url}; {type: "findLinks", id, query}, answered by
// `linksFound`; {type: "resolveLinks", urls}, answered by `setLinkTitles`; and once
// `setTakesFiles(true)`, {type: "files", files: [{name, type, size, data}]}.
//
// Links to items and areas are `cecily-tasks://item/<id>` and `cecily-tasks://area/<id>`. Typing
// `[[` offers them by title, and each shows its target's current title, dimmed when the target is
// gone. A web address pasted over selected text makes the text a link to it.
// Files pasted or dropped into the notes go to the app, to be kept beside the text, not in it:
// each file's contents as base64, or none when it's bigger than the app keeps.
//
// Its keys are the Mac's own text-editing keys, not a code editor's. Finding is CodeMirror's, in a
// find bar of its own at its top, run by the app's Edit ▸ Find commands through `find`.
// Set to submit on Return, as a field on a form, Return and Command-Return send {type: "submit"},
// unless suggestions are open, and Shift-Return does what Return does in the notes.

import { EditorView, placeholder, Decoration, WidgetType, ViewPlugin, drawSelection, keymap, dropCursor, runScopeHandlers } from "@codemirror/view"
import { EditorState, Annotation, Compartment, StateField, StateEffect, RangeSetBuilder, Prec, countColumn } from "@codemirror/state"
import { markdown, insertNewlineContinueMarkup } from "@codemirror/lang-markdown"
import { syntaxHighlighting, HighlightStyle, indentUnit, getIndentUnit, syntaxTree } from "@codemirror/language"
import { GFM } from "@lezer/markdown"
import { tags } from "@lezer/highlight"
import { history, historyKeymap, standardKeymap, indentWithTab, selectAll, insertNewlineAndIndent, indentMore, indentLess } from "@codemirror/commands"
import { autocompletion, completionKeymap, completionStatus } from "@codemirror/autocomplete"
import { search, openSearchPanel, closeSearchPanel, findNext, findPrevious, setSearchQuery, getSearchQuery, SearchQuery } from "@codemirror/search"

// The find bar, at the top of the notes: a field, Previous and Next, Match Case and Done. Typing
// shows every match, Return finds the next and Shift-Return the previous, and Escape or Done
// closes it, putting the cursor back in the text.
function findBar(view) {
  const element = (tag, properties, ...children) => {
    const made = Object.assign(document.createElement(tag), properties)
    made.append(...children)
    return made
  }
  const query = () => getSearchQuery(view.state)
  const field = element("input", { type: "search", name: "search", placeholder: "Find", value: query().search, className: "cm-textfield" })
  field.setAttribute("main-field", "true")
  const matchCase = element("input", { type: "checkbox", name: "case", checked: query().caseSensitive })
  const setQuery = () => {
    const now = query()
    if (now.search === field.value && now.caseSensitive === matchCase.checked) return
    view.dispatch({ effects: setSearchQuery.of(new SearchQuery({ ...now, search: field.value, caseSensitive: matchCase.checked })) })
  }
  const button = (title, run) => element("button", { type: "button", className: "cm-button", onclick: run }, title)
  field.addEventListener("input", setQuery)
  matchCase.addEventListener("change", setQuery)
  field.addEventListener("keydown", (event) => {
    if (event.key === "Enter") {
      event.preventDefault()
      setQuery()
      ;(event.shiftKey ? findPrevious : findNext)(view)
    } else if (event.key === "Escape") {
      event.preventDefault()
      closeSearchPanel(view)
    }
  })
  const dom = element(
    "div", { className: "cm-search cm-find-bar" },
    field,
    button("Previous", () => findPrevious(view)),
    button("Next", () => findNext(view)),
    element("label", {}, matchCase, "Match Case"),
    element("span", { className: "cm-find-bar-space" }),
    button("Done", () => closeSearchPanel(view)),
  )
  return {
    dom,
    top: true,
    mount() {
      field.focus()
      field.select()
    },
    update(update) {
      const now = getSearchQuery(update.state)
      if (now.search !== field.value) field.value = now.search
      if (now.caseSensitive !== matchCase.checked) matchCase.checked = now.caseSensitive
    },
  }
}
import {
  prosemarkMarkdownSyntaxExtensions, clickLinkHandler, generalSyntaxHighlights, baseTheme, codeFenceTheme, markdownTags,
  defaultHideExtensions, defaultFoldableSyntaxExtensions, revealBlockOnArrowExtension, clickLinkExtension, defaultClickLinkHandler,
  fixedTabWidthExtension, softIndentExtension, codeBlockDecorationsExtension, prosemarkMarkdownFormattingKeymap,
} from "@prosemark/core"

const started = performance.now()

function post(message) {
  window.webkit?.messageHandlers?.cecily?.postMessage(message)
}

// The Markdown's text styles, in place of ProseMark's, its headings smaller than the item's title
// above them, the first two sized by the app's theme (`setTheme`). The rest of the look is in
// editor.html.
const highlights = syntaxHighlighting(HighlightStyle.define([
  { tag: tags.heading1, fontSize: "var(--heading1-size, 1.1em)", fontWeight: "600" },
  { tag: tags.heading2, fontSize: "var(--heading2-size, 1.05em)", fontWeight: "600" },
  { tag: tags.heading3, fontWeight: "600" },
  { tag: [tags.heading4, tags.heading5, tags.heading6], fontWeight: "600", color: "var(--secondary)" },
  { tag: markdownTags.headerMark, color: "var(--pm-header-mark-color)", fontWeight: "400" },
  { tag: tags.strong, fontWeight: "bold" },
  { tag: tags.emphasis, fontStyle: "italic" },
  { tag: tags.strikethrough, textDecoration: "line-through", color: "var(--secondary)" },
  { tag: [tags.meta, tags.comment, markdownTags.listMark, markdownTags.escapeMark], color: "var(--pm-muted-color)" },
  { tag: markdownTags.linkURL, color: "var(--pm-link-color)", cursor: "pointer" },
]))

// Each heading's line, marked with its level (cm-heading-1 to cm-heading-6), so the page can give
// it room above. Only the lines on screen are marked.
const headingLines = ViewPlugin.fromClass(
  class {
    constructor(view) {
      this.decorations = this.mark(view)
    }

    update(update) {
      if (update.docChanged || update.viewportChanged || syntaxTree(update.startState) !== syntaxTree(update.state)) {
        this.decorations = this.mark(update.view)
      }
    }

    mark(view) {
      const builder = new RangeSetBuilder()
      for (const { from, to } of view.visibleRanges) {
        syntaxTree(view.state).iterate({
          from,
          to,
          enter: (node) => {
            const level = /^(?:ATXHeading|SetextHeading)(\d)$/.exec(node.name)?.[1]
            if (!level) return
            const start = view.state.doc.lineAt(node.from).from
            builder.add(start, start, Decoration.line({ class: `cm-heading-line cm-heading-${level}` }))
          },
        })
      }
      return builder.finish()
    }
  },
  { decorations: (plugin) => plugin.decorations },
)

// Each done task's words, from the first after its checkbox to the line's end, marked so only
// they're struck through, not the space before them. Only the lines on screen are marked.
// Marks each numbered list item's number, so it can be given a bullet's room.
const numberMarks = ViewPlugin.fromClass(
  class {
    constructor(view) {
      this.decorations = this.mark(view)
    }

    update(update) {
      if (update.docChanged || update.viewportChanged || syntaxTree(update.startState) !== syntaxTree(update.state)) {
        this.decorations = this.mark(update.view)
      }
    }

    mark(view) {
      const builder = new RangeSetBuilder()
      for (const { from, to } of view.visibleRanges) {
        syntaxTree(view.state).iterate({
          from,
          to,
          enter: (node) => {
            if (node.name === "ListMark" && node.node.parent?.parent?.name === "OrderedList") {
              builder.add(node.from, node.to, Decoration.mark({ class: "cm-number-mark" }))
            }
          },
        })
      }
      return builder.finish()
    }
  },
  { decorations: (plugin) => plugin.decorations },
)

const doneTaskWords = ViewPlugin.fromClass(
  class {
    constructor(view) {
      this.decorations = this.mark(view)
    }

    update(update) {
      if (update.docChanged || update.viewportChanged || syntaxTree(update.startState) !== syntaxTree(update.state)) {
        this.decorations = this.mark(update.view)
      }
    }

    mark(view) {
      const builder = new RangeSetBuilder()
      const { doc } = view.state
      for (const { from, to } of view.visibleRanges) {
        syntaxTree(view.state).iterate({
          from,
          to,
          enter: (node) => {
            if (node.name !== "TaskMarker" || !/\[[xX]\]/.test(doc.sliceString(node.from, node.to))) return
            const line = doc.lineAt(node.from)
            let start = node.to
            while (start < line.to && /\s/.test(doc.sliceString(start, start + 1))) start++
            if (start < line.to) builder.add(start, line.to, Decoration.mark({ class: "cm-task-done" }))
          },
        })
      }
      return builder.finish()
    }
  },
  { decorations: (plugin) => plugin.decorations },
)

const fromApp = Annotation.define()
const placeholderSetting = new Compartment()
const submitSetting = new Compartment()

// Moves the keyboard to the next control in the window, or with `backward` the one before, as Tab
// does between a window's controls.
function moveFocus(backward) {
  post({ type: "moveFocus", backward })
  return true
}

// Control-Tab and Shift-Control-Tab move the keyboard on, out of the editor, as they do from a Mac
// text view whose Tab indents.
const controlTab = Prec.highest(keymap.of([
  { key: "Ctrl-Tab", run: () => moveFocus(false), shift: () => moveFocus(true) },
]))

// Return and Tab as a field on a form has them: Return and Command-Return submit, unless
// suggestions are open, which take Return themselves, and Shift-Return continues a list, or starts
// a new line; Tab and Shift-Tab move the keyboard to the next or previous control, and
// Option-Tab and Shift-Option-Tab indent and outdent, as Tab does in the notes.
const submitOnReturn = Prec.highest(keymap.of([
  {
    key: "Tab",
    run: (view) => (completionStatus(view.state) === "active" ? false : moveFocus(false)),
    shift: () => moveFocus(true),
  },
  {
    key: "Alt-Tab",
    run: (view) => listIndentRefused(view) || indentMore(view),
    shift: (view) => indentLess(view),
  },
  {
    key: "Enter",
    run: (view) => {
      if (completionStatus(view.state) === "active") return false
      post({ type: "submit" })
      return true
    },
    shift: (view) => insertNewlineContinueMarkup(view) || insertNewlineAndIndent(view),
  },
  {
    key: "Mod-Enter",
    run: () => {
      post({ type: "submit" })
      return true
    },
  },
]))

// Questions for the app, each answered by its id.
let lastRequest = 0
const waiting = new Map()

function ask(message) {
  const id = ++lastRequest
  return new Promise((resolve) => {
    waiting.set(id, resolve)
    post({ ...message, id })
  })
}

function answer(id, value) {
  waiting.get(id)?.(value)
  waiting.delete(id)
}

// Items and areas offered after `[[`, found by the app. Choosing one replaces the `[[` and what was
// typed after it, and the `]]` the editor closed it with, by a link to it.
function itemLinks(context) {
  const typed = context.matchBefore(/\[\[[^\]\n]*$/)
  if (!typed) return null
  return ask({ type: "findLinks", query: typed.text.slice(2) }).then((targets) => ({
    from: typed.from + 2,
    filter: false,
    options: targets.map((target) => ({
      label: target.title,
      detail: target.place,
      apply(view, _completion, from, to) {
        const end = view.state.sliceDoc(to, to + 2) === "]]" ? to + 2 : to
        view.dispatch({ changes: { from: from - 2, to: end, insert: target.markdown }, selection: { anchor: from - 2 + target.markdown.length } })
      },
    })),
  }))
}

const itemLinkPattern = /cecily-tasks:\/\/(?:item|area)\/[0-9A-Fa-f-]{36}/g

// The current title of each item or area linked to, and whether it's gone, by link URL.
const setLinkTitles = StateEffect.define()
const linkTitles = StateField.define({
  create: () => ({}),
  update(titles, transaction) {
    for (const effect of transaction.effects) if (effect.is(setLinkTitles)) titles = { ...titles, ...effect.value }
    return titles
  },
})

let asked = new Set()

// Asks the app for the titles of the links it hasn't been asked about, or of every link.
function resolveLinks(state, everything = false) {
  if (everything) asked = new Set()
  const urls = [...new Set(state.doc.toString().match(itemLinkPattern) ?? [])].filter((url) => !asked.has(url))
  if (urls.length === 0) return
  urls.forEach((url) => asked.add(url))
  post({ type: "resolveLinks", urls })
}

class LinkTitle extends WidgetType {
  constructor(text, isGone, url) {
    super()
    this.text = text
    this.isGone = isGone
    this.url = url
  }

  eq(other) {
    return other.text === this.text && other.isGone === this.isGone && other.url === this.url
  }

  toDOM() {
    const span = document.createElement("span")
    span.className = this.isGone ? "cm-item-link cm-item-link-gone" : "cm-item-link"
    span.textContent = this.text
    span.dataset.url = this.url
    return span
  }

  ignoreEvent() {
    return false
  }
}

// Each link to an item or area away from the cursor shows its target's current title.
function itemLinkDecorations(state) {
  const titles = state.field(linkTitles)
  const builder = new RangeSetBuilder()
  syntaxTree(state).iterate({
    enter(node) {
      if (node.name !== "Link") return
      let labelFrom = null
      let labelTo = null
      let url = null
      for (let child = node.node.firstChild; child; child = child.nextSibling) {
        if (child.name === "LinkMark") {
          const mark = state.sliceDoc(child.from, child.to)
          if (mark === "[") labelFrom = child.to
          else if (mark === "]") labelTo = child.from
        } else if (child.name === "URL") {
          url = state.sliceDoc(child.from, child.to)
        }
      }
      const target = url && titles[url]
      const touched = state.selection.ranges.some((range) => range.from <= node.to && range.to >= node.from)
      if (target && !touched && labelFrom !== null && labelTo !== null && labelTo > labelFrom) {
        const text = target.title || state.sliceDoc(labelFrom, labelTo)
        builder.add(labelFrom, labelTo, Decoration.replace({ widget: new LinkTitle(text, target.isGone, url) }))
      }
      return false
    },
  })
  return builder.finish()
}

const itemLinkTitles = StateField.define({
  create: itemLinkDecorations,
  update(decorations, transaction) {
    const changed =
      transaction.docChanged ||
      transaction.selection ||
      transaction.effects.some((effect) => effect.is(setLinkTitles)) ||
      syntaxTree(transaction.state) !== syntaxTree(transaction.startState)
    return changed ? itemLinkDecorations(transaction.state) : decorations
  },
  provide: (field) => EditorView.decorations.from(field),
})

// Losing the cursor tells the app, which saves what's been typed.
const listItem = /^(\s*)([-*+]|\d+[.)])([ \t]+|$)/

// The column a list item's text starts at, as Markdown reads it.
function contentColumn(item, tabSize) {
  const markerEnd = countColumn(item[1] + item[2], tabSize)
  const spaces = item[3].length
  return markerEnd + (spaces >= 1 && spaces <= 4 ? spaces : 1)
}

// The column the text of the nearest list item above `lineNumber` starts at, or null when the
// lines above it aren't part of a list.
function itemAboveContentColumn(state, lineNumber) {
  for (let number = lineNumber - 1; number >= 1; number--) {
    const text = state.doc.line(number).text
    const item = listItem.exec(text)
    if (item) return contentColumn(item, state.tabSize)
    if (text.trim() !== "" && !/^\s/.test(text)) return null
  }
  return null
}

// WORKAROUND: neither CodeMirror nor ProseMark limits how far Tab indents a list item. Their Tab
// (`indentWithTab`) adds a tab to any line, so a list item can be indented past where Markdown
// reads it as a list item, and it becomes text of the item above. This keymap runs ahead of theirs
// and refuses that Tab, reading list items with its own pattern (`listItem`) rather than the
// parser's. Remove it if either editor learns to keep list items in their list.
//
// Tab on a list item indents it at most one level deeper than the list item above it, and not at
// all when there's none. Tab that doesn't indent does nothing else.
// Whether indenting would put a list item deeper than one level below the item above it, which
// Markdown would read as the text above's; then the indent does nothing.
function listIndentRefused(view) {
  const { state } = view
  for (const range of state.selection.ranges) {
    const line = state.doc.lineAt(range.from)
    const item = listItem.exec(line.text)
    if (!item) continue
    const indented = countColumn(item[1], state.tabSize) + getIndentUnit(state)
    const above = itemAboveContentColumn(state, line.number)
    if (above === null || indented >= above + 4) return true
  }
  return false
}

const listIndent = Prec.high(keymap.of([{ key: "Tab", run: listIndentRefused }]))

const reportBlur = EditorView.domEventHandlers({
  focus() {
    post({ type: "focus" })
  },
  blur() {
    post({ type: "blur" })
  },
})

// The Mac's automatic replacements, such as a curly quote for a straight one, made by the editor in
// place of WebKit: WebKit's own is cancelled, and the same change is made once WebKit has finished
// with the key that was typed, with the cursor kept where it is in the text.
const automaticReplacements = EditorView.domEventHandlers({
  beforeinput(event, view) {
    if (event.inputType !== "insertReplacementText" || view.composing || !view.state.selection.main.empty) return false
    const insert = event.dataTransfer?.getData("text/plain")
    const [target] = event.getTargetRanges()
    if (!insert || !target) return false
    const range = document.createRange()
    range.setStart(target.startContainer, target.startOffset)
    range.setEnd(target.endContainer, target.endOffset)
    const replaced = range.toString()
    const from = view.posAtDOM(target.startContainer, target.startOffset)
    const to = from + replaced.length
    // The editor's state once it has read what was typed, which it does before this runs.
    let typed = null
    Promise.resolve().then(() => (typed = view.state))
    setTimeout(() => {
      const { state } = view
      if (state.sliceDoc(from, to) !== replaced) return
      const changes = state.changes({ from, to, insert })
      const selection = (typed && typed.doc.eq(state.doc) ? typed : state).selection
      view.dispatch({ changes, selection: selection.map(changes, 1), userEvent: "input.type" })
    })
    return true
  },
})

// The keys of the formatting commands the app's Format menu runs, as the editor's keymap has them.
const formatKeys = {
  bold: { key: "b" },
  italic: { key: "i" },
  code: { key: "`" },
  link: { key: "k" },
  strikethrough: { key: "x", shiftKey: true },
}

// Escape that nothing in the editor takes (open suggestions, search, several selections) takes the
// cursor out of the text, and goes to the app, to take the keyboard from the editor, or close or
// cancel what holds it.
const passEscape = Prec.lowest(keymap.of([{
  key: "Escape",
  run: (view) => {
    view.contentDOM.blur()
    post({ type: "escape" })
    return true
  },
}]))

// A click beside or below the text, on the editor's box around it or the page, puts the cursor at
// the nearest place in the text, as a click in a text view's empty space does: the end, below the
// last line. Clicks on the text, and in the find bar, are the editor's own, as is any click the
// editor has already handled, such as one on a task's box, which is redrawn as it's ticked.
document.addEventListener("mousedown", (event) => {
  if (event.defaultPrevented || event.button !== 0 || !(event.target instanceof Element)) return
  if (event.target.closest(".cm-content") || event.target.closest(".cm-panels")) return
  event.preventDefault()
  const at = view.posAtCoords({ x: event.clientX, y: event.clientY }, false)
  view.focus()
  view.dispatch({ selection: { anchor: at ?? view.state.doc.length }, scrollIntoView: true })
})

// A click on a link to an item or area opens it, unless it's gone.
const clickItemLinks = Prec.highest(
  EditorView.domEventHandlers({
    mousedown(event) {
      const link = event.target instanceof Element ? event.target.closest(".cm-item-link") : null
      if (!link) return false
      event.preventDefault()
      if (!link.classList.contains("cm-item-link-gone")) post({ type: "openLink", url: link.dataset.url })
      return true
    },
  }),
)

function isWebAddress(text) {
  if (!text || /\s/.test(text.trim())) return false
  try {
    const url = new URL(text.trim())
    return (url.protocol === "http:" || url.protocol === "https:") && url.host !== ""
  } catch {
    return false
  }
}

let takesFiles = false
const largestFile = 50 * 1024 * 1024

function readFile(file) {
  return new Promise((resolve) => {
    const base = { name: file.name || "Pasted file", type: file.type, size: file.size, data: null }
    if (file.size > largestFile) return resolve(base)
    const reader = new FileReader()
    reader.onload = () => resolve({ ...base, data: String(reader.result).replace(/^data:[^,]*,/, "") })
    reader.onerror = () => resolve(base)
    reader.readAsDataURL(file)
  })
}

function sendFiles(event, fileList) {
  const files = [...(fileList ?? [])]
  if (!takesFiles || files.length === 0) return false
  event.preventDefault()
  Promise.all(files.map(readFile)).then((read) => post({ type: "files", files: read }))
  return true
}

const fileDrops = EditorView.domEventHandlers({
  paste(event) {
    return sendFiles(event, event.clipboardData?.files)
  },
  drop(event) {
    return sendFiles(event, event.dataTransfer?.files)
  },
})

// A web address pasted over selected text makes the text a link to it.
const pasteWebLinks = EditorView.domEventHandlers({
  paste(event, view) {
    const text = event.clipboardData?.getData("text/plain")
    const selection = view.state.selection.main
    if (selection.empty || !isWebAddress(text)) return false
    event.preventDefault()
    const link = `[${view.state.sliceDoc(selection.from, selection.to)}](${text.trim()})`
    view.dispatch({ changes: { from: selection.from, to: selection.to, insert: link }, selection: { anchor: selection.from + link.length } })
    return true
  },
})

// ProseMark's basic setup, without CodeMirror's folding: no gutter of arrows, and no keys, to fold
// headings and lists. ProseMark's own foldable syntax, which draws bullets and boxes in place of
// their Markdown, stays. Its keys are the Mac's standard text-editing keys, with undo, the
// suggestions', ProseMark's formatting keys and Tab to indent; none of a code editor's: no moving
// or copying lines, no several cursors, no comments, no brackets typed in pairs or matched, and
// no search of its own.
const notesSetup = [
  defaultHideExtensions,
  defaultFoldableSyntaxExtensions,
  // Only the arrow keys of ProseMark's reveal on moving up and down: its rule for other one-line
  // moves, for Vim's keys, also moved a match the find selected onto the Markdown before it.
  revealBlockOnArrowExtension[0],
  clickLinkExtension,
  defaultClickLinkHandler,
  fixedTabWidthExtension,
  softIndentExtension,
  codeBlockDecorationsExtension,
  history(),
  dropCursor(),
  autocompletion(),
  keymap.of([
    ...prosemarkMarkdownFormattingKeymap,
    ...standardKeymap,
    ...historyKeymap,
    ...completionKeymap,
    indentWithTab,
  ]),
  EditorView.lineWrapping,
]

const view = new EditorView({
  parent: document.getElementById("editor"),
  state: EditorState.create({
    doc: "",
    extensions: [
      markdown({ extensions: [GFM, prosemarkMarkdownSyntaxExtensions] }),
      notesSetup,
      drawSelection(),
      listIndent,
      highlights,
      headingLines,
      doneTaskWords,
      numberMarks,
      generalSyntaxHighlights,
      baseTheme,
      codeFenceTheme,
      indentUnit.of("\t"),
      placeholderSetting.of([]),
      submitSetting.of([]),
      controlTab,
      search({ top: true, createPanel: findBar }),
      clickLinkHandler.of((url) => post({ type: "openLink", url })),
      EditorState.languageData.of(() => [{ autocomplete: itemLinks }]),
      linkTitles,
      itemLinkTitles,
      fileDrops,
      pasteWebLinks,
      clickItemLinks,
      automaticReplacements,
      reportBlur,
      passEscape,
      EditorView.contentAttributes.of({ "aria-label": "Notes", autocapitalize: "sentences", autocorrect: "on", spellcheck: "true" }),
      EditorView.updateListener.of((update) => {
        if (update.docChanged && !update.transactions.some((transaction) => transaction.annotation(fromApp))) {
          post({ type: "change", text: update.state.doc.toString() })
        }
        if (update.docChanged) resolveLinks(update.state)
      }),
    ],
  }),
})

window.cecily = {
  /// Replaces only the part of the text that differs, so the cursor and selection stay where they are around it.
  setText(text) {
    const shown = view.state.doc.toString()
    if (text === shown) return
    const shorter = Math.min(shown.length, text.length)
    let start = 0
    while (start < shorter && shown.charCodeAt(start) === text.charCodeAt(start)) start++
    let end = 0
    while (end < shorter - start && shown.charCodeAt(shown.length - 1 - end) === text.charCodeAt(text.length - 1 - end)) end++
    view.dispatch({
      changes: { from: start, to: shown.length - end, insert: text.slice(start, text.length - end) },
      annotations: fromApp.of(true),
    })
    resolveLinks(view.state, true)
  },
  getText() {
    return view.state.doc.toString()
  },
  /// Colours, as CSS, the body text's size in points, whether the first line is a title, and whether
  /// it's set as a field, inset from the edges of the box around it.
  setTheme(theme) {
    const root = document.documentElement.style
    for (const name of ["label", "secondary", "dimmed", "accent", "selection", "separator", "fill"]) {
      if (theme[name]) root.setProperty(`--${name}`, theme[name])
    }
    if (theme.fontSize) root.setProperty("--font-size", `${theme.fontSize}px`)
    for (const level of [1, 2]) {
      const size = theme[`heading${level}`]
      if (size) root.setProperty(`--heading${level}-size`, `${size}em`)
    }
    document.getElementById("editor").classList.toggle("title-line", !!theme.titleLine)
    document.documentElement.classList.toggle("field", !!theme.field)
  },
  /// What shows while there's no text, or nothing for an empty string.
  setPlaceholder(text) {
    view.dispatch({ effects: placeholderSetting.reconfigure(text ? placeholder(text) : []) })
  },
  /// Whether Return submits, as in a field on a form, rather than starting a new line.
  setSubmitsOnReturn(value) {
    view.dispatch({ effects: submitSetting.reconfigure(value ? submitOnReturn : []) })
  },
  focus() {
    view.focus()
  },
  /// Runs one of Edit ▸ Find's commands: "find" shows the find bar with the cursor in its field,
  /// "next" and "previous" find the next or previous match, and "useSelection" finds what's
  /// selected.
  find(action) {
    switch (action) {
      case "find":
        openSearchPanel(view)
        break
      case "next":
        findNext(view)
        break
      case "previous":
        findPrevious(view)
        break
      case "useSelection": {
        const { from, to } = view.state.selection.main
        if (from === to) break
        const query = getSearchQuery(view.state)
        view.dispatch({
          effects: setSearchQuery.of(new SearchQuery({ ...query, search: view.state.sliceDoc(from, to) })),
        })
        break
      }
    }
  },
  /// Runs a Format menu command (bold, italic, code, link or strikethrough) as its key does.
  format(name) {
    const binding = formatKeys[name]
    if (!binding) return
    view.focus()
    runScopeHandlers(view, new KeyboardEvent("keydown", { ...binding, metaKey: true }), "editor")
  },
  /// Selects all the notes, whether or not every line is drawn.
  selectAll() {
    view.focus()
    selectAll(view)
  },
  /// Whether files pasted or dropped go to the app.
  setTakesFiles(value) {
    takesFiles = value
  },
  /// The items and areas found for a `findLinks` question: [{title, place, markdown}].
  linksFound(id, targets) {
    answer(id, targets)
  },
  /// Links' targets as they are now: {url: {title, isGone}}.
  setLinkTitles(titles) {
    view.dispatch({ effects: setLinkTitles.of(titles) })
  },
}

post({ type: "ready", milliseconds: Math.round(performance.now() - started) })
