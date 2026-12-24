import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mm_code_admin/main.dart';
import 'package:mm_code_admin/src/ed25519.dart';
import 'package:mm_code_admin/src/licence.dart';
import 'package:mm_code_admin/src/pin.dart';
import 'package:mm_code_admin/src/sha512.dart';
import 'dart:io';
import 'dart:convert' show utf8;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.path,
    );
  });
  test('SHA-512 abc FIPS vector', () {
    expect(hexEncode(sha512(utf8.encode('abc'))),
        'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f');
  });
  test('RFC 8032 TEST 1', () {
    final seed = hexDecode(
        '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60');
    expect(hexEncode(ed25519PublicKey(seed)),
        'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a');
    expect(hexEncode(ed25519Sign(seed, const [])),
        'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b');
  });
  test('issue -> verify roundtrip, wrong device, tamper', () {
    final seed = hexDecode(
        '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff');
    final pub = ed25519PublicKey(seed);
    final key = buildLicenceKey('TEST1234', seed,
        deviceCode: 'K7XF-H5CO-KCUW-UIQP');
    expect(key, startsWith('MMCODE-PRO-TEST1234-'));
    expect(
        checkLicenceKeyWith(key, pub, deviceCode: 'K7XF-H5CO-KCUW-UIQP'),
        LicenceVerdict.valid);
    expect(
        checkLicenceKeyWith(key, pub, deviceCode: 'AAAA-BBBB-CCCC-DDDD'),
        LicenceVerdict.wrongDevice);
    expect(
        checkLicenceKeyWith(key.replaceFirst('TEST1234', 'TEST1235'), pub,
                deviceCode: 'K7XF-H5CO-KCUW-UIQP'),
            LicenceVerdict.invalid);
    // Old format-only key never verifies.
    expect(
        checkLicenceKeyWith('MMCODE-AB12-CD34-EF56', pub,
                deviceCode: 'K7XF-H5CO-KCUW-UIQP'),
            LicenceVerdict.invalid);
  });
  test('CSV export escapes', () {
    final csv = salesCsv([
      Sale(date: '2026-12-24', serial: 'ABC12345', scope: 'PRO',
          deviceCode: 'K7XF-H5CO-KCUW-UIQP', buyer: 'A "B"', note: '19k',
          key: 'MMCODE-PRO-...')
    ]);
    expect(csv, contains('"A ""B"""'));
    expect(csv.split('\n').length, 2);
  });
  test('PIN hash verify / wrong / salt / format / lockout', () {
    final rec = createPinRecord('1234', salt: List.filled(16, 7));
    expect(rec.verify('1234'), isTrue);
    expect(rec.verify('1235'), isFalse);
    expect(rec.verify('123'), isFalse);
    expect(rec.hashHex, isNot(contains('1234')));
    final rec2 = createPinRecord('1234', salt: List.filled(16, 9));
    expect(rec2.hashHex, isNot(rec.hashHex)); // salt changes hash
    final restored = PinRecord.fromJson(rec.toJson());
    expect(restored.verify('1234'), isTrue);
    expect(isValidPin('1234'), isTrue);
    expect(isValidPin('123456'), isTrue);
    expect(isValidPin('123'), isFalse);
    expect(isValidPin('1234567'), isFalse);
    expect(isValidPin('12a4'), isFalse);
    expect(pinLockoutSeconds(2), 0);
    expect(pinLockoutSeconds(3), 1);
    expect(pinLockoutSeconds(5), 4);
    expect(pinLockoutSeconds(99), 30);
  });
  test('CSV parse roundtrip + filename + file write/read', () async {
    final sales = [
      Sale(date: '2026-12-24T10:00:00', serial: 'ABC12345', scope: 'PRO',
          deviceCode: 'K7XF-H5CO-KCUW-UIQP', buyer: 'A, "B"', note: '49k\npaid',
          key: 'MMCODE-PRO-ABC12345-X-Y'),
      Sale(date: '2026-12-24T11:00:00', serial: 'DEF67890', scope: 'PRO',
          deviceCode: 'AAAA-BBBB-CCCC-DDDD', buyer: 'မောင်', note: '',
          key: 'MMCODE-PRO-DEF67890-X-Y'),
    ];
    final parsed = parseSalesCsv(salesCsv(sales));
    expect(parsed.length, 2);
    expect(parsed[0].buyer, 'A, "B"');
    expect(parsed[0].note, '49k\npaid');
    expect(parsed[1].buyer, 'မောင်');
    expect(csvFilename(DateTime(2026, 12, 24)), 'mm-code-sales-20261224.csv');
    final dir = await Directory.systemTemp.createTemp('admin_csv_test');
    addTearDown(() => dir.delete(recursive: true));
    final file = await writeSalesCsvFile(dir.path, sales,
        now: DateTime(2026, 12, 24));
    expect(file.path, endsWith('mm-code-sales-20261224.csv'));
    final back = parseSalesCsv(await file.readAsString());
    expect(back.map((e) => e.serial), ['ABC12345', 'DEF67890']);
  });
  testWidgets('first launch shows PIN setup, locked hides seed/sales',
      (tester) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const AdminApp());
    await tester.runAsync(() =>
        Future<void>.delayed(const Duration(seconds: 2)));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('PIN အသစ်'), findsWidgets);
    expect(find.byIcon(Icons.vpn_key_outlined), findsNothing);
  });
  testWidgets('correct PIN unlocks to issue page', (tester) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rec = createPinRecord('2468', salt: List.filled(16, 3));
    await tester.pumpWidget(AdminApp(initialPinRecord: rec));
    await tester.runAsync(() =>
        Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    expect(find.textContaining('PIN ထည့်ပါ'), findsWidgets);
    await tester.enterText(find.byType(TextField).first, '0000');
    await tester.tap(find.byIcon(Icons.lock_open));
    await tester.pump();
    expect(find.textContaining('PIN မှားနေတယ်'), findsWidgets);
    await tester.enterText(find.byType(TextField).first, '2468');
    await tester.tap(find.byIcon(Icons.lock_open));
    await tester.pump();
    expect(find.byIcon(Icons.vpn_key_outlined), findsWidgets);
  });
}
