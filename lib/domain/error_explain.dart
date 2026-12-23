/// Burmese explanations for runtime errors.
///
/// This is Mm Code's core differentiator: a beginner who hits a
/// NameError sees, in Burmese, what happened and how to fix it,
/// instead of only an English traceback.
///
/// Two entry points for Python:
/// * [explainPythonErrorType] — the runtime returns structured errors
///   `{errorType, msg, line, cleanTraceback}`, so screens should call
///   this directly with the type name.
/// * [explainPythonError] — parses a raw stderr/traceback string and
///   delegates to [explainPythonErrorType]. Kept for fallback paths.
///
/// Lesson links use the verified AtuThin course URL pattern
/// atuthin.com/<slug> (python / js / mysql). Do not invent deeper
/// lesson URLs; link to the course page only.
const String _pythonLessonUrl = 'https://www.atuthin.com/python';
const String _jsLessonUrl = 'https://www.atuthin.com/js';
const String _sqlLessonUrl = 'https://www.atuthin.com/mysql';

/// A Burmese explanation of one error.
class ErrorExplanation {
  /// Machine name of the error, e.g. `NameError`, `ReferenceError`,
  /// or a short SQL category such as `NoSuchTable`.
  final String errorType;

  /// Short Burmese title, e.g. "နာမည် မတွေ့ပါ".
  final String titleMm;

  /// What happened, in Burmese.
  final String explainMm;

  /// How to fix it, in Burmese.
  final String fixMm;

  /// AtuThin link for further reading.
  final String lessonUrl;

  const ErrorExplanation({
    required this.errorType,
    required this.titleMm,
    required this.explainMm,
    required this.fixMm,
    this.lessonUrl = _pythonLessonUrl,
  });
}

ErrorExplanation _e(
  String type,
  String title,
  String explain,
  String fix, {
  String lessonUrl = _pythonLessonUrl,
}) {
  return ErrorExplanation(
    errorType: type,
    titleMm: title,
    explainMm: explain,
    fixMm: fix,
    lessonUrl: lessonUrl,
  );
}

ErrorExplanation _eJs(String type, String title, String explain, String fix) {
  return _e(type, title, explain, fix, lessonUrl: _jsLessonUrl);
}

ErrorExplanation _eSql(
    String type, String title, String explain, String fix) {
  return _e(type, title, explain, fix, lessonUrl: _sqlLessonUrl);
}

// ---------------------------------------------------------------------------
// Python
// ---------------------------------------------------------------------------

final Map<String, ErrorExplanation> _pythonExplanations =
    <String, ErrorExplanation>{
  'NameError': _e(
    'NameError',
    'နာမည် မတွေ့ပါ (NameError)',
    'မသတ်မှတ်ရသေးတဲ့ variable နာမည် ဒါမှမဟုတ် function နာမည်ကို သုံးမိတာပါ။ '
        'စာလုံးပေါင်း မှားနေတာ ဒါမှမဟုတ် တန်ဖိုး အရင် မထည့်ရသေးတာ ဖြစ်နိုင်ပါတယ်။',
    'နာမည်ကို စာလုံးပေါင်း အတိအကျ ပြန်စစ်ပါ (အကြီးအသေး စာလုံး ကွာရင်လည်း မတူပါ)။ '
        'သုံးခင် variable ကို တန်ဖိုး အရင် ထည့်ထားပါ၊ ဥပမာ x = 5 လို့ အရင် ရေးပါ။',
  ),
  'IndentationError': _e(
    'IndentationError',
    'Indent (နေရာလွတ်) မှားနေပါတယ် (IndentationError)',
    'Python မှာ စာကြောင်း အစမှာ ထားတဲ့ နေရာလွတ် (indent) က block ကို '
        'ခွဲခြားတာပါ။ indent ပမာဏ မညီတာ ဒါမှမဟုတ် မလိုအပ်တဲ့ နေရာမှာ '
        'indent ဝင်နေတာကြောင့် ဒီ error တက်တာပါ။',
    'if / for / while / def အောက်က စာကြောင်းတွေကို နေရာလွတ် ၄ ခု စီ '
        'ညီညီ ထားပါ။ Tab နဲ့ space ကို ရောမသုံးပါနဲ့။ မလိုတဲ့ နေရာလွတ် '
        'ပိုနေရင် ဖျက်ပါ။',
  ),
  'SyntaxError': _e(
    'SyntaxError',
    'ရေးပုံ မှားနေပါတယ် (SyntaxError)',
    'Code ရေးပုံ စည်းကမ်းနဲ့ မညီတာပါ။ ကွင်းပိတ် မပါတာ၊ colon (:) '
        'မေ့နေတာ၊ quote မပိတ်တာတွေ အဖြစ်များပါတယ်။',
    'Error ပြတဲ့ စာကြောင်းနဲ့ သူ့အပေါ် စာကြောင်းကို သေချာ ပြန်ဖတ်ပါ။ '
        'ကွင်း ( ) [ ] { } အဖွင့်အပိတ် ညီရဲ့လား၊ if/for/def နောက်မှာ '
        'colon (:) ပါရဲ့လား၊ quote အဖွင့်အပိတ် ညီရဲ့လား စစ်ပါ။',
  ),
  'TypeError': _e(
    'TypeError',
    'အမျိုးအစား မကိုက်ပါ (TypeError)',
    'မကိုက်တဲ့ အမျိုးအစားတွေကို တွဲသုံးမိတာပါ။ ဥပမာ စာသား (string) '
        'နဲ့ ကိန်းဂဏန်း (number) ကို တိုက်ရိုက် ပေါင်းတာ၊ function ကို '
        'လိုအပ်တဲ့ အရေအတွက်နဲ့ မတူတဲ့ argument ပေးတာတွေ ဖြစ်နိုင်ပါတယ်။',
    'တန်ဖိုးတွေရဲ့ အမျိုးအစားကို type() နဲ့ စစ်ကြည့်ပါ။ ကိန်းဂဏန်း '
        'လိုရင် int() / float()၊ စာသား လိုရင် str() နဲ့ ပြောင်းပါ။ '
        'function ကို ခေါ်ရင် argument အရေအတွက် မှန်ရဲ့လား စစ်ပါ။',
  ),
  'ValueError': _e(
    'ValueError',
    'တန်ဖိုး မမှန်ပါ (ValueError)',
    'အမျိုးအစားတော့ မှန်ပေမယ့် တန်ဖိုးက လက်မခံနိုင်တဲ့ တန်ဖိုး '
        'ဖြစ်နေတာပါ။ ဥပမာ int("abc") လို စာသားကို ကိန်းဂဏန်း '
        'ပြောင်းဖို့ ကြိုးစားတာမျိုးပါ။',
    'ထည့်လိုက်တဲ့ တန်ဖိုးကို ပြန်စစ်ပါ။ input() က ရတဲ့ တန်ဖိုးက '
        'အမြဲ စာသား (string) ဖြစ်လို့ ကိန်းဂဏန်း လိုရင် int() နဲ့ '
        'ပြောင်းခင် ဂဏန်း ဟုတ်/မဟုတ် စစ်ပါ။',
  ),
  'IndexError': _e(
    'IndexError',
    'နေရာ (index) ကျော်သွားပါတယ် (IndexError)',
    'List ဒါမှမဟုတ် string ထဲမှာ မရှိတဲ့ နေရာ (index) ကို '
        'ယူဖို့ ကြိုးစားတာပါ။ ဥပမာ အစိတ်အပိုင်း ၃ ခု ရှိတဲ့ list မှာ '
        'index 5 ကို ယူတာမျိုးပါ။',
    'Index က 0 ကနေ စပါတယ်။ အစိတ်အပိုင်း ၃ ခု ရှိရင် နောက်ဆုံး '
        'index က 2 ပါ။ len() နဲ့ အရှည်ကို စစ်ပြီး index က အရှည်ထက် '
        'ငယ်အောင် ထားပါ။',
  ),
  'KeyError': _e(
    'KeyError',
    'Key မတွေ့ပါ (KeyError)',
    'Dictionary ထဲမှာ မရှိတဲ့ key ကို ယူဖို့ ကြိုးစားတာပါ။ '
        'key စာလုံးပေါင်း မှားနေတာလည်း ဖြစ်နိုင်ပါတယ်။',
    'key နာမည်ကို စာလုံးပေါင်း အတိအကျ စစ်ပါ။ မရှိရင် default '
        'တန်ဖိုး ပြန်ရအောင် dict.get(key, default) ကို သုံးပါ၊ '
        'ဒါမှမဟုတ် "key in dict" နဲ့ အရင် စစ်ပါ။',
  ),
  'ZeroDivisionError': _e(
    'ZeroDivisionError',
    'သုညနဲ့ စားလို့ မရပါ (ZeroDivisionError)',
    'ကိန်းဂဏန်းတစ်ခုကို သုည (0) နဲ့ စားမိတာပါ။ သင်္ချာအရ '
        'သုညနဲ့ စားတာ အဓိပ္ပာယ် မရှိလို့ Python က error ပြတာပါ။',
    'စားခင် စားမယ့် ကိန်းက သုည ဟုတ်/မဟုတ် စစ်ပါ။ '
        'ဥပမာ if b != 0: print(a / b) လို့ အရင် စစ်ပြီးမှ စားပါ။',
  ),
  'AttributeError': _e(
    'AttributeError',
    'ဒီအရာမှာ အဲဒီ attribute/method မရှိပါ (AttributeError)',
    'Object တစ်ခုမှာ မရှိတဲ့ attribute ဒါမှမဟုတ် method ကို '
        'သုံးဖို့ ကြိုးစားတာပါ။ ဥပမာ ကိန်းဂဏန်းမှာ .append() '
        'သုံးတာ၊ method နာမည် စာလုံးပေါင်း မှားတာမျိုးပါ။',
    'Variable ရဲ့ အမျိုးအစားကို type() နဲ့ စစ်ပါ။ method နာမည် '
        'စာလုံးပေါင်း မှန်ရဲ့လား၊ အဲဒီ အမျိုးအစားအတွက် အဲဒီ method '
        'ရှိရဲ့လား ပြန်ကြည့်ပါ။',
  ),
  'ModuleNotFoundError': _e(
    'ModuleNotFoundError',
    'Module မတွေ့ပါ (ModuleNotFoundError)',
    'import လုပ်တဲ့ module ကို မတွေ့တာပါ။ နာမည် စာလုံးပေါင်း '
        'မှားနေတာ ဒါမှမဟုတ် Mm Code ထဲမှာ မပါတဲ့ library ကို '
        'သုံးဖို့ ကြိုးစားတာ ဖြစ်နိုင်ပါတယ်။',
    'Module နာမည်ကို စာလုံးပေါင်း စစ်ပါ။ Mm Code က offline '
        'ဖြစ်လို့ အပြင် library တွေ ထပ်သွင်းလို့ မရပါ — Python '
        'အခြေခံ library (math, random, json စသည်) တွေကိုပဲ သုံးပါ။',
  ),
  'ImportError': _e(
    'ImportError',
    'Import လုပ်လို့ မရပါ (ImportError)',
    'Module ကို import လုပ်တဲ့နေရာမှာ ပြဿနာ ရှိတာပါ။ module '
        'ထဲမှာ မရှိတဲ့ နာမည်ကို import လုပ်မိတာ ဖြစ်နိုင်ပါတယ်။',
    'import လုပ်တဲ့ နာမည်တွေ အဲဒီ module ထဲမှာ တကယ် ရှိရဲ့လား '
        'စာလုံးပေါင်းပါ စစ်ပါ။ ဥပမာ from math import sqrt မှာ '
        'sqrt က math ထဲမှာ ရှိပါတယ်။',
  ),
  'RecursionError': _e(
    'RecursionError',
    'Function က ကိုယ့်ကိုယ်ကို အဆုံးမရှိ ခေါ်နေပါတယ် (RecursionError)',
    'Function တစ်ခုက ကိုယ့်ကိုယ်ကို ပြန်ခေါ်တာ (recursion) '
        'အကြိမ်ရေ အရမ်း များသွားတာပါ။ ရပ်မယ့် အခြေအနေ (base case) '
        'မပါတာ ဒါမှမဟုတ် base case ကို မရောက်တာကြောင့် ဖြစ်ပါတယ်။',
    'Function ထဲမှာ ရပ်မယ့် အခြေအနေ (base case) ပါရဲ့လား စစ်ပါ၊ '
        'ဥပမာ if n <= 0: return။ ပြန်ခေါ်တိုင်း ပြဿနာက သေးသေး '
        'သွားအောင် လုပ်ပါ (n - 1 လိုမျိုး)။',
  ),
  'FileNotFoundError': _e(
    'FileNotFoundError',
    'File မတွေ့ပါ (FileNotFoundError)',
    'ဖွင့်ဖို့ ကြိုးစားတဲ့ file ကို မတွေ့တာပါ။ Mm Code ထဲမှာ '
        'ဖုန်းထဲက file တွေကို တိုက်ရိုက် ဖွင့်လို့ မရပါ။',
    'File နာမည်နဲ့ လမ်းကြောင်း (path) ကို စစ်ပါ။ လေ့ကျင့်ခန်းတွေမှာ '
        'file ဖတ်မယ့်အစား data ကို code ထဲမှာ variable အနေနဲ့ '
        'တိုက်ရိုက် ရေးထားပါ။',
  ),
  'StopIteration': _e(
    'StopIteration',
    'နောက်ထပ် တန်ဖိုး မရှိတော့ပါ (StopIteration)',
    'Iterator ထဲက တန်ဖိုးတွေ ကုန်သွားတဲ့အခါ next() ကို '
        'ထပ်ခေါ်မိတာပါ။',
    'next() ခေါ်ခင် တန်ဖိုး ကျန်သေးလား စစ်ပါ၊ ဒါမှမဟုတ် '
        'next(iterator, default) လို့ default တန်ဖိုး ထည့်သုံးပါ။ '
        'အများအားဖြင့် for loop သုံးတာက ပိုလုံခြုံပါတယ်။',
  ),
  'AssertionError': _e(
    'AssertionError',
    'Assert စစ်ဆေးချက် မအောင်ပါ (AssertionError)',
    'assert နောက်က အခြေအနေက မမှန် (False) ဖြစ်နေတာပါ။ '
        'ကိုယ် မျှော်လင့်ထားတဲ့ တန်ဖိုးနဲ့ တကယ့် တန်ဖိုး မတူလို့ '
        'ဖြစ်ပါတယ်။',
    'Assert ထဲက တန်ဖိုးတွေကို print() ထုတ်ကြည့်ပြီး ဘယ်တန်ဖိုး '
        'လွဲနေလဲ ရှာပါ။ မျှော်လင့်ချက်က မှန်ရဲ့လားလည်း ပြန်စစ်ပါ။',
  ),
  'EOFError': _e(
    'EOFError',
    'Input ကုန်သွားပါပြီ (EOFError)',
    'input() ကို ခေါ်ပေမယ့် ထည့်ပေးစရာ input မကျန်တော့တာပါ။ '
        'လေ့ကျင့်ခန်းမှာ ပေးထားတဲ့ input စာကြောင်း အရေအတွက်ထက် '
        'input() ကို ပိုခေါ်မိရင် ဒီ error တက်ပါတယ်။',
    'input() ခေါ်တဲ့ အကြိမ်ရေကို စစ်ပါ။ လိုအပ်တဲ့ အကြိမ်ရေပဲ '
        'ခေါ်ပါ။ loop ထဲမှာ input() ခေါ်နေရင် loop ရပ်မယ့် '
        'အခြေအနေ ပါရဲ့လား စစ်ပါ။',
  ),
  'KeyboardInterrupt': _e(
    'KeyboardInterrupt',
    'Program ကို ရပ်လိုက်ပါတယ် (KeyboardInterrupt)',
    'Program run နေတုန်း ရပ်ပစ်လိုက်တာပါ။ Stop ခလုတ်ကို '
        'နှိပ်လိုက်ရင် ဒါမှမဟုတ် အချိန်ကျော်လို့ ရပ်လိုက်ရင် '
        'ဒီ message ပေါ်နိုင်ပါတယ်။ Code မှားတာ မဟုတ်ပါ။',
    'Program က အဆုံးမရှိ loop ပတ်နေရင် loop ရပ်မယ့် အခြေအနေကို '
        'စစ်ပါ — loop ထဲက variable က ပြောင်းနေရဲ့လား၊ အခြေအနေက '
        'တစ်ချိန်ချိန်မှာ False ဖြစ်မှာလား ကြည့်ပါ။',
  ),
  'MemoryError': _e(
    'MemoryError',
    'Memory မလုံလောက်ပါ (MemoryError)',
    'Program က memory အရမ်း များများ သုံးဖို့ ကြိုးစားတာပါ။ '
        'အရမ်း ကြီးတဲ့ list ဆောက်တာ ဒါမှမဟုတ် အဆုံးမရှိ data '
        'စုတာကြောင့် ဖြစ်နိုင်ပါတယ်။',
    'Data ပမာဏကို လျှော့ပါ။ အရမ်း ကြီးတဲ့ range/list ကို '
        'တစ်ခါတည်း မဆောက်ဘဲ တစ်ခုချင်း လုပ်ဆောင်ပါ။ '
        'loop က အဆုံးမရှိ data ထည့်နေလား စစ်ပါ။',
  ),
  'TimeoutError': _e(
    'TimeoutError',
    'အချိန် ကျော်သွားပါပြီ (TimeoutError)',
    'Program က သတ်မှတ်ထားတဲ့ အချိန်အတွင်း မပြီးလို့ ရပ်လိုက်တာပါ။ '
        'အများအားဖြင့် အဆုံးမရှိ loop (infinite loop) ကြောင့် '
        'ဖြစ်ပါတယ်။',
    'Loop ရပ်မယ့် အခြေအနေကို စစ်ပါ။ loop ထဲမှာ variable က '
        'တကယ် ပြောင်းနေရဲ့လား (ဥပမာ i += 1 ပါရဲ့လား)၊ '
        'အခြေအနေက False ဖြစ်နိုင်ရဲ့လား ကြည့်ပါ။',
  ),
};

/// Explains a Python error given its type name (and message, kept for
/// future message-specific hints; currently the explanation is chosen
/// by type). This is the primary entry point for the structured
/// runtime errors `{errorType, msg, line, cleanTraceback}`.
///
/// Unknown `*Error` / `*Exception` types get a generic Burmese
/// explanation naming the type. Returns null only when [errorType]
/// is empty.
ErrorExplanation? explainPythonErrorType(String errorType, String message) {
  final String type = errorType.trim();
  if (type.isEmpty) return null;
  final ErrorExplanation? known = _pythonExplanations[type];
  if (known != null) return known;
  // Some runtimes prefix with the module, e.g. "builtins.NameError".
  final int dot = type.lastIndexOf('.');
  if (dot != -1 && dot + 1 < type.length) {
    final ErrorExplanation? short =
        _pythonExplanations[type.substring(dot + 1)];
    if (short != null) return short;
  }
  return _e(
    type,
    'Error တက်ပါတယ် ($type)',
    'Program run တဲ့အခါ $type ဆိုတဲ့ error တက်ပါတယ်။ '
        'အပေါ်က error message ကို သေချာ ဖတ်ကြည့်ပါ — ဘယ်စာကြောင်း၊ '
        'ဘာကြောင့် ဆိုတာ ပြောပြထားပါတယ်။',
    'Error ပြတဲ့ စာကြောင်းကို ပြန်စစ်ပါ။ variable နာမည်၊ တန်ဖိုး '
        'အမျိုးအစား၊ ကွင်းအဖွင့်အပိတ် တွေကို တစ်ခုချင်း စစ်ကြည့်ပါ။',
  );
}

/// Explains a Python error from raw stderr / traceback text by
/// parsing the last `TypeName: message` line and delegating to
/// [explainPythonErrorType]. Returns null when no error line is found.
ErrorExplanation? explainPythonError(String stderr) {
  final RegExp re = RegExp(
    r'^([A-Za-z_][A-Za-z0-9_.]*(?:Error|Exception|Interrupt|Exit|Iteration))\s*:\s*(.*)$',
    multiLine: true,
  );
  RegExpMatch? last;
  for (final RegExpMatch m in re.allMatches(stderr)) {
    last = m;
  }
  if (last == null) {
    // Tracebacks sometimes end with a bare type name and no message,
    // e.g. "KeyboardInterrupt" or "StopIteration".
    final RegExp bare = RegExp(
      r'^([A-Za-z_][A-Za-z0-9_.]*(?:Error|Exception|Interrupt|Exit|Iteration))\s*$',
      multiLine: true,
    );
    for (final RegExpMatch m in bare.allMatches(stderr)) {
      last = m;
    }
    if (last == null) return null;
    return explainPythonErrorType(last.group(1)!, '');
  }
  return explainPythonErrorType(last.group(1)!, last.group(2) ?? '');
}

/// Extracts the line number from the last `File "...", line N` frame
/// of a Python traceback. Returns null when there is no such frame.
int? extractPythonErrorLine(String stderr) {
  final RegExp re = RegExp(r'File\s+"[^"]*",\s+line\s+(\d+)');
  RegExpMatch? last;
  for (final RegExpMatch m in re.allMatches(stderr)) {
    last = m;
  }
  if (last == null) return null;
  return int.tryParse(last.group(1)!);
}

// ---------------------------------------------------------------------------
// JavaScript
// ---------------------------------------------------------------------------

final Map<String, ErrorExplanation> _jsExplanations =
    <String, ErrorExplanation>{
  'ReferenceError': _eJs(
    'ReferenceError',
    'နာမည် မတွေ့ပါ (ReferenceError)',
    'မသတ်မှတ်ရသေးတဲ့ variable နာမည်ကို သုံးမိတာပါ။ '
        'let / const / var နဲ့ အရင် မကြေညာရသေးတာ ဒါမှမဟုတ် '
        'စာလုံးပေါင်း မှားနေတာ ဖြစ်နိုင်ပါတယ်။',
    'Variable ကို သုံးခင် let ဒါမှမဟုတ် const နဲ့ အရင် ကြေညာပါ။ '
        'နာမည် စာလုံးပေါင်း (အကြီးအသေး အပါအဝင်) အတိအကျ '
        'တူရဲ့လား စစ်ပါ။',
  ),
  'TypeError': _eJs(
    'TypeError',
    'အမျိုးအစား မကိုက်ပါ (TypeError)',
    'မကိုက်တဲ့ အမျိုးအစားပေါ်မှာ လုပ်ဆောင်ချက် လုပ်မိတာပါ။ '
        'ဥပမာ undefined ဒါမှမဟုတ် null ပေါ်မှာ property ယူတာ၊ '
        'function မဟုတ်တာကို function လို ခေါ်တာမျိုးပါ။',
    'တန်ဖိုးက undefined / null ဖြစ်နေလား console.log() နဲ့ '
        'စစ်ကြည့်ပါ။ method နာမည် စာလုံးပေါင်းနဲ့ အဲဒီ တန်ဖိုးရဲ့ '
        'အမျိုးအစား ကိုက်ရဲ့လား ကြည့်ပါ။',
  ),
  'SyntaxError': _eJs(
    'SyntaxError',
    'ရေးပုံ မှားနေပါတယ် (SyntaxError)',
    'Code ရေးပုံ စည်းကမ်းနဲ့ မညီတာပါ။ ကွင်းပိတ် မပါတာ၊ '
        'quote မပိတ်တာ၊ မလိုတဲ့ သင်္ကေတ ပါနေတာတွေ အဖြစ်များပါတယ်။',
    'Error ပြတဲ့ စာကြောင်းနဲ့ သူ့အပေါ် စာကြောင်းကို ပြန်ဖတ်ပါ။ '
        'ကွင်း ( ) { } [ ] အဖွင့်အပိတ် ညီရဲ့လား၊ quote ပိတ်ရဲ့လား '
        'စစ်ပါ။',
  ),
  'RangeError': _eJs(
    'RangeError',
    'တန်ဖိုး အတိုင်းအတာ ကျော်သွားပါတယ် (RangeError)',
    'တန်ဖိုးက လက်ခံနိုင်တဲ့ အတိုင်းအတာထက် ကျော်နေတာပါ။ '
        'Function က ကိုယ့်ကိုယ်ကို အဆုံးမရှိ ပြန်ခေါ်ရင်လည်း '
        '(call stack ပြည့်ရင်) ဒီ error တက်ပါတယ်။',
    'Array အရှည်၊ ကိန်းဂဏန်း တန်ဖိုးတွေကို စစ်ပါ။ recursion '
        'သုံးထားရင် ရပ်မယ့် အခြေအနေ (base case) ပါရဲ့လား စစ်ပါ။',
  ),
  'URIError': _eJs(
    'URIError',
    'URI ပုံစံ မှားနေပါတယ် (URIError)',
    'encodeURI / decodeURI လို function တွေကို ပုံစံ မမှန်တဲ့ '
        'စာသား ပေးမိတာပါ။',
    'ပေးလိုက်တဲ့ စာသားက မှန်ကန်တဲ့ URI/URL ပုံစံ ဟုတ်/မဟုတ် '
        'စစ်ပါ။ % သင်္ကေတ နောက်မှာ ဂဏန်း နှစ်လုံး ပါရပါမယ်။',
  ),
};

/// Explains a JavaScript error message such as
/// `ReferenceError: x is not defined`. Unknown `*Error` types get a
/// generic Burmese explanation. Returns null when no error type is
/// recognisable in [message].
ErrorExplanation? explainJsError(String message) {
  final RegExp re = RegExp(r'([A-Za-z_][A-Za-z0-9_]*Error)\b');
  final RegExpMatch? m = re.firstMatch(message);
  if (m == null) return null;
  final String type = m.group(1)!;
  final ErrorExplanation? known = _jsExplanations[type];
  if (known != null) return known;
  return _eJs(
    type,
    'Error တက်ပါတယ် ($type)',
    'Program run တဲ့အခါ $type ဆိုတဲ့ error တက်ပါတယ်။ '
        'အပေါ်က error message ကို သေချာ ဖတ်ကြည့်ပါ။',
    'Error ပြတဲ့ စာကြောင်းကို ပြန်စစ်ပါ။ variable နာမည်၊ တန်ဖိုး '
        'အမျိုးအစား၊ ကွင်းအဖွင့်အပိတ် တွေကို တစ်ခုချင်း စစ်ကြည့်ပါ။',
  );
}

/// Extracts a line number from a JS error message containing a
/// `line N` pattern (e.g. `SyntaxError: ... (line 3)`), else null.
/// QuickJS-style messages do not always carry one — callers must
/// handle null.
int? extractJsErrorLine(String message) {
  final RegExp re = RegExp(r'\bline\s+(\d+)\b', caseSensitive: false);
  final RegExpMatch? m = re.firstMatch(message);
  if (m == null) return null;
  return int.tryParse(m.group(1)!);
}

// ---------------------------------------------------------------------------
// SQL
// ---------------------------------------------------------------------------

/// Explains a SQLite error message in Burmese. Matching is by
/// substring (SQLite messages are stable English), covering the
/// common beginner cases; anything else gets a generic explanation.
/// Returns null only for an empty message.
ErrorExplanation? explainSqlError(String message) {
  final String msg = message.trim();
  if (msg.isEmpty) return null;
  final String lower = msg.toLowerCase();

  if (lower.contains('no such table')) {
    return _eSql(
      'NoSuchTable',
      'Table မတွေ့ပါ (no such table)',
      'Query ထဲမှာ ရေးထားတဲ့ table နာမည်ကို database ထဲမှာ '
          'မတွေ့တာပါ။ စာလုံးပေါင်း မှားနေတာ အဖြစ်များပါတယ်။',
      'Table နာမည်ကို စာလုံးပေါင်း အတိအကျ စစ်ပါ။ ဒီလေ့ကျင့်ခန်း '
          'database ထဲမှာ ရှိတဲ့ table နာမည်တွေကိုပဲ သုံးပါ။',
    );
  }
  if (lower.contains('no such column')) {
    return _eSql(
      'NoSuchColumn',
      'Column မတွေ့ပါ (no such column)',
      'Query ထဲမှာ ရေးထားတဲ့ column နာမည်ကို အဲဒီ table ထဲမှာ '
          'မတွေ့တာပါ။',
      'Column နာမည်ကို စာလုံးပေါင်း စစ်ပါ။ အဲဒီ column က တခြား '
          'table ထဲမှာ ရှိနေရင် JOIN လိုအပ်နိုင်ပါတယ်။',
    );
  }
  if (lower.contains('unique constraint')) {
    return _eSql(
      'UniqueConstraint',
      'တန်ဖိုး ထပ်နေပါတယ် (UNIQUE constraint)',
      'ထပ်လို့ မရတဲ့ column (ဥပမာ primary key) မှာ ရှိပြီးသား '
          'တန်ဖိုးကို ထပ်ထည့်ဖို့ ကြိုးစားတာပါ။',
      'မထပ်တဲ့ တန်ဖိုး အသစ် သုံးပါ။ ရှိပြီးသား row ကို ပြင်ချင်ရင် '
          'INSERT အစား UPDATE ကို သုံးပါ။',
    );
  }
  if (lower.contains('datatype mismatch')) {
    return _eSql(
      'DatatypeMismatch',
      'အမျိုးအစား မကိုက်ပါ (datatype mismatch)',
      'Column က လက်ခံနိုင်တဲ့ အမျိုးအစားနဲ့ ထည့်တဲ့ တန်ဖိုး '
          'အမျိုးအစား မကိုက်တာပါ။',
      'ကိန်းဂဏန်း column မှာ ကိန်းဂဏန်း၊ စာသား column မှာ '
          'စာသားကို quote (\'...\') နဲ့ ထည့်ပါ။',
    );
  }
  if (lower.contains('syntax error')) {
    return _eSql(
      'SyntaxError',
      'SQL ရေးပုံ မှားနေပါတယ် (syntax error)',
      'SQL query ရေးပုံ စည်းကမ်းနဲ့ မညီတာပါ။ keyword '
          'စာလုံးပေါင်း မှားတာ၊ comma မေ့တာ၊ quote မပိတ်တာတွေ '
          'အဖြစ်များပါတယ်။',
      'SELECT / FROM / WHERE စတဲ့ keyword တွေရဲ့ စာလုံးပေါင်းနဲ့ '
          'အစီအစဉ်ကို စစ်ပါ။ စာသားတန်ဖိုးတွေကို \'...\' quote '
          'တစ်ခုတည်းနဲ့ ရေးပါ။',
    );
  }
  if (lower.contains('not null constraint')) {
    return _eSql(
      'NotNullConstraint',
      'တန်ဖိုး မဖြစ်မနေ လိုပါတယ် (NOT NULL constraint)',
      'တန်ဖိုး မဖြစ်မနေ ထည့်ရမယ့် column မှာ တန်ဖိုး မထည့်ဘဲ '
          'ထားခဲ့တာပါ။',
      'အဲဒီ column အတွက် တန်ဖိုး ထည့်ပေးပါ။ INSERT မှာ column '
          'စာရင်းနဲ့ တန်ဖိုး စာရင်း အရေအတွက် ညီရဲ့လား စစ်ပါ။',
    );
  }
  if (lower.contains('foreign key constraint')) {
    return _eSql(
      'ForeignKeyConstraint',
      'ချိတ်ဆက်မှု မကိုက်ပါ (FOREIGN KEY constraint)',
      'တခြား table ထဲမှာ မရှိတဲ့ တန်ဖိုးကို ချိတ်ဆက်ဖို့ '
          'ကြိုးစားတာ ဒါမှမဟုတ် ချိတ်ထားတဲ့ row ကို ဖျက်ဖို့ '
          'ကြိုးစားတာပါ။',
      'ချိတ်မယ့် တန်ဖိုးက တခြား table ထဲမှာ တကယ် ရှိရဲ့လား '
          'အရင် စစ်ပါ။',
    );
  }
  if (lower.contains('no such function')) {
    return _eSql(
      'NoSuchFunction',
      'Function မတွေ့ပါ (no such function)',
      'သုံးထားတဲ့ SQL function ကို မတွေ့တာပါ။ နာမည် '
          'စာလုံးပေါင်း မှားနေတာ ဖြစ်နိုင်ပါတယ်။',
      'Function နာမည်ကို စစ်ပါ။ COUNT, SUM, AVG, MAX, MIN '
          'စတဲ့ အခြေခံ function တွေကို သုံးပါ။',
    );
  }
  if (lower.contains('ambiguous column')) {
    return _eSql(
      'AmbiguousColumn',
      'Column နာမည် ထပ်နေပါတယ် (ambiguous column)',
      'JOIN လုပ်ထားတဲ့ table နှစ်ခုလုံးမှာ အဲဒီ column နာမည် '
          'ရှိနေလို့ ဘယ် table ကလဲ မရှင်းတာပါ။',
      'Table နာမည်ပါ တွဲရေးပါ၊ ဥပမာ students.id လိုမျိုး '
          'table.column ပုံစံ သုံးပါ။',
    );
  }
  return _eSql(
    'SqlError',
    'SQL Error တက်ပါတယ်',
    'Query run တဲ့အခါ error တက်ပါတယ်။ အပေါ်က error message ကို '
        'သေချာ ဖတ်ကြည့်ပါ — table/column နာမည်နဲ့ ရေးပုံကို '
        'ညွှန်ပြထားတတ်ပါတယ်။',
    'Table နာမည်၊ column နာမည် စာလုံးပေါင်းနဲ့ keyword '
        'အစီအစဉ်ကို တစ်ခုချင်း ပြန်စစ်ပါ။',
  );
}
