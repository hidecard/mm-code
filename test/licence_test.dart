// Device-bound Ed25519 licence tests (pure Dart logic).
// Test seed below is a throwaway fixture, NOT Smith's real seed.
import 'dart:convert' show utf8;

import 'package:flutter_test/flutter_test.dart';

import '../lib/domain/ed25519.dart';
import '../lib/domain/licence.dart';
import '../lib/domain/sha512.dart';

void main() {
  final testSeed = List<int>.generate(32, (i) => i + 1);
  final testPublicKey = ed25519PublicKey(testSeed);
  const deviceA = 'K7XF-H5CO-KCUW-UIQP';
  const deviceB = 'AAAA-BBBB-CCCC-DDDD';

  group('sha512 / ed25519 primitives', () {
    test('sha512 FIPS vectors', () {
      expect(
        hexEncode(sha512(utf8.encode('abc'))),
        'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a'
        '2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f',
      );
      expect(
        hexEncode(sha512(const [])),
        'cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce'
        '47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e',
      );
    });

    test('ed25519 RFC 8032 test vector 1', () {
      final seed = hexDecode(
        '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60',
      );
      final publicKey = ed25519PublicKey(seed);
      expect(
        hexEncode(publicKey),
        'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a',
      );
      final signature = ed25519Sign(seed, const []);
      expect(
        hexEncode(signature),
        'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155'
        '5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b',
      );
      expect(ed25519Verify(publicKey, const [], signature), isTrue);
      expect(ed25519Verify(publicKey, utf8.encode('x'), signature), isFalse);
    });
  });

  group('device code', () {
    test('format + validity', () {
      final code = formatDeviceCode(List<int>.generate(10, (i) => i * 7));
      expect(code, matches(RegExp(r'^[A-Z2-7]{4}(-[A-Z2-7]{4}){3}$')));
      expect(isValidDeviceCode(code), isTrue);
      expect(isValidDeviceCode(code.toLowerCase()), isTrue);
      expect(isValidDeviceCode('not a code!'), isFalse);
      expect(isValidDeviceCode(''), isFalse);
    });

    test('normalization ignores dashes/case/spaces', () {
      expect(deviceTag(deviceA), deviceTag('k7xf h5co kcuw uiqp'));
      expect(deviceCodeHash(deviceA), deviceCodeHash('K7XFH5COKCUWUIQP'));
    });
  });

  group('device-bound licence key', () {
    test('sign/verify round-trip on the bound device', () {
      final key = buildLicenceKey('AB12CD34', testSeed, deviceCode: deviceA);
      expect(key, startsWith('MMCODE-PRO-AB12CD34-${deviceTag(deviceA)}-'));
      expect(
        checkLicenceKeyWith(key, testPublicKey, deviceCode: deviceA),
        LicenceVerdict.valid,
      );
      // Case/whitespace tolerant.
      expect(
        checkLicenceKeyWith(
          '  ${key.toLowerCase()} ',
          testPublicKey,
          deviceCode: deviceA,
        ),
        LicenceVerdict.valid,
      );
    });

    test('wrong device fails as wrongDevice', () {
      final key = buildLicenceKey('AB12CD34', testSeed, deviceCode: deviceA);
      expect(
        checkLicenceKeyWith(key, testPublicKey, deviceCode: deviceB),
        LicenceVerdict.wrongDevice,
      );
    });

    test('tampered serial / signature / device tag fails', () {
      final key = buildLicenceKey('AB12CD34', testSeed, deviceCode: deviceA);
      final tamperedSerial = key.replaceFirst('AB12CD34', 'AB12CD35');
      expect(
        checkLicenceKeyWith(tamperedSerial, testPublicKey, deviceCode: deviceA),
        LicenceVerdict.invalid,
      );
      final parts = key.split('-');
      parts[4] = parts[4][0] == 'A' ? 'B${parts[4].substring(1)}' : 'A${parts[4].substring(1)}';
      expect(
        checkLicenceKeyWith(parts.join('-'), testPublicKey, deviceCode: deviceA),
        LicenceVerdict.invalid,
      );
      final truncated = key.substring(0, key.length - 8);
      expect(
        checkLicenceKeyWith(truncated, testPublicKey, deviceCode: deviceA),
        LicenceVerdict.invalid,
      );
    });

    test('key signed with another seed fails', () {
      final otherSeed = List<int>.generate(32, (i) => 200 - i);
      final key = buildLicenceKey('AB12CD34', otherSeed, deviceCode: deviceA);
      expect(
        checkLicenceKeyWith(key, testPublicKey, deviceCode: deviceA),
        LicenceVerdict.invalid,
      );
    });

    test('old format-only key and garbage are invalid', () {
      for (final bad in [
        'MMCODE-AB12-CD34-EF56',
        '',
        'hello',
        'MMCODE-PRO-AB12CD34',
        'MMEXAM-ALL-AB12CD34-XXXXXXXX-AAAA',
      ]) {
        expect(
          checkLicenceKeyWith(bad, testPublicKey, deviceCode: deviceA),
          LicenceVerdict.invalid,
          reason: bad,
        );
      }
    });

    test('embedded public key is 32 bytes; test key does not pass it', () {
      expect(hexDecode(licencePublicKeyHex).length, 32);
      final key = buildLicenceKey('AB12CD34', testSeed, deviceCode: deviceA);
      expect(
        checkLicenceKey(key, deviceCode: deviceA),
        LicenceVerdict.invalid,
      );
    });
  });
}
