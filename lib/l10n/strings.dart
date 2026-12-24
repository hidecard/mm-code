/// Burmese-first UI strings with an English toggle.
/// Usage: `final s = S(myanmar); Text(s.run)` or `s.tr('မြန်မာ', 'English')`.
class S {
  final bool mm;
  const S(this.mm);

  String tr(String mmText, String enText) => mm ? mmText : enText;

  String get appName => 'Mm Code';
  String get learn => tr('လေ့ကျင့်ရန်', 'Learn');
  String get playground => tr('စမ်းရေးရန်', 'Playground');
  String get projects => tr('ပရောဂျက်များ', 'Projects');
  String get wrongBook => tr('အမှားစာအုပ်', 'Wrong book');
  String get settings => tr('ဆက်တင်', 'Settings');

  String get run => tr('Run လုပ်မယ်', 'Run');
  String get stop => tr('ရပ်မယ်', 'Stop');
  String get clear => tr('ရှင်းမယ်', 'Clear');
  String get running => tr('Run နေသည်…', 'Running…');
  String get inputHint =>
      tr('input ရိုက်ထည့်ပြီး Enter နှိပ်ပါ', 'Type input and press Enter');
  String get waitingInput =>
      tr('input စောင့်နေသည်…', 'Waiting for input…');
  String get output => tr('ထွက်လာသော ရလဒ်', 'Output');
  String get console => tr('Console', 'Console');
  String get preview => tr('ကြည့်ရန်', 'Preview');
  String get noOutput => tr('(ဘာမှ မထွက်ပါ)', '(no output)');

  String get check => tr('အဖြေ စစ်မယ်', 'Check answer');
  String get hint => tr('အကြံပြုချက်', 'Hint');
  String get showHint => tr('အကြံပြုချက် ပြပါ', 'Show hint');
  String get solution => tr('အဖြေမှန်', 'Solution');
  String get showSolution => tr('အဖြေမှန် ပြပါ', 'Show solution');
  String get correct => tr('မှန်ပါတယ်', 'Correct');
  String get wrong => tr('မမှန်သေးပါ', 'Not correct yet');
  String get tryAgain => tr('ထပ်ကြိုးစားပါ', 'Try again');
  String get next => tr('နောက်တစ်ခု', 'Next');
  String get previous => tr('အရင်တစ်ခု', 'Previous');
  String get predictHint => tr(
        'ဒီ code run ရင် ထွက်လာမယ့် output ကို ရိုက်ထည့်ပါ',
        'Type the output this code will print',
      );
  String get answerHint => tr('အဖြေ ရိုက်ထည့်ပါ', 'Type your answer');
  String get markDone => tr('ပြီးပြီဟု မှတ်မယ်', 'Mark as done');
  String get selfCheckNote => tr(
        'ဒီလေ့ကျင့်ခန်းက ကိုယ်တိုင် စစ်ရတာပါ။ Preview ကြည့်ပြီး ကျေနပ်ရင် ပြီးပြီဟု မှတ်ပါ။',
        'This exercise is self-checked. Look at the preview, then mark it done when you are happy.',
      );
  String get lessonLink => tr('AtuThin သင်ခန်းစာ ဖတ်မယ်', 'Open AtuThin lesson');
  String get lessonLinkFailed =>
      tr('Link ဖွင့်လို့ မရပါ', 'Could not open the link');
  String get attemptsLeft => tr('ကြိုးစားမှု', 'Attempts');
  String get expectedOutput => tr('မျှော်လင့်သော output', 'Expected output');
  String get yourOutput => tr('သင့် output', 'Your output');
  String get testFailed => tr('Test မအောင်ပါ', 'Test failed');
  String get allTestsPassed =>
      tr('Test အားလုံး အောင်ပါတယ်', 'All tests passed');
  String get timedOut => tr(
        'အချိန်ကြာလွန်းလို့ ရပ်လိုက်ပါတယ်။ Loop မဆုံးတာ ဖြစ်နိုင်ပါတယ်။',
        'Stopped: it took too long. You may have an endless loop.',
      );
  String get wellDone => tr('ကောင်းပါတယ်၊ မှန်သွားပါပြီ', 'Well done, that is correct');
  String get exercise => tr('လေ့ကျင့်ခန်း', 'Exercise');
  String get chapter => tr('အခန်း', 'Chapter');
  String get completed => tr('ပြီးပြီ', 'Completed');
  String get difficulty => tr('အဆင့်', 'Difficulty');

  String get save => tr('သိမ်းမယ်', 'Save');
  String get saved => tr('သိမ်းပြီးပါပြီ', 'Saved');
  String get delete => tr('ဖျက်မယ်', 'Delete');
  String get rename => tr('နာမည်ပြောင်းမယ်', 'Rename');
  String get newProject => tr('ပရောဂျက် အသစ်', 'New project');
  String get fromTemplate => tr('Template မှ စမယ်', 'Start from template');
  String get blankProject => tr('အလွတ် စမယ်', 'Start blank');
  String get importFile => tr('File ယူသွင်းမယ်', 'Import file');
  String get export => tr('File ထုတ်မယ်', 'Export');
  String get share => tr('မျှဝေမယ်', 'Share');
  String get name => tr('နာမည်', 'Name');
  String get projectName => tr('ပရောဂျက် နာမည်', 'Project name');
  String get saveAsProject =>
      tr('ပရောဂျက်အဖြစ် သိမ်းမယ်', 'Save as project');
  String get cancel => tr('မလုပ်တော့ပါ', 'Cancel');
  String get ok => tr('ဟုတ်ကဲ့', 'OK');
  String get open => tr('ဖွင့်မယ်', 'Open');
  String get files => tr('File များ', 'Files');
  String get emptyProjects => tr(
        'ပရောဂျက် မရှိသေးပါ။ အသစ် စလိုက်ပါ။',
        'No projects yet. Start a new one.',
      );
  String get emptyWrongBook => tr(
        'အမှား မရှိသေးပါ။ လေ့ကျင့်ခန်းတွေ လုပ်ကြည့်ပါ။',
        'Nothing here yet. Try some exercises.',
      );
  String get deleteConfirm => tr(
        'ဒါကို ဖျက်မှာ သေချာပါသလား?',
        'Are you sure you want to delete this?',
      );
  String get importWarningTitle =>
      tr('သတိပြုရန်', 'Please check first');
  String get importWarning => tr(
        'သူများပေးတဲ့ code ကို Run မလုပ်ခင် သေချာ ဖတ်ကြည့်ပါ။ မသိတဲ့ code က သင့်ဖုန်းထဲက အချက်အလက်ကို ထိခိုက်နိုင်ပါတယ်။',
        'Read imported code carefully before running it. Unknown code can harm data on your phone.',
      );
  String get importFailed =>
      tr('File ယူသွင်းလို့ မရပါ', 'Could not import that file');
  String get exportFailed =>
      tr('File ထုတ်လို့ မရပါ', 'Could not export that file');

  String get language => tr('ဘာသာစကား', 'Language');
  String get fontSize => tr('စာလုံးအရွယ်အစား', 'Font size');
  String get timeout => tr('Run အချိန်ကန့်သတ်ချက်', 'Run time limit');
  String get seconds => tr('စက္ကန့်', 'seconds');
  String get licence => tr('Pro Licence Key', 'Pro licence key');
  String get licenceHint => tr(
        'Licence key ရိုက်ထည့်ပါ (MMCODE-PRO-…)',
        'Enter your licence key (MMCODE-PRO-…)',
      );
  String get licenceInvalid => tr(
        'Licence key မမှန်ပါ — အဟောင်း format-only key တွေ အလုပ်မလုပ်တော့ပါ',
        'That licence key is not valid — old format-only keys no longer work',
      );
  String get licenceWrongDevice => tr(
        'ဒီ key က အခြား device အတွက် ထုတ်ထားတာပါ — 1 device 1 key ဖြစ်လို့ ဒီ Device code နဲ့ key အသစ် တောင်းပါ။',
        'This key was issued for another device — 1 device, 1 key. Ask for a new key for this Device code.',
      );
  String get licenceActive => tr(
        'Pro ပွင့်နေပါတယ် — သင်ခန်းစာနဲ့ လေ့ကျင့်ခန်း အကုန် ရပါတယ်',
        'Pro is active — all lessons and exercises are unlocked',
      );
  String get deviceCode => tr('Device code (ဒီ device အတွက်)', 'Device code');
  String get deviceCodeDesc => tr(
        'Pro ဝယ်ရင် ဒီ code ကို ရောင်းသူကို ပို့ပါ။ Key က ဒီ device မှာပဲ အလုပ်လုပ်ပါမယ်။ App ပြန် install လုပ်ရင် code အသစ် ဖြစ်ပြီး key အသစ် လိုပါမယ်။',
        'Send this code to the seller when buying Pro. Your key works only on this device. Reinstalling creates a new code and needs a new key.',
      );
  String get copyDeviceCode => tr('Device code ကူးရန်', 'Copy Device code');
  String get copied => tr('ကူးပြီးပါပြီ', 'Copied');
  String get buyProTitle => tr(
        'Pro ဝယ်ရန် ဆက်သွယ်ပါ — Telegram @hidecard1',
        'Buy Pro — contact on Telegram @hidecard1',
      );
  String get buyProSteps => tr(
        '1) Device code ကို @hidecard1 သို့ ပို့ပါ\n2) ငွေလွှဲပါ (19,000 MMK, တစ်ခါဝယ်)\n3) Key ရပြီး ဒီနေရာမှာ ထည့်ဖွင့်ပါ',
        '1) Send your Device code to @hidecard1\n2) Make payment (19,000 MMK, one time)\n3) Receive your key and enter it here',
      );
  String get copyTelegram => tr('Telegram ကူးရန်', 'Copy Telegram');
  String get openTelegram => tr('Telegram ဖွင့်ရန်', 'Open Telegram');
  String get licenceSaved =>
      tr('Licence key သိမ်းပြီးပါပြီ', 'Licence key saved');
  String get licenceRemove => tr('Licence ဖယ်မယ်', 'Remove licence');
  String get proLifetime => tr(
        'Pro Lifetime — တစ်ခါဝယ် 19,000 MMK',
        'Pro lifetime — one payment, 19,000 MMK',
      );
  String get proNote => tr(
        'Editor နဲ့ Run က အခမဲ့ အမြဲသုံးလို့ရပါတယ်။ category တစ်ခုစီ သင်ခန်းစာ ၃၀ ခု အခမဲ့ ဖတ်လို့ရပြီး ကျန် သင်ခန်းစာတွေနဲ့ Pro လေ့ကျင့်ခန်းတွေက Pro licence key ထည့်မှ ပွင့်မယ်။',
        'The editor and Run are always free. The first 30 lessons of each category are free; the remaining lessons and Pro exercises unlock with a Pro licence key.',
      );
  String get backup => tr('Backup ထုတ်မယ်', 'Export backup');
  String get restore => tr('Backup ပြန်သွင်းမယ်', 'Restore backup');
  String get restoreConfirm => tr(
        'လက်ရှိ data ကို backup ထဲက data နဲ့ အစားထိုးမှာ သေချာပါသလား?',
        'Replace your current data with this backup?',
      );
  String get backupDone => tr('Backup ထုတ်ပြီးပါပြီ', 'Backup exported');
  String get restoreDone => tr('Backup ပြန်သွင်းပြီးပါပြီ', 'Backup restored');
  String get restoreFailed => tr(
        'ဒီ file က Mm Code backup မဟုတ်ပါ',
        'That file is not an Mm Code backup',
      );
  String get about => tr('အကြောင်း', 'About');
  String get version => tr('Version', 'Version');
  String get offlineNote => tr(
        'Mm Code က လုံးဝ offline အလုပ်လုပ်ပါတယ်။ Account မလို၊ internet မလိုပါ။ သင့် code နဲ့ progress က ဒီစက်ထဲမှာပဲ ရှိပါတယ်။',
        'Mm Code works fully offline. No account, no internet needed. Your code and progress stay on this device.',
      );
  String get sampleDataNote => tr(
        'SQL sample data က လေ့ကျင့်ဖို့ လုပ်ထားတဲ့ နမူနာ data သာဖြစ်ပါတယ်။ လူအစစ်တွေရဲ့ အချက်အလက် မဟုတ်ပါ။',
        'The SQL sample data is made-up practice data, not real people\u2019s information.',
      );
  String get themeNote => tr(
        'အလင်း/အမှောင် က စက် setting အတိုင်း လိုက်ပါမယ်။',
        'Light/dark follows your device setting.',
      );
  String get streak => tr('ရက်ဆက်တိုက် လေ့ကျင့်မှု', 'Day streak');
  String get dueReviews => tr('ပြန်လေ့ကျင့်ရန်', 'Due for review');
  String get dueBanner => tr(
        'ပြန်လေ့ကျင့်ရန် အချိန်ရောက်နေတဲ့ လေ့ကျင့်ခန်း ရှိပါတယ်',
        'Some exercises are due for review',
      );
  String get wrongExercises => tr('မှားခဲ့သော လေ့ကျင့်ခန်းများ', 'Exercises you got wrong');
  String get resetDb => tr('Sample DB ပြန်စမယ်', 'Reset sample database');
  String get dbResetDone =>
      tr('Sample DB ပြန်စပြီးပါပြီ', 'Sample database reset');
  String get sampleDb => tr('Sample database', 'Sample database');
  String get schema => tr('Table များ ကြည့်ရန်', 'See the tables');
  String get errorExplainTitle =>
      tr('Error ရှင်းပြချက်', 'What this error means');
  String get errorLine => tr('လိုင်း', 'Line');
  String get fixIt => tr('ပြင်ရန်', 'How to fix');
  String get rowsAffected => tr('ပြောင်းလဲသော row', 'Rows affected');
  String get noRows => tr('Row မရှိပါ', 'No rows');
  String get starterNote => tr(
        'Code ရေးပြီး Run နှိပ်ပါ',
        'Write code, then tap Run',
      );
  String get pythonNote => tr(
        'Python 3.14 — Packages ခလုတ်က pip install လုပ်လို့ရပါတယ် (internet လိုပါတယ်)။ tkinter/turtle မပါပါ။',
        'Python 3.14 — pip install via the Packages button (needs internet). No tkinter/turtle.',
      );
  String get diagnostics => tr(
        'Runtime စမ်းသပ်ရန် (Phone gate)',
        'Runtime test (phone gate)',
      );
  String get diagnosticsNote => tr(
        'ဒီစက်မှာ Python runtime ဘယ်လောက် မြန်လဲ စမ်းပြီး ရလဒ်ကို မျှဝေနိုင်ပါတယ်။',
        'Measure how fast the Python runtime is on this device and share the results.',
      );
  String get runAllTests => tr('စမ်းသပ်မှု အားလုံး Run မယ်', 'Run all tests');
  String get shareResults => tr('ရလဒ် မျှဝေမယ်', 'Share results');
  String get recordOnly => tr('မှတ်တမ်းသာ', 'record only');
}
