/// HTML/JS pages that execute user code inside a hidden WebView.
///
/// Adapted from the M0 spike proof (`spike/proof/runtime.html` +
/// `worker.js`, Pyodide 314.0.8 = CPython 3.14.2). Protocol:
///
///  * Dart starts a run by evaluating
///    `window.mmRun(<json code>, <json inputs array>[, <json files>])`
///    in the page, answers interactive Python input with
///    `window.mmAnswerInput(<json line>)`, stops gracefully with
///    `window.mmStop()` and hard-stops with `window.mmTerminate()`.
///  * The page posts JSON strings back through the `MmCode` JavaScript
///    channel (see webview_host.dart):
///      {"type":"stdout","text":...}
///      {"type":"stderr","text":...}
///      {"type":"needInput","prompt":...,"interactive":true|false}
///      {"type":"pyError","errorType":...,"msg":...,"line":...}
///      {"type":"done","exitCode":0,"runMs":...,"files":{...}}
///      {"type":"info","text":...}
///      {"type":"ready","loadMs":...,"sab":bool,
///       "crossOriginIsolated":bool,"pythonVersion":...}   (Python only)
///
/// Input model: Python gets true interactive input() when the WebView
/// grants SharedArrayBuffer (cross-origin isolation via the loopback
/// server's COOP/COEP headers; http://127.0.0.1 is a secure context).
/// Whether Android WebView actually grants SAB in this setup is a
/// phone-gate item — unverified on a device. Without SAB, input falls
/// back to collect-and-re-run: the program hits EOF, Dart asks the user,
/// then re-runs from the top with the answer queued. Side effects repeat
/// between attempts (random/clock output may change); the UI should
/// label this honestly. JavaScript prompt()/input() always uses the
/// re-run fallback.
library;

/// JavaScript runner page.
///
/// Each run creates a fresh Worker from a Blob, so `mmStop()` /
/// `mmTerminate()` (and the Dart-side timeout) can always terminate
/// runaway code such as `while (true) {}` — worker termination is a real
/// Stop. User code runs in the Worker: there is **no DOM and no Node
/// API** — `document`, `require`, `process` do not exist. That is
/// intentional for exercises; HTML/CSS/JS DOM practice happens in the
/// HTML preview instead (html_preview.dart).
///
/// Deviation note: the spike recommended QuickJS FFI for JS (interrupt
/// handler + memory limits), but vendoring its C sources per platform
/// could not be verified in the build VM. WebView-worker JS ships in V1;
/// QuickJS is a later optimization.
const String kJsRunnerHtml = r'''<!DOCTYPE html>
<html>
<head><meta charset="utf-8"><title>Mm Code JS runner</title></head>
<body>
<script>
'use strict';
// The worker body is a real function so its source can be turned into a
// Blob without nested string escaping. It must not reference anything
// from this page's scope.
function mmWorkerMain() {
  var inputs = [];
  function post(type, extra) {
    var msg = { type: type };
    if (extra) { for (var k in extra) msg[k] = extra[k]; }
    self.postMessage(msg);
  }
  function formatArg(a) {
    if (typeof a === 'string') return a;
    if (a === undefined) return 'undefined';
    if (a === null) return 'null';
    if (a instanceof Error) return a.name + ': ' + a.message;
    if (typeof a === 'object' || typeof a === 'function') {
      try {
        var s = JSON.stringify(a);
        return s === undefined ? String(a) : s;
      } catch (e) { return String(a); }
    }
    return String(a);
  }
  function formatArgs(args) {
    var parts = [];
    for (var i = 0; i < args.length; i++) parts.push(formatArg(args[i]));
    return parts.join(' ') + '\n';
  }
  console.log = function () { post('stdout', { text: formatArgs(arguments) }); };
  console.info = function () { post('stdout', { text: formatArgs(arguments) }); };
  console.debug = function () { post('stdout', { text: formatArgs(arguments) }); };
  console.warn = function () { post('stderr', { text: formatArgs(arguments) }); };
  console.error = function () { post('stderr', { text: formatArgs(arguments) }); };

  function takeInput(promptText) {
    if (inputs.length > 0) return inputs.shift();
    // Sentinel: caught below and turned into a needInput message.
    // Dart collects the answer and re-runs with it queued.
    throw { __mmNeedInput: true, prompt: String(promptText == null ? '' : promptText) };
  }
  self.prompt = function (p) { return takeInput(p); };
  self.input = function (p) { return takeInput(p); };
  self.alert = function (m) { post('stdout', { text: String(m) + '\n' }); };
  // confirm(): queued answer, 'false'/'no'/'0'/'' mean Cancel.
  self.confirm = function (m) {
    var v = takeInput(m).trim().toLowerCase();
    return v !== '' && v !== 'false' && v !== 'no' && v !== '0';
  };

  self.onmessage = function (e) {
    var data = e.data || {};
    if (data.type !== 'run') return;
    inputs = (data.inputs || []).slice();
    var result;
    try {
      // Indirect eval: user code runs in global scope, like a script.
      result = (0, eval)(String(data.code) + '\n//# sourceURL=user.js');
    } catch (err) {
      handleError(err);
      return;
    }
    if (result && typeof result.then === 'function') {
      result.then(function () { post('done', { exitCode: 0 }); },
                  function (err) { handleError(err); });
    } else {
      post('done', { exitCode: 0 });
    }
  };

  function handleError(err) {
    if (err && err.__mmNeedInput) {
      post('needInput', { prompt: err.prompt || '', interactive: false });
      return;
    }
    var text;
    if (err instanceof Error) {
      text = err.name + ': ' + err.message;
      // Line number when the engine provides one (user.js frames).
      var m = err.stack && /user\.js:(\d+)/.exec(err.stack);
      if (m) text += ' (line ' + m[1] + ')';
      text += '\n';
    } else {
      text = String(err) + '\n';
    }
    post('stderr', { text: text });
    post('done', { exitCode: 1 });
  }
}

var mmWorker = null;
function mmForward(msg) {
  if (window.MmCode && window.MmCode.postMessage) {
    window.MmCode.postMessage(JSON.stringify(msg));
  }
}
window.mmRun = function (code, inputs) {
  window.mmTerminate();
  var src = '(' + mmWorkerMain.toString() + ')();';
  var blob = new Blob([src], { type: 'text/javascript' });
  mmWorker = new Worker(URL.createObjectURL(blob));
  mmWorker.onmessage = function (e) { mmForward(e.data); };
  mmWorker.onerror = function (e) {
    mmForward({ type: 'stderr', text: 'Worker error: ' + (e.message || 'unknown') + '\n' });
    mmForward({ type: 'done', exitCode: 1 });
  };
  mmWorker.postMessage({ type: 'run', code: String(code), inputs: inputs || [] });
};
// For JS, graceful stop and hard terminate are the same thing: killing
// the worker. The next run creates a fresh one (cheap, unlike Python).
window.mmTerminate = function () {
  if (mmWorker) { mmWorker.terminate(); mmWorker = null; }
};
window.mmStop = window.mmTerminate;
window.mmAnswerInput = function () {};
</script>
</body>
</html>
''';

/// Python runner page.
///
/// Creates the module Worker (`pyworker.js`, served next to this page by
/// loopback_server.dart) as soon as the page loads, so Pyodide preloads
/// while the learner reads/types. Runs requested before the worker is
/// ready are queued in the page. `mmStop()` is graceful: it writes 2
/// into the interrupt SAB (KeyboardInterrupt, interpreter survives) and
/// wakes a worker blocked in interactive input. `mmTerminate()` is the
/// hard stop: the worker dies and the next run reloads Pyodide (seconds
/// on a phone — the Dart runner only escalates to this when the graceful
/// interrupt does not finish the run within 1 s, or when SAB is absent).
const String kPythonRunnerHtml = r'''<!DOCTYPE html>
<html>
<head><meta charset="utf-8"><title>Mm Code Python runner</title></head>
<body>
<script>
'use strict';
var mmWorker = null;
var mmReady = false;
var mmPendingRun = null;
var mmInputSab = null;
var mmInterruptSab = null;
var mmWaitingInput = false;

function mmForward(msg) {
  if (window.MmCode && window.MmCode.postMessage) {
    window.MmCode.postMessage(JSON.stringify(msg));
  }
}

function mmStage(stage, detail) {
  mmForward({ type: 'stage', stage: stage, detail: detail || '' });
}
window.addEventListener('error', function (e) {
  mmForward({ type: 'loadError',
    error: 'page error: ' + (e.message || 'unknown') +
      (e.filename ? ' @ ' + e.filename + ':' + e.lineno : '') });
});
window.addEventListener('unhandledrejection', function (e) {
  var r = e.reason;
  mmForward({ type: 'loadError',
    error: 'page rejection: ' + ((r && r.message) || r || 'unknown') });
});

function mmEnsureWorker() {
  if (mmWorker) return mmWorker;
  mmReady = false;
  mmStage('worker-starting');
  try {
    mmWorker = new Worker('pyworker.js', { type: 'module' });
  } catch (err) {
    mmForward({ type: 'loadError',
      error: 'Worker create failed: ' + ((err && err.message) || err) });
    throw err;
  }
  mmWorker.onmessage = function (e) {
    var m = e.data || {};
    if (m.type === 'ready') {
      mmReady = true;
      mmInputSab = m.inputSab || null;
      mmInterruptSab = m.interruptSab || null;
      mmForward({
        type: 'ready', loadMs: m.loadMs, sab: !!m.sab,
        crossOriginIsolated: !!m.crossOriginIsolated,
        pythonVersion: m.pythonVersion || ''
      });
      if (mmPendingRun) {
        var run = mmPendingRun;
        mmPendingRun = null;
        mmWorker.postMessage(run);
      }
      return;
    }
    if (m.type === 'need-input') {
      // Interactive SAB input: the worker is blocked in Atomics.wait.
      mmWaitingInput = true;
      mmForward({ type: 'needInput', prompt: m.prompt || '', interactive: true });
      return;
    }
    if (m.type === 'stage' || m.type === 'loadError') {
      mmForward(m);
      return;
    }
    if (m.type === 'pip-result' || m.type === 'pip-list') {
      mmForward(m);
      return;
    }
    if (m.type === 'result') {
      mmWaitingInput = false;
      if (m.ok) {
        mmForward({ type: 'done', exitCode: 0, runMs: m.runMs, files: m.files || {} });
      } else if (m.needInputPrompt !== undefined && m.needInputPrompt !== null) {
        // No SAB: queued stdin ran dry (EOFError). Dart collects one
        // line and re-runs from the top with it queued.
        mmForward({ type: 'needInput', prompt: m.needInputPrompt, interactive: false });
      } else {
        // pyError first so Dart can attach errorType/errorLine to the
        // stderr event that follows.
        mmForward({ type: 'pyError', errorType: m.errorType || 'Error', msg: m.msg || '', line: (m.line === undefined ? null : m.line) });
        mmForward({ type: 'stderr', text: (m.clean || ((m.errorType || 'Error') + ': ' + (m.msg || ''))) + '\n' });
        mmForward({ type: 'done', exitCode: 1, runMs: m.runMs, files: m.files || {} });
      }
      return;
    }
    mmForward(m); // stdout / stderr / info pass through
  };
  mmWorker.onmessageerror = function () {
    mmForward({ type: 'loadError', error: 'worker messageerror (clone failed)' });
  };
  mmWorker.onerror = function (e) {
    if (!mmReady) {
      mmForward({ type: 'loadError',
        error: (e.message || 'worker error (no message — module import ' +
          'or CSP failure is likely)') +
          (e.filename ? ' @ ' + e.filename + ':' + e.lineno : '') });
      return;
    }
    mmForward({ type: 'stderr', text: 'Python worker error: ' + (e.message || 'unknown') + '\n' });
    mmForward({ type: 'done', exitCode: 1 });
  };
  return mmWorker;
}

window.mmRun = function (code, inputs, files) {
  var msg = {
    type: 'run', code: String(code), inputs: inputs || [], files: files || {}
  };
  mmEnsureWorker();
  if (mmReady) mmWorker.postMessage(msg);
  else mmPendingRun = msg;
};

// pip (micropip): install/list. Needs internet — micropip downloads
// wheels from the Pyodide CDN / PyPI. Queued behind readiness like runs.
window.mmPipInstall = function (spec) {
  var msg = { type: 'pip-install', spec: String(spec) };
  mmEnsureWorker();
  if (mmReady) mmWorker.postMessage(msg);
  else mmPendingRun = msg;
};
window.mmPipList = function () {
  var msg = { type: 'pip-list' };
  mmEnsureWorker();
  if (mmReady) mmWorker.postMessage(msg);
  else mmPendingRun = msg;
};

window.mmAnswerInput = function (line) {
  if (!mmInputSab) return;
  var enc = new TextEncoder().encode(String(line));
  var i32 = new Int32Array(mmInputSab, 0, 2);
  var bytes = new Uint8Array(mmInputSab, 8);
  var n = Math.min(enc.length, bytes.length);
  bytes.set(enc.subarray(0, n));
  Atomics.store(i32, 1, n);
  Atomics.store(i32, 0, 1);
  Atomics.notify(i32, 0);
  mmWaitingInput = false;
};

// Graceful stop: interrupt buffer (KeyboardInterrupt) when SAB exists.
// Also wake a worker blocked in interactive input with an empty line so
// the interrupt can land at the next bytecode.
window.mmStop = function () {
  if (mmInterruptSab) new Uint8Array(mmInterruptSab)[0] = 2;
  if (mmWaitingInput) window.mmAnswerInput('');
};

// Hard stop: worker dies, MEMFS vanishes, next run reloads Pyodide.
window.mmTerminate = function () {
  if (mmWorker) { mmWorker.terminate(); mmWorker = null; }
  mmReady = false;
  mmPendingRun = null;
  mmInputSab = null;
  mmInterruptSab = null;
  mmWaitingInput = false;
};

// Preload immediately (v1.3.2 fix): the worker must start when the
// page loads, NOT on first mmRun. Dart waits for 'ready' before
// calling mmRun, so lazy creation deadlocked Python forever
// (Smith phone v1.3.1: 60s TimeoutException, never ready).
window.mmPreload = function () { mmEnsureWorker(); };
mmStage('page-loaded', location.href.replace(/\/t\/[^/]+\//, '/t/<token>/'));
mmEnsureWorker();
</script>
</body>
</html>
''';

/// Python worker script, served as `runner/pyworker.js` (module worker).
///
/// Adapted from the spike proof worker: imports `loadPyodide` from
/// `../pyodide/pyodide.mjs`, indexURL derived from the worker location,
/// SAB interactive input + interrupt buffer when cross-origin isolated,
/// queued-stdin EOF fallback otherwise, student-frame-only structured
/// errors via the `_mm_run` wrapper (code compiled as `main.py`, source
/// lines injected), import fencing, and MEMFS project-file sync.
///
/// Sandbox notes: imports of subprocess/socket/ctypes/multiprocessing
/// are blocked and os.system/os.popen raise PermissionError (their specs
/// exist in Pyodide, so they must be fenced). tkinter/turtle are absent
/// and raise ModuleNotFoundError; the Dart runner appends an honest
/// note. This is a guardrail for learners, **not a security boundary** —
/// Pyodide already runs inside the WebView sandbox with an in-memory
/// filesystem. Do not rely on the blocklist for safety.
const String kPythonWorkerJs = r'''// Mm Code Python worker (Pyodide 314.0.8 / CPython 3.14.2, module worker).
// Dynamic import (not static) so stage messages can be posted before
// and during the import, and import failures surface as loadError
// with a real message instead of a silent worker death.
function mmPostStage(stage, detail) {
  self.postMessage({ type: 'stage', stage: stage, detail: detail || '' });
}
mmPostStage('worker-started');
let loadPyodide;
try {
  mmPostStage('pyodide-importing');
  ({ loadPyodide } = await import('../pyodide/pyodide.mjs'));
  mmPostStage('pyodide-imported');
} catch (err) {
  self.postMessage({ type: 'loadError',
    error: 'pyodide.mjs import failed: ' +
      String((err && err.stack) || (err && err.message) || err) });
  throw err;
}

const INDEX_URL = new URL('../pyodide/', self.location.href).href;
const sabAvailable =
  typeof SharedArrayBuffer !== 'undefined' && self.crossOriginIsolated === true;

// SAB layout: Int32[0]=input state (0 waiting, 1 ready), Int32[1]=byte
// length, UTF-8 bytes at offset 8; interrupt byte in its own 1-byte SAB.
let inputSab = null, inputI32 = null, inputBytes = null, interruptSab = null;
if (sabAvailable) {
  inputSab = new SharedArrayBuffer(8192);
  inputI32 = new Int32Array(inputSab, 0, 2);
  inputBytes = new Uint8Array(inputSab, 8);
  interruptSab = new SharedArrayBuffer(1);
}

let stdinQueue = [];
let eofPrompt = null; // set when input() hits an empty queue (no SAB)

function post(type, extra) {
  const msg = { type: type };
  if (extra) { for (const k in extra) msg[k] = extra[k]; }
  self.postMessage(msg);
}

// Called from Python input() (prelude) with the exact prompt, and from
// the stdin callback with ''. Returns the next line, blocks on SAB for
// interactive input, or returns null for EOF (re-run fallback).
self.mmTakeInput = function (promptText) {
  if (stdinQueue.length > 0) return stdinQueue.shift();
  if (inputSab) {
    post('need-input', { prompt: String(promptText == null ? '' : promptText) });
    Atomics.wait(inputI32, 0, 0);
    const len = Atomics.load(inputI32, 1);
    const text = new TextDecoder().decode(inputBytes.slice(0, len));
    Atomics.store(inputI32, 0, 0);
    return text;
  }
  eofPrompt = String(promptText == null ? '' : promptText);
  return null;
};

post('info', { text: 'Python ကို စတင်နေပါသည်… (Loading Python…)\n' });
mmPostStage('pyodide-loading', INDEX_URL.replace(/\/t\/[^/]+\//, '/t/<token>/'));
const t0 = performance.now();
let pyodide;
try {
  pyodide = await loadPyodide({ indexURL: INDEX_URL });
} catch (err) {
  self.postMessage({ type: 'loadError',
    error: 'loadPyodide failed: ' +
      String((err && err.stack) || (err && err.message) || err) });
  throw err;
}
mmPostStage('pyodide-loaded');
const loadMs = Math.round(performance.now() - t0);

// Exact-byte stdout/stderr (preserves prompts without newline and
// print(..., end='')). Dart coalesces chunks and caps total output.
const stdoutDecoder = new TextDecoder();
const stderrDecoder = new TextDecoder();
pyodide.setStdout({
  write: (buf) => {
    post('stdout', { text: stdoutDecoder.decode(buf, { stream: true }) });
    return buf.length;
  }
});
pyodide.setStderr({
  write: (buf) => {
    post('stderr', { text: stderrDecoder.decode(buf, { stream: true }) });
    return buf.length;
  }
});
if (interruptSab) pyodide.setInterruptBuffer(new Uint8Array(interruptSab));
pyodide.setStdin({
  stdin: () => {
    const line = self.mmTakeInput('');
    return line === null ? null : line + '\n'; // null -> EOFError
  },
  isatty: false
});

// Prelude: input() with exact prompt + import fencing. Installed once;
// user code itself runs in a fresh globals dict per run (_mm_run).
pyodide.runPython([
  'import builtins as _mm_builtins',
  'import sys as _mm_sys',
  'from js import mmTakeInput as _mm_take_input',
  '',
  '_mm_blocked = {"subprocess", "socket", "ctypes", "multiprocessing"}',
  '_mm_real_import = _mm_builtins.__import__',
  'def _mm_import(name, globals=None, locals=None, fromlist=(), level=0):',
  '    top = name.split(".")[0]',
  '    if level == 0 and top in _mm_blocked:',
  '        raise ModuleNotFoundError(',
  '            "No module named \'" + top + "\' (blocked in Mm Code sandbox)")',
  '    return _mm_real_import(name, globals, locals, fromlist, level)',
  '_mm_builtins.__import__ = _mm_import',
  '',
  'try:',
  '    import os as _mm_os',
  '    def _mm_no_shell(*args, **kwargs):',
  '        raise PermissionError("Shell access is blocked in Mm Code sandbox")',
  '    _mm_os.system = _mm_no_shell',
  '    _mm_os.popen = _mm_no_shell',
  'except Exception:',
  '    pass',
  '',
  'def _mm_input(prompt=""):',
  '    if prompt:',
  '        _mm_sys.stdout.write(str(prompt))',
  '        _mm_sys.stdout.flush()',
  '    line = _mm_take_input(str(prompt))',
  '    if line is None:',
  '        raise EOFError("EOF when reading a line")',
  '    return line',
  '_mm_builtins.input = _mm_input',
  ''
].join('\n'));

// Student-frame-only traceback + structured error (spike-proven):
// compile as main.py, keep only main.py frames, inject source lines.
pyodide.runPython(`
import traceback, json
def _mm_run(code, filename='main.py'):
    src_lines = code.splitlines()
    g = {'__name__': '__main__'}
    try:
        exec(compile(code, filename, 'exec'), g)
        return json.dumps({'ok': True})
    except BaseException as e:
        frames = [f for f in traceback.extract_tb(e.__traceback__) if f.filename == filename]
        lines = ['Traceback (most recent call last):']
        for f in frames:
            lines.append(f'  File "{f.filename}", line {f.lineno}')
            if 1 <= f.lineno <= len(src_lines):
                lines.append('    ' + src_lines[f.lineno - 1].strip())
        lines += [l.rstrip('\\n') for l in traceback.format_exception_only(type(e), e)]
        return json.dumps({'ok': False, 'errorType': type(e).__name__, 'msg': str(e),
                           'line': frames[-1].lineno if frames else getattr(e, 'lineno', None),
                           'clean': '\\n'.join(lines)})
`);

// MEMFS project-file sync. Files vanish when the worker dies, so Dart
// sends project files before each run and we return changed/new text
// files after. Limits: plain relative names (subfolders ok, no '..'),
// max 50 files, 64 KB each, 256 KB total; binary files are skipped and
// deletions are not reported.
const MM_CWD = '/home/pyodide';
function mmSafeName(name) {
  return typeof name === 'string' && name.length > 0 && name.length <= 200 &&
    name.charAt(0) !== '/' && name.indexOf('..') === -1 &&
    name.indexOf('\\') === -1;
}
function mmWriteFiles(files) {
  for (const name in files) {
    if (!mmSafeName(name)) continue;
    const path = MM_CWD + '/' + name;
    const dir = path.substring(0, path.lastIndexOf('/'));
    try { pyodide.FS.mkdirTree(dir); } catch (e) { /* exists */ }
    try { pyodide.FS.writeFile(path, String(files[name])); } catch (e) { /* skip */ }
  }
}
function mmReadChangedFiles(before) {
  const out = {};
  let total = 0;
  const walk = (dir, prefix, depth) => {
    if (depth > 3 || Object.keys(out).length >= 50) return;
    let entries = [];
    try { entries = pyodide.FS.readdir(dir); } catch (e) { return; }
    for (const entry of entries) {
      if (entry === '.' || entry === '..') continue;
      const path = dir + '/' + entry;
      const rel = prefix ? prefix + '/' + entry : entry;
      let stat;
      try { stat = pyodide.FS.stat(path); } catch (e) { continue; }
      if (pyodide.FS.isDir(stat.mode)) { walk(path, rel, depth + 1); continue; }
      if (stat.size > 65536) continue;
      let text;
      try {
        text = new TextDecoder('utf-8', { fatal: true })
          .decode(pyodide.FS.readFile(path));
      } catch (e) { continue; } // binary: skip
      if (before[rel] === text) continue;
      total += text.length;
      if (total > 262144) return;
      out[rel] = text;
    }
  };
  walk(MM_CWD, '', 0);
  return out;
}

const pythonVersion = pyodide.runPython(
  'import sys; ".".join(str(x) for x in sys.version_info[:3])');
post('ready', {
  loadMs: loadMs, sab: sabAvailable,
  crossOriginIsolated: self.crossOriginIsolated === true,
  pythonVersion: String(pythonVersion),
  inputSab: inputSab, interruptSab: interruptSab
});

// ---- pip via micropip -------------------------------------------------
// micropip itself downloads from the Pyodide CDN on first use
// (packageBaseUrl defaults to jsdelivr), and micropip.install()
// downloads wheels from the CDN (Pyodide-built packages) or PyPI
// (pure-Python wheels). All of this needs internet; errors are the
// real micropip errors, forwarded verbatim. Installed packages live
// in this worker's memory only — Dart persists the list and asks to
// re-install after a worker restart.
let mmMicropipReady = null;
function mmEnsureMicropip() {
  if (!mmMicropipReady) {
    mmMicropipReady = (async () => {
      await pyodide.loadPackage('micropip');
      return pyodide.pyimport('micropip');
    })();
    // A failed download must not poison later attempts.
    mmMicropipReady.catch(() => { mmMicropipReady = null; });
  }
  return mmMicropipReady;
}

function mmInstalledList(micropip) {
  try {
    const listed = micropip.list().toJs({ dict_converter: Object.fromEntries });
    return Object.keys(listed).sort().map((name) => ({
      name: name,
      version: String((listed[name] && listed[name].version) || '')
    }));
  } catch (e) {
    return Object.keys(pyodide.loadedPackages || {}).sort()
      .map((name) => ({ name: name, version: '' }));
  }
}

async function mmPipInstall(spec) {
  try {
    const micropip = await mmEnsureMicropip();
    await micropip.install(spec);
    post('pip-result', {
      ok: true, spec: spec, error: '',
      installed: mmInstalledList(micropip)
    });
  } catch (e) {
    let installed = [];
    try {
      const micropip = await mmEnsureMicropip();
      installed = mmInstalledList(micropip);
    } catch (ignored) { /* micropip itself failed to download */ }
    post('pip-result', {
      ok: false, spec: spec,
      error: String((e && e.message) || e),
      installed: installed
    });
  }
}

async function mmPipList() {
  try {
    const micropip = await mmEnsureMicropip();
    post('pip-list', { ok: true, error: '', installed: mmInstalledList(micropip) });
  } catch (e) {
    post('pip-list', {
      ok: false, error: String((e && e.message) || e), installed: []
    });
  }
}

self.onmessage = (ev) => {
  const msg = ev.data || {};
  if (msg.type === 'pip-install') { mmPipInstall(String(msg.spec || '')); return; }
  if (msg.type === 'pip-list') { mmPipList(); return; }
  if (msg.type !== 'run') return;
  stdinQueue = Array.isArray(msg.inputs) ? msg.inputs.slice() : [];
  eofPrompt = null;
  const files = (msg.files && typeof msg.files === 'object') ? msg.files : {};
  mmWriteFiles(files);
  pyodide.globals.set('_mm_code', String(msg.code));
  const start = performance.now();
  let result;
  try {
    result = JSON.parse(pyodide.runPython('_mm_run(_mm_code)'));
  } catch (e) {
    // KeyboardInterrupt from the interrupt buffer can land here, outside
    // _mm_run's catch, in some paths.
    result = {
      ok: false, errorType: e.type || e.name || 'Error',
      msg: String(e.message || e),
      clean: String(e.message || e), line: null
    };
  }
  result.runMs = Math.round(performance.now() - start);
  result.files = mmReadChangedFiles(files);
  if (!result.ok && result.errorType === 'EOFError' && eofPrompt !== null) {
    result.needInputPrompt = eofPrompt;
  }
  post('result', result);
};
''';
