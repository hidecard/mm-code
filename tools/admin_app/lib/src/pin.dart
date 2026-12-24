/// PIN lock for the licence admin app.
/// Only a salted, iterated SHA-512 hash is stored — never the PIN itself.
library;

import 'dart:convert';
import 'dart:math';

import 'licence.dart' show hexDecode, hexEncode;
import 'sha512.dart';

const pinIterations = 2000;

bool isValidPin(String pin) => RegExp(r'^\d{4,6}$').hasMatch(pin);

class PinRecord {
  PinRecord({required this.saltHex, required this.hashHex});
  final String saltHex;
  final String hashHex;

  Map<String, dynamic> toJson() => {'salt': saltHex, 'hash': hashHex};
  factory PinRecord.fromJson(Map<String, dynamic> j) => PinRecord(
      saltHex: '${j['salt'] ?? ''}', hashHex: '${j['hash'] ?? ''}');

  bool verify(String pin) {
    if (!isValidPin(pin) || saltHex.isEmpty || hashHex.isEmpty) return false;
    final candidate = _hashPin(pin, hexDecode(saltHex));
    // Constant-time-ish compare.
    var diff = candidate.length ^ hashHex.length;
    for (var i = 0; i < candidate.length && i < hashHex.length; i++) {
      diff |= candidate.codeUnitAt(i) ^ hashHex.codeUnitAt(i);
    }
    return diff == 0;
  }
}

String _hashPin(String pin, List<int> salt) {
  var digest = sha512([...salt, ...utf8.encode(pin)]);
  for (var i = 1; i < pinIterations; i++) {
    digest = sha512([...digest, ...salt]);
  }
  return hexEncode(digest);
}

/// Create a record for [pin]. [salt] is injectable for tests; normally a
/// fresh 16-byte secure-random salt is generated.
PinRecord createPinRecord(String pin, {List<int>? salt}) {
  assert(isValidPin(pin));
  final s = salt ??
      List<int>.generate(16, (_) => Random.secure().nextInt(256));
  return PinRecord(saltHex: hexEncode(s), hashHex: _hashPin(pin, s));
}

/// Delay (seconds) imposed after [failedAttempts] wrong PIN entries.
int pinLockoutSeconds(int failedAttempts) {
  if (failedAttempts < 3) return 0;
  final shift = failedAttempts - 3;
  return shift >= 5 ? 30 : (1 << shift);
}
