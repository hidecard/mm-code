# Third-Party Notices

Mm Code is MIT-licensed (see `LICENSE`). It bundles or depends on the
following third-party components. Licence texts for bundled assets ship in
the app; package licences are also available via Flutter's licence page
conventions and each package's repository.

## Bundled runtimes and assets

- **Pyodide 314.0.8** (CPython 3.14.2 compiled to WebAssembly) —
  Mozilla Public License 2.0 (MPL-2.0). Core files in `assets/pyodide/`
  are unmodified; full licence text at
  `assets/pyodide/LICENSE-MPL-2.0.txt`. Source:
  https://github.com/pyodide/pyodide (re-fetch script: `tools/fetch-pyodide.sh`).
- **CPython standard library** (inside `python_stdlib.zip`) —
  Python Software Foundation License 2.0 (PSF-2.0).
  Source: https://github.com/python/cpython
- **Noto Sans Myanmar** (`assets/fonts/NotoSansMyanmar-Regular.ttf`) —
  SIL Open Font License 1.1 (OFL-1.1). Source: https://github.com/notofonts/myanmar
- **SQLite** (via sqlite3_flutter_libs / sqflite) — public domain.
  Source: https://sqlite.org
- **Gradle wrapper** (`android/gradlew`, `gradle-wrapper.jar`, Gradle 8.10.2) —
  Apache License 2.0. Source: https://github.com/gradle/gradle

## Flutter packages (pub.dev)

| Package | Licence |
|---|---|
| cupertino_icons | MIT |
| sqflite | MIT |
| sqflite_common_ffi | MIT |
| sqlite3_flutter_libs | MIT |
| path_provider | BSD-3-Clause |
| path | BSD-3-Clause |
| file_selector | BSD-3-Clause |
| share_plus | BSD-3-Clause |
| url_launcher | BSD-3-Clause |
| webview_flutter | BSD-3-Clause |
| webview_windows | MIT |
| flutter_lints (dev) | BSD-3-Clause |

Transitive dependencies keep their own licences (mostly MIT/BSD/Apache-2.0).
Exercise content, sample databases, templates and app code are original
work for Mm Code (own-written; AtuThin course links point to
https://www.atuthin.com/).
