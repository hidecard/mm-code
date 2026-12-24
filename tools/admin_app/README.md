# Mm Code Licence Admin (app)

Smith's offline admin app for issuing **1 device = 1 key** Mm Code Pro
licence keys. Android / Windows / macOS (Flutter).
No server, no account, no internet needed.

## PIN lock

- First launch: set a **4-6 digit PIN** (entered twice). Only a salted,
  iterated SHA-512 hash is stored (`mm_code_admin_pin.json`) — never the PIN.
- The app locks on every launch, after **2 minutes in the background**, and
  with the **Lock** button (app bar / Settings). Locking also clears the
  loaded seed from memory. Seed and sales screens are unreachable while locked.
- Wrong PINs add a growing wait (1s, 2s, 4s … max 30s after 3 failures).
- Change the PIN in **ဆက်တင် (Settings)** with the current PIN.
- **Forgotten PIN cannot be recovered.** The only way back is clearing app
  data / uninstalling, which **deletes the stored seed and the sales log**.
  Keep the seed offline backup and export CSV regularly (below).

## Workflow

1. Buyer opens Mm Code -> **Settings -> Pro Lifetime**, copies their
   **Device code**
   (e.g. `K7XF-H5CO-KCUW-UIQP`) and sends it to Smith with payment.
2. Smith opens this Admin app, unlocks the seed, pastes the Device code,
   buyer name + note (Pro lifetime, 19,000 MMK — one scope only),
   taps **Key ထုတ်ပါ**, copies the key and sends it back.
3. Buyer pastes the key into Mm Code. It unlocks **only on that device**.
4. Every issued key is saved in the **မှတ်တမ်း (Sales)** tab with search.
   **CSV file သိမ်း** writes `mm-code-sales-YYYYMMDD.csv` into the app
   documents folder and shows the full path; **CSV copy** copies the same
   CSV; **CSV import** restores a log by pasting CSV content (duplicates
   by serial+key are skipped).

Reinstalling Mm Code or clearing its data creates a **new Device code** —
check the sales log, then issue a fresh key for the new code.

## Seed safety (critical)

- The private seed is the whole business: anyone holding it can mint keys.
- Paste the seed hex (64 chars) once; the app stores it **only in its own
  private app storage** on that device and never sends it anywhere.
  Use **Lock** when done; **Seed ဖြုတ်** deletes the stored copy.
- Keep the original seed file backed up **offline** (USB / paper), outside
  any repo. Never commit it, never send it in chat.
- The app shows green when the seed matches the Mm Code app public key;
  orange mismatch means issued keys will NOT verify in Mm Code.
- Do not publish this admin app with a seed inside it. The seed is loaded
  at runtime by Smith only.

## Build / run

```sh
cd tools/admin_app
flutter pub get
flutter run                 # phone or desktop
flutter build apk --release # Android
flutter build windows --release
flutter build macos --release
```

CI: `.github/workflows/admin-ci.yml` in the mm-code repo (analyze/test +
Android/Windows/macOS artifacts, Flutter 3.35.7 pin).

## Honest limits

- Sales log + stored seed + PIN hash live in app-private storage;
  uninstalling / clearing data deletes them — export the CSV file after
  every sale day and keep the seed backup offline.
- CSV export saves into app documents (path shown in-app); there is no
  share-sheet plugin — copy the file/path or use CSV copy to move it.
- Offline keys cannot be revoked per-buyer; the sales log is the record
  for re-issues.
