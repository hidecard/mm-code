/// Mm Code Licence Admin — Smith's offline key-issuing app.
/// 1 device = 1 key. Seed stays in app-private storage only.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'src/ed25519.dart';
import 'src/licence.dart';
import 'src/pin.dart';

void main() => runApp(const AdminApp());

class Sale {
  Sale({required this.date, required this.serial, required this.scope,
    required this.deviceCode, required this.buyer, required this.note,
    required this.key});
  final String date, serial, scope, deviceCode, buyer, note, key;
  Map<String, dynamic> toJson() => {'date': date, 'serial': serial,
    'scope': scope, 'deviceCode': deviceCode, 'buyer': buyer,
    'note': note, 'key': key};
  factory Sale.fromJson(Map<String, dynamic> j) => Sale(
    date: '${j['date'] ?? ''}', serial: '${j['serial'] ?? ''}',
    scope: '${j['scope'] ?? ''}', deviceCode: '${j['deviceCode'] ?? ''}',
    buyer: '${j['buyer'] ?? ''}', note: '${j['note'] ?? ''}',
    key: '${j['key'] ?? ''}');
}

String randomSerial() {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  final r = Random.secure();
  return List.generate(8, (_) => alphabet[r.nextInt(alphabet.length)]).join();
}

String salesCsv(List<Sale> sales) {
  String esc(String s) => '"${s.replaceAll('"', '""')}"';
  final rows = <String>['date,serial,scope,device_code,buyer,note,key'];
  for (final s in sales) {
    rows.add([s.date, s.serial, s.scope, s.deviceCode, s.buyer, s.note, s.key]
        .map(esc).join(','));
  }
  return rows.join('\n');
}

String csvFilename(DateTime now) =>
    'mm-code-sales-${now.year.toString().padLeft(4, '0')}'
    '${now.month.toString().padLeft(2, '0')}'
    '${now.day.toString().padLeft(2, '0')}.csv';

/// Parse CSV produced by [salesCsv] (quoted fields, embedded commas/quotes).
List<Sale> parseSalesCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[], field = StringBuffer(), inQuotes = false;
  final chars = text.replaceAll('\r\n', '\n').split('');
  for (var i = 0; i < chars.length; i++) {
    final c = chars[i];
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < chars.length && chars[i + 1] == '"') {
          field.write('"'); i++;
        } else { inQuotes = false; }
      } else { field.write(c); }
    } else if (c == '"') { inQuotes = true; }
    else if (c == ',') { row.add(field.toString()); field = StringBuffer(); }
    else if (c == '\n') {
      row.add(field.toString()); field = StringBuffer();
      if (row.any((f) => f.isNotEmpty)) rows.add(row);
      row = <String>[];
    } else { field.write(c); }
  }
  row.add(field.toString());
  if (row.any((f) => f.isNotEmpty)) rows.add(row);
  if (rows.isEmpty) return [];
  final start = rows.first.first == 'date' ? 1 : 0;
  return [
    for (final r in rows.skip(start))
      if (r.length >= 7)
        Sale(date: r[0], serial: r[1], scope: r[2], deviceCode: r[3],
            buyer: r[4], note: r[5], key: r[6]),
  ];
}

/// Write sales CSV into [dirPath]; returns the written file.
Future<File> writeSalesCsvFile(String dirPath, List<Sale> sales,
    {DateTime? now}) async {
  final file = File('$dirPath/${csvFilename(now ?? DateTime.now())}');
  await file.writeAsString(salesCsv(sales));
  return file;
}

class AdminApp extends StatefulWidget {
  const AdminApp({super.key, this.initialPinRecord});
  /// Test hook: pretend this PIN record is already stored.
  final PinRecord? initialPinRecord;
  @override
  State<AdminApp> createState() => _AdminAppState();
}

class _AdminAppState extends State<AdminApp> with WidgetsBindingObserver {
  bool mm = true;
  int tab = 0;
  List<int>? seed;
  bool seedStored = false;
  final sales = <Sale>[];
  final seedCtrl = TextEditingController();
  final deviceCtrl = TextEditingController();
  final serialCtrl = TextEditingController(text: randomSerial());
  final buyerCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  final verifyKeyCtrl = TextEditingController();
  final verifyDeviceCtrl = TextEditingController();
  final searchCtrl = TextEditingController();
  final String scope = 'PRO';
  String? issuedKey, message, verifyResult;
  PinRecord? pinRecord;
  bool pinLoaded = false;
  bool locked = true;
  int failedPinAttempts = 0;
  int pinWaitSeconds = 0;
  DateTime? backgroundedAt;
  final pinCtrl = TextEditingController();
  final pinConfirmCtrl = TextEditingController();
  final currentPinCtrl = TextEditingController();
  final newPinCtrl = TextEditingController();
  final newPinConfirmCtrl = TextEditingController();

  String t(String my, String en) => mm ? my : en;

  Future<File?> _file(String name) async {
    if (kIsWeb) return null;
    try {
      final dir = await getApplicationDocumentsDirectory()
          .timeout(const Duration(seconds: 3));
      return File('${dir.path}/$name');
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    pinRecord = widget.initialPinRecord;
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      backgroundedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final at = backgroundedAt;
      backgroundedAt = null;
      if (at != null &&
          DateTime.now().difference(at) >= const Duration(minutes: 2)) {
        _lockApp();
      }
    }
  }

  void _lockApp() {
    if (!mounted || pinRecord == null) return;
    setState(() {
      locked = true;
      seed = null; // seed must be re-unlocked after PIN entry
      pinCtrl.clear();
    });
  }

  Future<void> _load() async {
    if (pinRecord == null) {
      final pf = await _file('mm_code_admin_pin.json');
      if (pf != null && await pf.exists()) {
        try {
          pinRecord = PinRecord.fromJson(
              jsonDecode(await pf.readAsString()) as Map<String, dynamic>);
        } catch (_) {}
      }
    }
    pinLoaded = true;
    if (mounted) setState(() {});
    final sf = await _file('mm_code_admin_seed.txt');
    if (sf != null && await sf.exists()) {
      seedStored = (await sf.readAsString()).trim().isNotEmpty;
    }
    final lf = await _file('mm_code_admin_sales.json');
    if (lf != null && await lf.exists()) {
      try {
        final list = jsonDecode(await lf.readAsString()) as List;
        sales.addAll(list
            .map((e) => Sale.fromJson(Map<String, dynamic>.from(e as Map))));
      } catch (_) {}
    }
    if (mounted) setState(() {});
  }

  Future<void> _saveSales() async {
    final lf = await _file('mm_code_admin_sales.json');
    await lf?.writeAsString(jsonEncode(sales.map((s) => s.toJson()).toList()));
  }

  String? get pubHex =>
      seed == null ? null : hexEncode(ed25519PublicKey(seed!));
  bool get seedMatchesApp => pubHex == licencePublicKeyHex;

  Future<void> _setSeed(String hex, {bool store = true}) async {
    final clean = hex.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final bytes = clean.length == 64 ? hexDecode(clean) : null;
    if (bytes == null || bytes.length != 32) {
      setState(() => message =
          t('Seed မှားနေတယ် — hex 64 လုံး ဖြစ်ရမယ်', 'Bad seed — 64 hex chars'));
      return;
    }
    seed = bytes;
    if (store) {
      final sf = await _file('mm_code_admin_seed.txt');
      if (sf != null) {
        await sf.writeAsString(clean);
        seedStored = true;
      }
    }
    setState(() => message = seedMatchesApp
        ? t('Seed OK — Mm Code app နဲ့ ကိုက်တယ်', 'Seed OK — matches app')
        : t('သတိ: seed က app public key နဲ့ မကိုက်ဘူး — key တွေ ပွင့်မှာ မဟုတ်ဘူး',
            'WARNING: seed does not match app public key'));
  }

  Future<void> _unlockStored() async {
    final sf = await _file('mm_code_admin_seed.txt');
    if (sf != null && await sf.exists()) {
      await _setSeed(await sf.readAsString(), store: false);
    }
  }

  Future<void> _removeSeed() async {
    final sf = await _file('mm_code_admin_seed.txt');
    if (sf != null && await sf.exists()) await sf.delete();
    setState(() {
      seed = null;
      seedStored = false;
      seedCtrl.clear();
      message = t('Seed ဖြုတ်ပြီးပြီ', 'Seed removed');
    });
  }

  void _issue() {
    if (seed == null) {
      setState(() => message = t('Seed အရင် ထည့်ပါ', 'Load seed first'));
      return;
    }
    final device = deviceCtrl.text.trim();
    if (!isValidDeviceCode(device)) {
      setState(() => message = t('Device code မှားနေတယ် (K7XF-H5CO-KCUW-UIQP)',
          'Invalid Device code'));
      return;
    }
    final serial = serialCtrl.text.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{4,16}$').hasMatch(serial)) {
      setState(() => message = t('Serial မှားနေတယ်', 'Invalid serial'));
      return;
    }
    if (sales.any((s) => s.serial == serial)) {
      setState(() =>
          message = t('Serial ထပ်နေတယ် — အသစ် ထုတ်ပါ', 'Serial already used'));
      return;
    }
    final key = buildLicenceKey(serial, seed!, deviceCode: device);
    setState(() {
      issuedKey = key;
      sales.insert(0, Sale(
        date: DateTime.now().toIso8601String().substring(0, 19),
        serial: serial, scope: scope, deviceCode: device.toUpperCase(),
        buyer: buyerCtrl.text.trim(), note: noteCtrl.text.trim(), key: key));
      message = t('Key ထုတ်ပြီးပြီ — မှတ်တမ်းထဲ ထည့်ပြီး', 'Key issued + logged');
      serialCtrl.text = randomSerial();
    });
    _saveSales();
  }

  void _verify() {
    final device = verifyDeviceCtrl.text.trim();
    if (!isValidDeviceCode(device)) {
      setState(() => verifyResult = t('Device code မှားနေတယ်', 'Invalid Device code'));
      return;
    }
    final r = checkLicenceKey(verifyKeyCtrl.text, deviceCode: device);
    setState(() => verifyResult = switch (r) {
          LicenceVerdict.valid =>
            t('မှန်တယ် — Pro ပွင့်မယ်', 'VALID — Pro unlocks'),
          LicenceVerdict.wrongDevice =>
            t('တခြား device အတွက် key ပါ', 'Key is for ANOTHER device'),
          LicenceVerdict.invalid => t('Key မမှန်ဘူး', 'INVALID key'),
        });
  }

  Future<void> _savePinRecord() async {
    final pf = await _file('mm_code_admin_pin.json');
    if (pf != null && pinRecord != null) {
      await pf.writeAsString(jsonEncode(pinRecord!.toJson()));
    }
  }

  Future<void> _setPin() async {
    final pin = pinCtrl.text.trim();
    if (!isValidPin(pin)) {
      setState(() => message =
          t('PIN က ဂဏန်း 4-6 လုံး ဖြစ်ရမယ်', 'PIN must be 4-6 digits'));
      return;
    }
    if (pin != pinConfirmCtrl.text.trim()) {
      setState(() => message = t('PIN နှစ်ခု မတူဘူး', 'PINs do not match'));
      return;
    }
    pinRecord = createPinRecord(pin);
    await _savePinRecord();
    setState(() {
      locked = false;
      failedPinAttempts = 0;
      pinCtrl.clear(); pinConfirmCtrl.clear();
      message = t('PIN သတ်မှတ်ပြီးပြီ', 'PIN set');
    });
  }

  Future<void> _unlockPin() async {
    if (pinWaitSeconds > 0) return;
    if (pinRecord != null && pinRecord!.verify(pinCtrl.text.trim())) {
      setState(() {
        locked = false;
        failedPinAttempts = 0;
        pinCtrl.clear();
        message = null;
      });
      return;
    }
    failedPinAttempts++;
    final wait = pinLockoutSeconds(failedPinAttempts);
    setState(() {
      pinWaitSeconds = wait;
      pinCtrl.clear();
      message = t('PIN မှားနေတယ် ($failedPinAttempts ကြိမ်)'
          '${wait > 0 ? ' — $wait စက္ကန့် စောင့်ပါ' : ''}',
          'Wrong PIN ($failedPinAttempts)'
          '${wait > 0 ? ' — wait ${wait}s' : ''}');
    });
    if (wait > 0) {
      await Future<void>.delayed(Duration(seconds: wait));
      if (mounted) setState(() => pinWaitSeconds = 0);
    }
  }

  Future<void> _changePin() async {
    if (pinRecord == null ||
        !pinRecord!.verify(currentPinCtrl.text.trim())) {
      setState(() => message =
          t('လက်ရှိ PIN မှားနေတယ်', 'Current PIN is wrong'));
      return;
    }
    final pin = newPinCtrl.text.trim();
    if (!isValidPin(pin) || pin != newPinConfirmCtrl.text.trim()) {
      setState(() => message = t('PIN အသစ် ဂဏန်း 4-6 လုံး၊ နှစ်ခု တူရမယ်',
          'New PIN: 4-6 digits, entered twice the same'));
      return;
    }
    pinRecord = createPinRecord(pin);
    await _savePinRecord();
    setState(() {
      currentPinCtrl.clear(); newPinCtrl.clear(); newPinConfirmCtrl.clear();
      message = t('PIN ပြောင်းပြီးပြီ', 'PIN changed');
    });
  }

  Future<void> _exportCsvFile() async {
    if (kIsWeb) {
      await _copy(salesCsv(sales),
          t('Web မှာ file သိမ်းမရလို့ CSV copy ပြီး', 'Web: CSV copied instead'));
      return;
    }
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = await writeSalesCsvFile(dir.path, sales);
      if (mounted) {
        setState(() => message =
            t('CSV file သိမ်းပြီး:\n${file.path}', 'CSV saved:\n${file.path}'));
      }
    } catch (e) {
      if (mounted) {
        setState(() => message = t('CSV သိမ်းမရဘူး: $e', 'CSV save failed: $e'));
      }
    }
  }

  Future<void> _importCsvDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('CSV import', 'Import CSV')),
        content: TextField(
          controller: ctrl, maxLines: 8,
          decoration: InputDecoration(
            hintText: t('CSV အကြောင်းအရာ paste လုပ်ပါ', 'Paste CSV content'),
            border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context),
              child: Text(t('မလုပ်တော့', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, ctrl.text),
              child: const Text('Import')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    final imported = parseSalesCsv(text);
    var added = 0;
    for (final sale in imported) {
      if (!sales.any((s) => s.serial == sale.serial && s.key == sale.key)) {
        sales.add(sale);
        added++;
      }
    }
    sales.sort((a, b) => b.date.compareTo(a.date));
    await _saveSales();
    if (mounted) {
      setState(() => message = t('CSV import: $added ခု ထည့်ပြီး '
          '(${imported.length - added} ခု ထပ်နေလို့ ကျော်)',
          'Imported $added (${imported.length - added} duplicates skipped)'));
    }
  }

  Future<void> _copy(String text, String done) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) setState(() => message = done);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mm Code Admin',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2F6FED),
          useMaterial3: true),
      darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF2F6FED),
          brightness: Brightness.dark, useMaterial3: true),
      themeMode: ThemeMode.system,
      home: Builder(builder: (context) {
        if (!pinLoaded) {
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        }
        if (pinRecord == null || locked) return _lockScreen(context);
        final wide = MediaQuery.sizeOf(context).width >= 760;
        final pages = [_issuePage(), _verifyPage(), _logPage(), _settingsPage()];
        final dests = [
          (Icons.vpn_key_outlined, t('Key ထုတ်', 'Issue')),
          (Icons.verified_outlined, t('စစ်', 'Verify')),
          (Icons.receipt_long_outlined, t('မှတ်တမ်း', 'Sales')),
          (Icons.settings_outlined, t('ဆက်တင်', 'Settings')),
        ];
        return Scaffold(
          appBar: AppBar(
            title: Text(t('Mm Code Admin — Key ထုတ်ရန်', 'Mm Code Admin')),
            actions: [
              IconButton(
                tooltip: t('အခု Lock လုပ်', 'Lock now'),
                onPressed: _lockApp,
                icon: const Icon(Icons.lock_outline),
              ),
              TextButton(onPressed: () => setState(() => mm = !mm),
                  child: Text(mm ? 'English' : 'မြန်မာ')),
              Icon(seed == null ? Icons.lock_outline : Icons.lock_open,
                  color: seed == null
                      ? null
                      : (seedMatchesApp ? Colors.green : Colors.orange)),
              const SizedBox(width: 12),
            ],
          ),
          body: Row(children: [
            if (wide)
              NavigationRail(
                selectedIndex: tab,
                onDestinationSelected: (i) => setState(() => tab = i),
                labelType: NavigationRailLabelType.all,
                destinations: [
                  for (final d in dests)
                    NavigationRailDestination(
                        icon: Icon(d.$1), label: Text(d.$2)),
                ],
              ),
            Expanded(child: Center(child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                if (message != null)
                  Card(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    child: Padding(padding: const EdgeInsets.all(12),
                        child: Text(message!)),
                  ),
                pages[tab],
              ]),
            ))),
          ]),
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: tab,
                  onDestinationSelected: (i) => setState(() => tab = i),
                  destinations: [
                    for (final d in dests)
                      NavigationDestination(icon: Icon(d.$1), label: d.$2),
                  ],
                ),
        );
      }),
    );
  }

  Widget _pinField(TextEditingController ctrl, String label,
          {VoidCallback? onSubmit}) =>
      TextField(
        controller: ctrl,
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: 6,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onSubmitted: (_) => onSubmit?.call(),
        decoration: InputDecoration(
            labelText: label, border: const OutlineInputBorder()),
      );

  Widget _lockScreen(BuildContext context) {
    final settingUp = pinRecord == null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mm Code Admin'),
        actions: [
          TextButton(onPressed: () => setState(() => mm = !mm),
              child: Text(mm ? 'English' : 'မြန်မာ')),
        ],
      ),
      body: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          const Icon(Icons.lock_outline, size: 56),
          const SizedBox(height: 12),
          Text(
            settingUp
                ? t('PIN အသစ် သတ်မှတ်ပါ', 'Set your PIN')
                : t('PIN ထည့်ပါ', 'Enter PIN'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            settingUp
                ? t('ဂဏန်း 4-6 လုံး။ App ဖွင့်တိုင်း၊ background 2 မိနစ် ကျော်တိုင်း PIN တောင်းမယ်။',
                    '4-6 digits. Required on launch and after 2 min in background.')
                : t('Seed နဲ့ ရောင်းမှတ်တမ်းက PIN မှန်မှ ပွင့်မယ်။',
                    'Seed and sales log unlock only with the correct PIN.'),
            textAlign: TextAlign.center,
          ),
          if (message != null) ...[
            const SizedBox(height: 12),
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(12),
                  child: Text(message!)),
            ),
          ],
          const SizedBox(height: 16),
          _pinField(pinCtrl, 'PIN',
              onSubmit: settingUp ? null : _unlockPin),
          if (settingUp) ...[
            const SizedBox(height: 12),
            _pinField(pinConfirmCtrl, t('PIN ထပ်ထည့်ပါ', 'Confirm PIN')),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: pinWaitSeconds > 0
                ? null
                : (settingUp ? _setPin : _unlockPin),
            icon: const Icon(Icons.lock_open),
            label: Text(settingUp
                ? t('PIN သတ်မှတ်', 'Set PIN')
                : t('ဖွင့်ပါ', 'Unlock')),
          ),
          const SizedBox(height: 16),
          Text(
            t('သတိ: PIN မေ့ရင် ပြန်ရအောင် လုပ်မရဘူး — app data clear / uninstall လုပ်မှ ရမယ်၊ အဲ့ဒါဆို သိမ်းထားတဲ့ seed နဲ့ ရောင်းမှတ်တမ်း ပျောက်မယ်။ Seed offline backup + CSV export ပုံမှန် လုပ်ထားပါ။',
                'WARNING: a forgotten PIN cannot be recovered — clearing app data / uninstalling is the only way back, and that deletes the stored seed and sales log. Keep the seed offline backup and export CSV regularly.'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ]),
      )),
    );
  }

  Widget _settingsPage() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(t('PIN ပြောင်းရန်', 'Change PIN'),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              _pinField(currentPinCtrl, t('လက်ရှိ PIN', 'Current PIN')),
              const SizedBox(height: 12),
              _pinField(newPinCtrl, t('PIN အသစ် (ဂဏန်း 4-6)', 'New PIN (4-6 digits)')),
              const SizedBox(height: 12),
              _pinField(newPinConfirmCtrl,
                  t('PIN အသစ် ထပ်ထည့်', 'Confirm new PIN')),
              const SizedBox(height: 16),
              Wrap(spacing: 10, children: [
                FilledButton.icon(
                  onPressed: _changePin,
                  icon: const Icon(Icons.pin_outlined),
                  label: Text(t('PIN ပြောင်း', 'Change PIN')),
                ),
                OutlinedButton.icon(
                  onPressed: _lockApp,
                  icon: const Icon(Icons.lock_outline),
                  label: Text(t('အခု Lock လုပ်', 'Lock now')),
                ),
              ]),
              const SizedBox(height: 12),
              Text(t(
                  'PIN မေ့ရင် app data clear လုပ်မှ ရမယ် — seed + ရောင်းမှတ်တမ်း ပျောက်မယ်။',
                  'Forgotten PIN = clear app data, losing stored seed + sales log.')),
            ]),
          )),
        ],
      );

  Widget _seedCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.key_outlined),
              const SizedBox(width: 8),
              Text(t('Private Seed', 'Private Seed'),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
            ]),
            const SizedBox(height: 8),
            Text(t(
                'သတိ: Seed ရှိသူ key အတု ထုတ်လို့ရတယ်။ App private storage ထဲမှာပဲ သိမ်းတယ်၊ internet မပို့ဘူး။ Offline backup (USB/paper) လုပ်ထားပါ။',
                'WARNING: anyone with the seed can mint keys. App-private storage only, never sent. Keep offline backup.')),
            const SizedBox(height: 12),
            if (seed == null) ...[
              TextField(
                controller: seedCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: t('Seed hex paste (64 လုံး)', 'Paste seed hex'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 10, children: [
                FilledButton.icon(
                  onPressed: () => _setSeed(seedCtrl.text),
                  icon: const Icon(Icons.lock_open),
                  label: Text(t('Seed သုံး + သိမ်း', 'Use + store')),
                ),
                if (seedStored)
                  OutlinedButton.icon(
                    onPressed: _unlockStored,
                    icon: const Icon(Icons.fingerprint),
                    label: Text(t('သိမ်းထားတာ ဖွင့်', 'Unlock stored')),
                  ),
              ]),
            ] else ...[
              Text(
                seedMatchesApp
                    ? t('Seed loaded — app နဲ့ ကိုက်တယ်', 'Seed loaded — matches')
                    : t('Seed loaded — app နဲ့ မကိုက်ဘူး!', 'Seed loaded — MISMATCH!'),
                style: TextStyle(
                    color: seedMatchesApp ? Colors.green : Colors.orange,
                    fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 10, children: [
                OutlinedButton.icon(
                  onPressed: () => setState(() {
                    seed = null;
                    message = t('Lock လုပ်ပြီး', 'Locked');
                  }),
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('Lock'),
                ),
                OutlinedButton.icon(
                  onPressed: _removeSeed,
                  icon: const Icon(Icons.delete_outline),
                  label: Text(t('Seed ဖြုတ်', 'Remove seed')),
                ),
              ]),
            ],
          ]),
        ),
      );

  Widget _issuePage() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _seedCard(),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t('Key အသစ် ထုတ်ရန်', 'Issue new key'),
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Text(t('Pro Lifetime (19,000 MMK) — 1 device 1 key',
                        'Pro lifetime (19,000 MMK) — 1 device, 1 key')),
                    const SizedBox(height: 12),
                    TextField(
                      controller: deviceCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: t('ဝယ်သူ Device code', 'Buyer Device code'),
                        hintText: 'K7XF-H5CO-KCUW-UIQP',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(child: TextField(
                        controller: serialCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                            labelText: 'Serial',
                            border: OutlineInputBorder()),
                      )),
                      IconButton(
                        tooltip: t('Serial အသစ်', 'New serial'),
                        onPressed: () =>
                            setState(() => serialCtrl.text = randomSerial()),
                        icon: const Icon(Icons.refresh),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    TextField(
                      controller: buyerCtrl,
                      decoration: InputDecoration(
                        labelText: t('ဝယ်သူ နာမည်', 'Buyer name'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      decoration: InputDecoration(
                        labelText: t('မှတ်ချက် (ငွေ/payment)', 'Note (amount/payment)'),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _issue,
                      icon: const Icon(Icons.vpn_key),
                      label: Text(t('Key ထုတ်ပါ', 'Issue key')),
                    ),
                    if (issuedKey != null) ...[
                      const SizedBox(height: 16),
                      SelectableText(issuedKey!,
                          style: const TextStyle(fontFamily: 'monospace')),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: () =>
                            _copy(issuedKey!, t('Key copy ပြီး', 'Key copied')),
                        icon: const Icon(Icons.copy),
                        label: Text(t('Key copy လုပ်', 'Copy key')),
                      ),
                    ],
                  ]),
            ),
          ),
        ],
      );

  Widget _verifyPage() => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('Key စစ်ရန်', 'Verify key'),
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: verifyKeyCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                  labelText: 'Licence key', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: verifyDeviceCtrl,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Device code',
                hintText: 'K7XF-H5CO-KCUW-UIQP',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _verify,
              icon: const Icon(Icons.verified_outlined),
              label: Text(t('စစ်ပါ', 'Verify')),
            ),
            if (verifyResult != null) ...[
              const SizedBox(height: 16),
              Text(verifyResult!,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
            ],
          ]),
        ),
      );

  Widget _logPage() {
    final q = searchCtrl.text.trim().toLowerCase();
    final shown = sales.where((s) =>
        q.isEmpty ||
        s.buyer.toLowerCase().contains(q) ||
        s.serial.toLowerCase().contains(q) ||
        s.deviceCode.toLowerCase().contains(q) ||
        s.note.toLowerCase().contains(q)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(
            '${t('ရောင်းမှတ်တမ်း', 'Sales log')} (${sales.length})',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
        OutlinedButton.icon(
          onPressed: sales.isEmpty ? null : _exportCsvFile,
          icon: const Icon(Icons.save_alt_outlined),
          label: Text(t('CSV file သိမ်း', 'Save CSV file')),
        ),
      ]),
      const SizedBox(height: 12),
      TextField(
        controller: searchCtrl,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: t('ရှာ (နာမည်/serial/device)', 'Search'),
          prefixIcon: const Icon(Icons.search),
          border: const OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 10, children: [
        OutlinedButton.icon(
          onPressed: sales.isEmpty
              ? null
              : () => _copy(salesCsv(sales), t('CSV copy ပြီး', 'CSV copied')),
          icon: const Icon(Icons.copy),
          label: Text(t('CSV copy', 'Copy CSV')),
        ),
        Builder(builder: (context) => OutlinedButton.icon(
              onPressed: () => _importCsvDialog(context),
              icon: const Icon(Icons.upload_file_outlined),
              label: Text(t('CSV import', 'Import CSV')),
            )),
      ]),
      const SizedBox(height: 12),
      if (shown.isEmpty)
        Text(t('မှတ်တမ်း မရှိသေးပါ', 'No sales yet'))
      else
        for (final s in shown)
          Card(child: ListTile(
            leading: const Icon(Icons.receipt_outlined),
            title: Text('${s.scope} · ${s.serial} · ${s.buyer}'),
            subtitle: Text(
                '${s.date}\n${s.deviceCode}${s.note.isEmpty ? '' : '\n${s.note}'}'),
            isThreeLine: true,
            trailing: Wrap(children: [
              IconButton(
                tooltip: t('Key copy', 'Copy key'),
                icon: const Icon(Icons.copy),
                onPressed: () => _copy(s.key, t('Key copy ပြီး', 'Key copied')),
              ),
              IconButton(
                tooltip: t('ဖျက်', 'Delete'),
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  setState(() => sales.remove(s));
                  _saveSales();
                },
              ),
            ]),
          )),
    ]);
  }
}
