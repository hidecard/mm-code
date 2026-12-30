# Mm Code — Architecture

Flutter app, fully offline, no account/cloud/API. Android + Windows + macOS.
Burmese-first UI with English toggle; light/dark follows system (no toggle);
icons, not emoji.

## Layout

```
lib/
  main.dart, app.dart            AppScope (InheritedNotifier<AppState>), Material 3
  models/models.dart             CodeLanguage, Project, Exercise/Pack/Chapter, progress
  l10n/strings.dart              S class, Burmese-first strings
  domain/                        pure logic (unit-tested)
    highlight.dart               tokenizer (round-trip invariant)
    editor_logic.dart            symbol insert / indent / auto-indent (pure)
    error_explain.dart           Burmese error mapping (structured + parsed)
    srs.dart                     spaced repetition 1/3/7/14d scheme
    exercise_check.dart          output compare, test harness, HTML check, SQL serialize
    zip_writer.dart              stored-ZIP writer + CRC32 (no dependency)
    licence.dart                 Ed25519 device-bound Pro keys (1 device 1 key)
    ed25519.dart / sha512.dart   pure-Dart crypto for licence verify
  db/app_database.dart           sqflite schema v1 (projects/progress/settings)
  data/                          repository (CRUD, backup/restore), content loader, templates
  state/app_state.dart           settings, packs, progress, streak, SRS recording
  runtime/                       execution engines (below)
  screens/                       learn, exercise, playground, projects, wrong book,
                                 settings, diagnostics
  widgets/                       in-house code editor, symbol row, console, common
assets/
  content/*.json                              380 lessons + 1,120 exercises
                                              (docs/CONTENT_SCHEMA.md)
  db/{shop,students}.sql                      exact sample DB seeds
  pyodide/                                    pinned Pyodide 314.0.8 core + MPL licence
  fonts/NotoSansMyanmar-Regular.ttf           OFL
```

## Runtime decisions (evidence: M0 spike, 2026-12-23)

### Python — Pyodide 314.0.8 (CPython 3.14.2), all platforms

Chosen over Chaquopy (Android-only, 32-bit exclusion for Python ≥3.12, no
hard Stop, separate desktop embeds). Core assets 13,549,262 bytes bundled
unmodified (SHA256-verified against spike sums; MPL-2.0 + PSF stdlib, licence
text in `assets/pyodide/LICENSE-MPL-2.0.txt`). Compressed APK delta estimated
6–8 MB. **Conditional on the phone gate** (diagnostics screen): cold load
≤6 s, warm ≤3 s, Stop ≤1 s, memory delta ≤150 MB on Smith's Redmi Note 13
Pro. Chaquopy is the Android-only fallback if the gate fails; not built.

Hosting: a loopback-only HTTP server (`lib/runtime/loopback_server.dart`,
127.0.0.1, random token path prefix, GET whitelist) serves the runner page,
module worker and Pyodide assets from the app bundle with COOP/COEP/CORP
headers on every response, so the WebView page is cross-origin isolated when
the WebView supports it. Deviation from the spike's preferred design
(native asset interceptor + virtual https origin + no INTERNET permission):
hand-writing three native WebView hosts (Android `shouldInterceptRequest`,
WebView2 `WebResourceRequested`, WKWebView scheme handler) was out of scope
and unverifiable in the build VM. Consequence: Android declares INTERNET
permission solely for loopback sockets; no external network is contacted
(navigation allowlist + CSP + nothing downloads at runtime). Removing the
permission later = native interceptor work, tracked as future work.

Worker protocol (adapted from spike proof): module Worker, `loadPyodide`,
batched stdout/stderr, `_mm_run` wrapper compiling student code as `main.py`
and returning structured `{errorType, msg, line, cleanTraceback}`
(student frames only, source lines injected) which feeds the Burmese error
mapping directly. Output capped at 2,000 lines / 200 KB and coalesced.

- `input()`: SAB + `Atomics.wait` true interactive when
  `crossOriginIsolated`; otherwise queued stdin, `EOFError` → collect line →
  re-run from start with the queue (honestly labelled; side effects repeat).
  Exercise auto-check always uses the queued path.
- Stop: interrupt buffer (KeyboardInterrupt, interpreter survives) first,
  wait ≤1 s, else worker termination + reload with progress UI. Timeout
  (default 5 s, configurable) uses the same sequence; the timeout clock
  pauses while waiting for input.
- Fencing: imports of subprocess/socket/ctypes/multiprocessing blocked,
  `os.system`/`os.popen` patched to raise. `open()` is allowed inside the
  MEMFS sandbox (Python file chapter needs it); project files sync in before
  a run and changed text files sync back out (caps: 50 files/64 KB/256 KB,
  binary skipped, deletions not reported). Blocklist is not perfect
  security — imported code shows a "read before running" warning.
- Missing: tkinter/turtle (labelled in UI), pip packages (stdlib only).

### JavaScript — WebView Worker (QuickJS deferred, documented deviation)

Desk research recommended QuickJS FFI (MIT, ~210 KiB, real interrupt/memory
limits). Vendoring QuickJS C sources + CMake/podspec/Windows FFI build could
not be verified in the build VM (no Flutter/Dart toolchain), so V1 runs JS in
a Blob Worker inside the hidden WebView: `console.*` capture, `prompt()`/
`input()` queued with collect-and-re-run fallback, worker termination as a
real Stop, no DOM/Node. QuickJS remains the later optimization if WebView JS
proves limiting on device.

### HTML/CSS/JS — sandboxed WebView preview

3-file project inlined into one document, CSP `default-src 'none'` with
inline style/script allowed, console/error capture via the MmCode channel,
navigation allowlist blocks everything except loopback/about/data/blob.

### SQL — bundled SQLite, copy-on-reset sandbox

`sqflite` + `sqlite3_flutter_libs` (same SQLite version all platforms;
FFI factory on Windows/Linux). Sample DBs seeded from the exact
`assets/db/shop.sql` / `students.sql` files (shop: products/customers/sales/
credit; students: students/subjects/marks/fees; Burmese names, integer MMK).
Each sample keeps an in-memory sandbox; reset re-seeds. Multi-statement
input split respecting quotes/comments; ATTACH/DETACH/VACUUM/PRAGMA blocked.
DML exercises run user SQL then a `verifySql` SELECT on the same sandbox.
Known limit: zero-row SELECT returns empty column list (sqflite).

### WebView hosting per platform

One `WebViewHost` abstraction, runtime branch: Android/macOS
`webview_flutter` (official; MmCode JavaScript channel), Windows
`webview_windows` (WebView2; MmCode shim injected; navigation blocking
best-effort via URL stream). Both packages imported in one file — if CI
objects, split into conditional imports. Hidden runner hosts use `Offstage`;
whether JS/workers stay alive offstage on the target phone is a phone-gate
item. Windows requires the WebView2 runtime (standard on Windows 10/11).

### Editor — in-house, not re_editor

`re_editor` was the plan preference, but its API could not be verified
without pub.dev access in the build VM. The in-house editor
(`lib/widgets/code_editor.dart`) provides highlighting (own tokenizer),
line numbers, auto-indent, bracket auto-close, undo/redo snapshots, symbol
row. Known limits: auto-pair inside strings/comments, estimated horizontal
scroll width, uncoalesced undo snapshots.

## Data

SQLite (`mm_code.db` in app documents): `projects`, `progress`
(attempts/wrong/SRS stage/next review), `settings` (language, font size,
timeout, licence key, device code, streak). Backup = DB file copy; restore
validates the SQLite header, keeps a `.bak`, rolls back on failure. Exercise
packs are bundled JSON assets; progress keyed by exercise id. Pro licence
(19,000 MMK lifetime) is an Ed25519 device-bound key verified offline
against an embedded public key; keys are issued from tools/admin_app/
(PIN-locked, seed held by Smith outside the repo). Old format-only keys
no longer verify.

## Verification status

Built in a VM with no Flutter/Dart: YAML/JSON/plist/XML parsed, Dart
brace/paren/bracket balance checked with a string/interpolation-aware lexer,
imports and cross-referenced members checked by script, sample DB seeds and
app schema executed in sqlite3, content solutions executed by the content
stream's validator (460/460 at that time; packs have since grown to
1,120 exercises, guarded by test/content_counts_test.dart), Pyodide
behaviour proven by the M0
spike in Node. **Not verified:** `flutter analyze`, `flutter test`, platform
builds, and everything on a real phone (Pyodide cold/warm load, SAB in
Android WebView, Stop latency, memory, offstage WebView liveness, editor
typing UX). First CI run + diagnostics-screen phone gate are the proof.
