# Mm Code

**Offline coding playground for Myanmar learners** — write and really run
Python, JavaScript, HTML/CSS and SQL on your phone or computer, with Burmese
exercises, Burmese error explanations and AtuThin lesson links. No account,
no cloud, no API key. Android + Windows + macOS (Flutter).

**မြန်မာလို အကျဉ်း:** ဖုန်း/ကွန်ပျူတာပေါ်မှာ Python, JavaScript, HTML/CSS, SQL
code ကို internet မလိုဘဲ အစစ်အမှန် run လို့ရတဲ့ app ပါ။ မြန်မာလို သင်ခန်းစာ
၃၈၀ ခုနှင့် လေ့ကျင့်ခန်း ၁,၁၂၀ ခု (auto-check ပါ), error ဖြစ်ရင် မြန်မာလို ရှင်းပြချက်, AtuThin
သင်ခန်းစာ link တွေ ပါပါတယ်။ Editor + Run က Free ထာဝရ၊ Pro က Lifetime
တစ်ခါဝယ် 19,000 MMK — Ed25519 device-bound key (1 device 1 key):
Settings မှာ Device code ကြည့်ပြီး Telegram @hidecard1 ကို ပို့ဝယ်ရပါတယ်။
အဟောင်း format-only key တွေ အလုပ်မလုပ်တော့ပါ။

## Changelog

- **Unreleased (on main, after v1.4.0)** — Content: React/Vue exercises
  50 -> 100 each, Vite 15 -> 50; exercises 985 -> **1,120** total
  (Python 300, JavaScript 220, HTML/CSS 160, SQL/MySQL 190, React 100,
  Vue 100, Vite 50), lessons unchanged at 380. Checker fixes included.
  Not in the v1.4.0 release assets yet — ships with the next version
  Smith names.

- **v1.4.0** — VS Code features A (Smith: "Vs code လို ဖြစ်ချင်တာပါ
  feature တေက အကုန်ပါ" + screenshot `git --version` /
  `node --version` erroring). **Terminal**: `--version`/`-v` for
  git/node/npm/yarn/pnpm/bun/npx/python/pip/vite with honest
  in-app runtime labels (no git/Node binary on the phone — git is
  the GitHub API client, node is the WebView JS engine, Python is
  3.14.2/Pyodide); more shell: `mkdir`, `touch`, `rm [-r]`, `mv`,
  `cp`, `tree`, `head`/`tail [-n N]`, `grep [-i]`, `wc`, `date`,
  `whoami`, `history` (+ ArrowUp/Down browsing), `env`,
  `cmd1 && cmd2` chaining and `echo text > file` / `>>`
  redirect to project files. **Command Palette** (Ctrl+Shift+P +
  app-bar button, fuzzy search: run/preview, terminal, search,
  outline, problems, format, find/replace, go-to-line, explorer,
  new file/project, save, theme cycle, GitHub, settings, lessons,
  pip packages, open any file) and **Quick Open** (Ctrl+P).
  **Search panel** (Ctrl+Shift+F): search across project files
  with case toggle, tap a hit to open the file at that line.
  **Outline + breadcrumbs**: regex symbol list (functions/
  classes/components/methods/selectors/tables/keys/headings),
  breadcrumb bar project › folder › file › symbol, tap to jump.
  **Problems panel**: basic syntax check only (bracket/quote
  balance, JSON parse, HTML tag pairing, Python missing colon —
  no language server, labelled as such), count in the status
  bar, tap to jump. **Format Document** (Shift+Alt+F): JSON
  pretty-print, brace re-indent, trailing-space/blank cleanup —
  basic in-app format, undo restores. **VS Code features B**:
  **Minimap** — scaled code overview with viewport indicator,
  tap/drag to scroll; Settings Auto/On/Off (Auto = wide screens
  only, off on phone). **Code folding** — gutter chevrons for
  brace blocks, Python indent blocks and HTML tags (Ctrl+Shift+[
  toggles at cursor, ⋯ marks hidden code); the editor edits a
  display projection so the file text is never rewritten, and an
  external edit touching hidden lines unfolds instead of
  guessing. **Split editor** — second pane right on wide screens,
  stacked on phones, file picker + close in its header; focusing
  it swaps it to the active tab so Run/save follow. **Source
  Control (Git) panel** — branch/repo, changed files vs GitHub
  (M/U/D/binary), per-file line diff, commit message + Commit &
  Push, Pull (confirm first); deletions still not pushed.
  **Extensions view** — built-in only, no marketplace/download:
  theme, snippet-pack and language-support toggles that really
  remove the theme from the picker / stop autocomplete / turn
  highlighting off.

- **v1.3.5** — Terminal `npm create vite@latest mm` (Smith:
  "ဒါရောရချင်တာပါ" — it used to error unsupported). Also
  `npm create vite` / `npm init vite`, `yarn|pnpm|bun create
  vite`, `npx create-vite@latest`, with
  `-- --template react|vue|vanilla|react-ts|vue-ts` (default
  react). No Node on the phone, so this scaffolds the same Vite
  file set in-app (package.json, index.html, vite.config,
  src/main + App, index.css, README, .gitignore; TS templates
  add .ts/.tsx + tsconfig), saves it as a new project and opens
  it in the editor; the files are a real Vite project for a
  computer (`npm install && npm run dev`). The terminal stays
  pointed at the created project, so the create-vite follow-up
  flow works: `cd mm`, `npm install` (downloads non-bundled
  dependencies as vendor bundles; react/react-dom/vue are
  bundled offline and vite/typescript/@vitejs/*/@types/* are
  dev-tool-only — both skipped with a note), `npm run dev`
  (opens the in-app Preview — labelled, not a dev server) and
  `npm run build` (writes a single-file `dist/index.html`
  bundle with framework + app JS/CSS inlined, sizes printed).
  TS preview strips simple type annotations only (no tsc
  in-app, labelled in scaffold README); Vue scaffold uses
  Options API because the preview does not compile
  `<script setup>`.

- **v1.3.4** — Smith phone v1.3.3 fixes. **Python**: stages now
  reached pyodide-importing, then Pyodide 314 threw "Classic web
  workers are not supported" — it requires a **module worker**.
  Back to `new Worker('pyworker.js', {type: 'module'})` with
  dynamic `import('../pyodide/pyodide.mjs')` (the v1.3.3 UTF-8
  encoding fix stays; that was the original messageless-death
  root cause, not module workers). **Main-thread fallback now
  triggers on ANY worker init failure** (mode-tagged `loadError`
  from the worker, page error/rejection before ready), not just
  worker-start failure; the same `pyworker.js` loads as a module
  page script and dynamic-imports `pyodide.mjs` there. Only a
  main-thread init failure reaches Dart as an error. **Preview
  internet**: HTML/React/Vue preview CSP gains
  `connect-src https:` (+ `http://127.0.0.1:*`/`localhost:*` for
  local APIs) and `img-src data: blob: https:` (fonts/media
  https too), so learner apps can call real APIs — Smith's
  Vite+axios GitHub Finder died with "Network Error" under
  `default-src 'none'`. Remote scripts/styles stay blocked;
  preview code can access the internet when the device is online
  (labelled in-app).

- **v1.3.3** — Python worker fix (Smith phone v1.3.2: worker died
  at worker-starting, messageless error, run timed out). **Root
  cause proven**: the loopback server sent `pyworker.js` as Dart
  `.codeUnits`, truncating its Burmese UTF-16 code units to garbage
  bytes (NUL/control bytes → worker SyntaxError). Server now
  UTF-8-encodes all runner bodies. Hardening on top: **classic
  worker** (`importScripts(pyodide.js)`, no module worker / top-level
  await), runner-page **CSP** (`worker-src 'self' blob:`,
  `script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval'`,
  `connect-src 'self' https:` for pip), COEP **`credentialless`**
  instead of `require-corp` (pip CDN fetches keep working; if a
  WebView ignores it, SAB is lost and input uses queued re-run),
  fetch-probe of `pyworker.js` + 8 s `worker-started` watchdog with
  filename/lineno in stage log, and a **main-thread fallback**: if
  the worker cannot start, the same `pyworker.js` loads as a page
  script and Pyodide runs on the main thread (remembered in
  sessionStorage; no SAB there — queued input, Stop/timeout reloads
  the page). Ready message/diagnostics now report `mode`
  (worker/main). MIME types were already correct
  (.js text/javascript, .wasm application/wasm).

- **v1.3.2** — Smith phone deep bugfixes. **Python never ready
  (60s timeout)**: root cause was a startup deadlock — Dart waited
  for the worker 'ready' message before calling `mmRun`, but the
  page only created the worker inside `mmRun`. The page now starts
  the worker on load (+ explicit `mmPreload`), the worker uses a
  dynamic import with stage messages (page-loaded →
  worker-started → pyodide-importing/imported → pyodide-loading/
  loaded → ready) shown in run output and Diagnostics (new
  "0 Stages" test incl. loopback request log), load errors surface
  with real messages, timeouts name the last stage and reset for
  retry, and Android cleartext is permitted to 127.0.0.1 only via
  network security config. **Keyboard Enter**: `TextInputAction
  .newline` is a no-op in Flutter for multiline fields when the
  keyboard sends only the editor action (IME_ACTION_NONE) without
  committing '\n'; editor now uses `unspecified` +
  onSubmitted/onEditingComplete with newline dedupe. **React
  preview SyntaxError 'export'**: module syntax is stripped from
  learner code (`export default App`, named exports, re-exports,
  relative imports) and vendor bundles no longer pass through the
  JSX transformer. **npm → package.json**: open tabs refresh after
  external writes (tab text no longer reverts the update on
  save/autosave) and the resolved bundle version is recorded
  (`axios: ^1.23.0`, not `*`).

- **Unreleased (terminal/npm/GitHub)** — VS Code-style **Terminal**
  (editor app-bar button): `help/ls/cd/pwd/cat/echo/clear`,
  `pip install/list`, `npm install/list/uninstall`,
  `git status/commit/push/pull/clone`, `python/node/run`.
  Honest label: not a real shell (no bash/Node on phone), a fixed
  command set mapped to app features; unknown commands explain
  in Burmese. **npm install** downloads a browser ESM bundle from
  jsDelivr (`+esm`, esm.sh fallback; internet required) into the
  project `vendor/<name>.js` + `package.json` dependencies
  (recursive deps, size caps); `import x from 'pkg'` then works
  offline in JS run and HTML/React/Vue preview via an inlined
  registry rewrite. Node-API/native packages will fail honestly.
  **GitHub connect** (Settings → GitHub): paste a Personal Access
  Token (stored only in app-private storage, never in DB/backup/
  logs), verify, list repos, clone (zipball + in-app unzip) into
  a project; Terminal `git status/push/pull` via the Git Trees
  API (text files, 1 MB/file push cap, deletions not pushed,
  never force-push).

- **Content v5** — React/Vue/MySQL expansion (Smith: lessons still
  few): lessons 284 -> 380 (React 50->80, Vue 50->80, SQL/MySQL
  34->70 incl. AUTO_INCREMENT/ENGINE/SHOW-DESCRIBE/EXPLAIN/
  transactions/users/mysqldump/stored programs, MySQL-only syntax
  labelled with SQLite preview equivalents), exercises 915 -> 985
  (React/Vue 30->50 each, SQL 160->190). First 30 lessons of each
  category free, new lessons Pro. Chapter groups now sort by
  chapter number (not exercise-pack position) so the free 30 are
  the earliest chapters.
- **Content v4** — React/Vue/Vite expansion: lessons 229 -> 284
  (React 30->50, Vue 30->50, Vite 15->30), exercises 860 -> 915
  (React/Vue 10->30 each, new Vite pack 15). First 30 lessons of
  each category free, so new React/Vue lessons are Pro and Vite
  stays fully free. JSX transformer end-of-number crash fixed.

- **v1.3.1** — Smith phone bugfixes: Vue preview EvalError fixed
  (Vue document CSP now allows 'unsafe-eval' for Vue's runtime
  template compiler only; React/HTML stay stricter, still
  default-src 'none' offline). Python cold load no longer counts
  against the run timeout (progress "Python ပြင်နေတယ်", 60s load
  wait, execution timeout floor 10s; exercise check same; pip
  install keeps its own long timeout with real errors). Editor
  typing/Enter: IME composing is never rewritten mid-composition
  (Myanmar keyboards), Enter key/character, IME newline and the
  symbol-row Enter all insert a newline with auto-indent.
  React/Vue templates now contain the full project file set
  (package.json, index.html, src/main.*, src/App.*, src/index.css)
  shown in explorer + tabs, entry component first; Preview works
  from any file of a framework project.

- **v1.3.0** — Smith phone-feedback batch: every editor tab is
  closable (starter tabs included; reopen from the + menu or file
  explorer; closing the last tab shows an empty state with reopen
  choices; dirty tabs confirm). Opening a template/project shows
  ONLY its own files (no unrelated starters; web trio only for web
  projects). Run/Preview opens a full-screen result page
  (output/console/preview, input bar, Stop, re-run, back to editor)
  for Python/JS/SQL/HTML/React/Vue — no inline panel taking editor
  space, just a mini result status in the editor. File explorer is
  a folder tree: create file (any name/extension, language by
  extension) and folder inside a project, rename/delete
  file/folder, reopen folders. Images/fonts can be added to a
  project (stored as data URIs in the project files map, 2 MB per
  file / 8 MB per project; preview inlines `<img src="images/x.png">`
  and `@font-face url('fonts/x.ttf')` references; export decodes
  them back to real files in the ZIP). Learn tab starts with
  category cards (Python/JavaScript/HTML-CSS/SQL, React/Vue/Vite
  when content arrives) for both Lessons and Exercises; tap a
  category to see its chapters. First 30 lessons of EACH category
  are free, the rest of the category Pro (code rule overrides
  asset flags).
  UI refresh: category colours/icons, rounded cards, bottom-nav /
  navigation-rail polish, desktop max-width layouts, light+dark.

- **Unreleased (runtimes)** — Python **pip install** via Pyodide
  micropip (Packages button on the Python page: install by name,
  quick-picks numpy/pandas/matplotlib/beautifulsoup4/sympy/pillow/
  requests, installed list, Burmese error explanations; persisted
  list re-installs on Python restart). Installing downloads wheels
  and **needs internet**; only pure-Python / Pyodide-built packages
  work, and `requests` is CORS-limited in the browser sandbox.
  **React + Vue preview** fully offline with bundled builds
  (React/ReactDOM 18.3.1 UMD + in-house JSX transform, Vue 3.5.13
  global; no CDN, ~300 KB total in `assets/framework/`): new
  App.jsx/App.vue editor pages, snippets, templates, exercises.
  **Vite** template ships the real project structure
  (package.json/vite.config.js/index.html/src/main.jsx/src/App.jsx)
  and previews src/App.jsx through the React pipeline — a real
  Vite dev server needs Node and cannot run on the phone (labelled
  in-app). Lessons 114 -> 129 (React 6, Vue 6, Vite 3), exercises
  840 -> 860 (React 10, Vue 10). AtuThin React course linked
  (atuthin.com/react verified); no Vue course link (404).

- **Unreleased (licence)** — real Ed25519 device-bound Pro keys
  (1 device = 1 key, `MMCODE-PRO-<serial>-<device tag>-<signature>`),
  replacing format-only validation: old `MMCODE-XXXX-XXXX-XXXX` keys
  no longer verify (none were sold). Settings shows the Device code
  (copy) + Telegram @hidecard1 buy steps; reinstall = new Device
  code = new key needed. Keys are issued offline from the separate
  Mm Code Admin app (`tools/admin_app/`, PIN lock, sales log + CSV
  export; seed never in repo/app). CI: `.github/workflows/admin-ci.yml`.
- **v1.2.0** — Pro lessons: Learn tab gains a Lessons sub-tab
  (chapter-grouped lesson list with Free/Pro badges and done
  checks; lesson reader with sections, example code + "Run in
  editor", common-mistake note, checkpoint reveal-answer,
  mark-done progress and AtuThin course link). First lesson of
  each chapter is free, the rest unlock with the Pro licence key. Exercises gate only when a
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
- **Burmese lessons + exercises** — 380 chapter lessons (first 30 per
  category free, rest Pro) plus 1,120 exercises in the bundled packs
  (Python 300, JavaScript 220, HTML/CSS 160, SQL/MySQL 190, React 100,
  Vue 100, Vite 50): predict-output, fix-the-bug, fill-the-blank,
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

- Python packages install via micropip **with internet** (wheels
  download from the Pyodide CDN / PyPI); offline, Python is stdlib
  only. No tkinter/turtle (no GUI in the WASM sandbox). First Python
  load takes seconds (WASM compile); the worker then stays alive
  across runs. Installed packages live in worker memory and are
  re-installed (internet again) after a worker restart.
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
  navigation is allowlisted to loopback/about/data, HTML/React/Vue
  preview has a `default-src 'none'` CSP, and nothing downloads at
  runtime except pip packages the user explicitly installs. (A native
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
