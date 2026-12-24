# Mm Code

**Offline coding playground for Myanmar learners** — write and really run
Python, JavaScript, HTML/CSS and SQL on your phone or computer, with Burmese
exercises, Burmese error explanations and AtuThin lesson links. No account,
no cloud, no API key. Android + Windows + macOS (Flutter).

**မြန်မာလို အကျဉ်း:** ဖုန်း/ကွန်ပျူတာပေါ်မှာ Python, JavaScript, HTML/CSS, SQL
code ကို internet မလိုဘဲ အစစ်အမှန် run လို့ရတဲ့ app ပါ။ မြန်မာလို လေ့ကျင့်ခန်း
၄၆၀ ခု (auto-check ပါ), error ဖြစ်ရင် မြန်မာလို ရှင်းပြချက်, AtuThin
သင်ခန်းစာ link တွေ ပါပါတယ်။ Editor + Run က Free ထာဝရ၊ Pro က Lifetime
တစ်ခါဝယ် 19,000 MMK (V1 build မှာ feature တွေ မပိတ်ထားသေးပါ — licence
screen က format စစ်တဲ့ placeholder ပဲ ဖြစ်ပါတယ်)။

## Changelog

- **v1.2.0** — Pro lessons: Learn tab gains a Lessons sub-tab
  (chapter-grouped lesson list with Free/Pro badges and done
  checks; lesson reader with sections, example code + "Run in
  editor", common-mistake note, checkpoint reveal-answer,
  mark-done progress and AtuThin course link). First lesson of
  each chapter is free, the rest unlock with the Pro licence key
  (existing format-only validation). Exercises gate only when a
  pack marks them `"pro": true` / `"free": false` — the original
  exercises stay free. Content loader picks up any pack JSON under
  assets/content/ and merges per language (counts dynamic, ready
  for 114 lessons / 840 exercises); lessons.json absent = empty
  state, never a crash.
- **v1.1.0** — reference-editor upgrade (Acode/Spck/QuickEdit/VS Code
  standard): open project files as tabs with dirty dots + close,
  file explorer drawer, find & replace with match count, go to line,
  editor themes (Tokyo Night/Dark+/Monokai/GitHub Light), font size,
  word wrap, line numbers and tab size settings (persisted),
  current-line highlight, bracket-match highlight, indent guides,
  auto-save (debounced) + session restore (open tabs/cursor),
  resizable/collapsible console with copy/clear, status bar
  (file/language/Ln:Col/UTF-8/dirty), desktop shortcuts
  (Ctrl+S/F/H/G, Ctrl+/ comment, Ctrl+D duplicate line) and
  comment/duplicate/delete-line actions, 472 snippets with
  substring/fuzzy suggestion search. Code folding ranges are
  computed/tested but folding UI is not enabled yet (TextField
  cannot hide lines safely).

- **v1.0.3** — native WebView dialog fix: preview prompt()/alert()/
  confirm() are bridged in-app (prompt → pinned input bar, confirm →
  OK/Cancel dialog, alert → console pane; collect-and-re-run like
  the JS runner) and never show a native Android dialog; main.js
  (standalone JS, prompt() teaching starter) and script.js (web
  preview) are now separate tabs/controllers, so the prompt starter
  no longer leaks into blank HTML projects; JS runner gained
  confirm().

- **v1.0.2** — VS Code-style language pages: file tabs main.py /
  script.js / index.html / style.css / query.sql, each page shows only
  its own language; autocomplete strictly per language (HTML→HTML,
  CSS→CSS, Python→Python, JS→JS, SQL→SQL — style.css no longer gets
  HTML suggestions); Enter key fixed (key-event handling + Enter
  button in the symbol row, auto-indent); New file dialog with name +
  language choice that creates, saves and opens a blank file (also in
  Projects); output/preview appears only after Run/Preview and hides
  again on edit or page switch.

- **v1.0.1** — VS Code-style autocomplete suggestion bar (Python/JS/SQL
  keywords + snippets, HTML Emmet: `h1` → `<h1></h1>`, `ul>li`, `!`
  skeleton, CSS properties inside rule blocks; HTML tag auto-close on
  `>`); editor tap-to-focus fix (tap anywhere incl. gutter/empty space
  focuses, keyboard no longer squeezes the editor); output/console
  hidden until Run is pressed and collapses while typing; prompt()/
  input() now show a pinned, autofocused input bar labelled with the
  prompt (no timeout while waiting); Learn tab lists each chapter as
  its own card with exercises numbered individually.
- **v1.0.0** — first release (below).

## Features (V1)

- **Playground** — editor with syntax highlighting (Python/JS/HTML/CSS/SQL),
  line numbers, auto-indent, bracket auto-close, undo/redo, symbol keyboard
  row for phones, font-size setting. Light/dark follows the system.
- **Real execution, offline** — Python 3.14.2 via bundled Pyodide (WASM
  CPython) in a Web Worker; JavaScript in a Web Worker (console only, no
  DOM/Node); HTML/CSS/JS 3-file live preview in a sandboxed WebView
  (network blocked by CSP + navigation allowlist); SQL on bundled SQLite
  sample databases (shop + students, Myanmar-context data, copy-on-reset
  sandbox).
- **Burmese lessons + exercises** — chapter lessons (first per chapter
  free, rest Pro) plus 460 exercises in the bundled packs (Python 180,
  JavaScript 120, HTML/CSS 80,
  SQL 80 across 38 chapters: predict-output, fix-the-bug, fill-the-blank,
  write-a-function (hidden tests), project tasks, HTML fragment checks and
  SQL verify-query checks. Progressive Burmese hints, solution reveal,
  wrong-question book + spaced repetition, streak, chapter progress.
- **Burmese error explanations** — common Python/JS/SQL errors explained in
  Burmese: what happened, how to fix it, AtuThin course link
  (atuthin.com/python, /js, /html, /css, /mysql).
- **Projects** — save/open/rename/delete, templates (calculator, quiz game,
  to-do, shop stock, SQL queries, HTML page), export `.py/.js/.html/.sql`
  or `.zip`, import code files, share as text, backup/restore of app data.
- **Diagnostics screen** — runtime/phone-gate measurements (Python cold/warm
  load, Stop timing, memory, SAB availability, benchmarks, output flood,
  JS smoke tests), shareable as text.

## Honest limitations

- Python is **stdlib only** — no `pip install`, no tkinter/turtle (no GUI in
  the WASM sandbox). First Python load takes seconds (WASM compile); the
  worker then stays alive across runs.
- Interactive `input()` is truly interactive only when the device WebView
  grants SharedArrayBuffer (cross-origin isolation via COOP/COEP headers
  from the app's loopback asset server); otherwise the app collects input
  and re-runs from the start with the queued lines (side effects repeat).
- Stop: graceful interrupt (KeyboardInterrupt) when SAB is available,
  otherwise worker termination + Python reload.
- JavaScript console has no DOM/Node APIs. HTML preview is the place for DOM.
- No Java/C/C++ in V1 — those need a laptop toolchain.
- Android manifest includes the INTERNET permission **only** so the app can
  talk to its own loopback (127.0.0.1) asset server that serves the bundled
  Pyodide runtime to the WebView. The app contacts no external network:
  navigation is allowlisted to loopback/about/data, HTML preview has a
  `default-src 'none'` CSP, and nothing downloads at runtime. (A native
  asset-interceptor design could drop the permission; it needs hand-written
  per-platform WebView hosts and is documented as future work in
  `docs/ARCHITECTURE.md`.)

## Build

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release      # Android
flutter build windows --release  # Windows (WebView2 runtime required)
flutter build macos --release    # macOS
```

CI (`.github/workflows/ci.yml`) runs analyze + test, then builds all three
platforms. Content packs live in `assets/content/*.json`
(schema: `docs/CONTENT_SCHEMA.md`); sample DB seeds in `assets/db/`;
Pyodide core assets (pinned 314.0.8, MPL-2.0) in `assets/pyodide/`
(re-fetch: `tools/fetch-pyodide.sh`).

## Licence

MIT — see `LICENSE`. Bundled third-party components and their licences:
`THIRD_PARTY_NOTICES.md`.
