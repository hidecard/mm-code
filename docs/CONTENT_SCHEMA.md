# Mm Code — Content Pack Schema (v1)

The app loads exercise packs from `assets/content/*.json`. Pack asset paths are
listed explicitly in `lib/data/content_loader.dart` (`kContentPackAssets`) —
integration adds real pack files there and to `pubspec.yaml` assets. A small
built-in sample pack (`assets/content/sample_pack.json`) ships so the app works
standalone before real packs are integrated.

## Pack file format

```json
{
  "packId": "python-basics",
  "language": "python",
  "titleMm": "Python အခြေခံ",
  "titleEn": "Python Basics",
  "version": 1,
  "chapters": [
    {
      "id": "py-ch1",
      "titleMm": "Variable များ",
      "titleEn": "Variables",
      "exercises": [
        {
          "id": "py-001",
          "type": "predict",
          "titleMm": "Output ခန့်မှန်းပါ",
          "titleEn": "Predict the output",
          "promptMm": "ဒီ code run ရင် ဘာထွက်မလဲ?",
          "promptEn": "What does this code print?",
          "starterCode": "x = 3\nprint(x * 2)",
          "solutionCode": "x = 3\nprint(x * 2)",
          "expectedOutput": "6",
          "stdin": [],
          "tests": [],
          "hintsMm": ["x ရဲ့ တန်ဖိုးကို ကြည့်ပါ", "3 * 2 = 6"],
          "lessonUrl": "https://www.atuthin.com/",
          "difficulty": 1
        }
      ]
    }
  ]
}
```

## Fields

Pack: `packId` (unique string), `language` (`python` | `javascript` | `html` |
`sql`), `titleMm`, `titleEn`, `version` (int), `chapters` (array).

Chapter: `id` (unique within pack), `titleMm`, `titleEn`, `exercises` (array).

Exercise:
- `id` — globally unique string (progress/wrong-book key). Never reuse.
- `type` — one of:
  - `predict`: learner reads `starterCode` (read-only) and types the expected
    output. Checked against `expectedOutput` (normalized: trailing spaces per
    line and trailing blank lines ignored).
  - `fix`: learner edits buggy `starterCode`, runs it; stdout must equal
    `expectedOutput` (normalized), or pass all `tests` if present.
  - `fill`: like `fix`; `starterCode` contains a `____` blank to complete.
  - `function`: learner writes code (usually a function); each entry in
    `tests` is harness code appended after the learner's code, run, and its
    stdout compared to that test's `expectedOutput`. All tests must pass.
  - `project`: open-ended task. If `expectedOutput` is non-empty it is checked
    like `fix`; otherwise the learner marks it done manually (honest
    self-check, never claimed auto-marked). HTML exercises use `project`.
- `titleMm` / `titleEn`, `promptMm` / `promptEn` — Burmese first; English may
  be empty string (app falls back to Burmese).
- `starterCode` — code shown initially (for `predict`, the code to read).
- `solutionCode` — reference solution, revealed after 3 failed attempts (or on
  explicit request after at least 1 attempt). For `predict`, the code itself.
  Content CI must run every `solutionCode` against its checks before shipping.
- `expectedOutput` — exact stdout (may be empty for `function`/`project`).
- `stdin` — array of input lines fed to `input()` / `prompt()` in order.
- `tests` — array of `{ "name": string, "code": string,
  "expectedOutput": string, "stdin": [string] }` (`stdin` optional).
  For SQL, `code` is ignored and the learner query result table is compared
  to `expectedOutput` serialized as `col1|col2` header + one `v1|v2` line per
  row (NULL printed as `NULL`).
- `hintsMm` — progressive Burmese hints (1–3). Revealed one at a time.
- `lessonUrl` — AtuThin lesson/course link. Verified course URL pattern
  (2026-12-23, local evidence): `https://www.atuthin.com/<slug>` with slugs
  `python`, `js`, `html`, `css`, `mysql`. Integration maps by pack/topic:
  python→`/python`, javascript→`/js`, html→`/html`, CSS chapters
  (`html-06-css-basics`, `html-07-box-flex`, `html-08-layout-project`)→`/css`,
  sql→`/mysql`. Never invent deeper lesson URLs.
- `difficulty` — 1 (easy) to 3 (hard).
- Extension fields (real packs, 460 exercises integrated 2026-12-23):
  - `contentType` — authoring subtype label (informational).
  - `db` (SQL only) — sample database id: `shop` or `students`. Seeds are the
    exact files `assets/db/shop.sql` / `assets/db/students.sql`.
  - `verifySql` (SQL DML, 10 exercises) — after running the learner's SQL on a
    fresh sandbox copy, this SELECT runs on the same DB and its serialized
    result is compared to `expectedOutput`.
  - `htmlRequired` / `htmlForbidden` (HTML, 80 exercises) — fragments that
    must / must not appear in the learner's HTML (case-insensitive,
    whitespace-normalized substring check). HTML exercises auto-check with
    these; manual mark-done only if both lists are empty.

## Rules for content authors

- Own-written exercises only; no copied text from other sites/apps.
- Every exercise: Burmese prompt + at least 1 Burmese hint + working
  `solutionCode` that passes its own check when actually run.
- No template-shaped repetition: vary context (Myanmar shop/school/family
  scenarios), numbers and structure.
- Code must run offline with the bundled runtimes: Python stdlib only (no
  pip packages, no file/network access), JS console only (no DOM/Node in
  console exercises), SQL against the bundled sample databases
  (`shop` and `students` — see `docs/ARCHITECTURE.md` for their schemas).
