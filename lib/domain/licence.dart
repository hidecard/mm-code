/// Licence-key format helpers.
///
/// Format: `MMCODE-XXXX-XXXX-XXXX` where each `X` is an uppercase
/// letter or digit. This file only checks the *shape* of a key;
/// cryptographic verification (Ed25519 signature check) lives with
/// the licence service and is intentionally not faked here.

final RegExp _licencePattern =
    RegExp(r'^MMCODE-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$');

/// Normalises user input: trims, removes all internal spaces and
/// uppercases, so `mmcode-ab12 cd34-ef56` becomes
/// `MMCODE-AB12CD34-EF56` (still not a valid shape — groups must be
/// 4-4-4 — but consistently normalised for comparison/storage).
String normalizeLicence(String key) {
  return key.trim().replaceAll(' ', '').toUpperCase();
}

/// True when [key], after [normalizeLicence], matches
/// `MMCODE-XXXX-XXXX-XXXX` with alphanumeric uppercase groups.
bool isValidLicenceFormat(String key) {
  return _licencePattern.hasMatch(normalizeLicence(key));
}
