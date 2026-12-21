# Release signing for Bula's Android apps (D-39)

## Why it matters

Android installs an update only if it is signed with **the same key** as the
installed app.

- **Lost key:** installed apps can never be updated. Every café would have
  to uninstall, and uninstalling deletes the app's data on that phone.
- **Leaked key:** someone else can make "updates" that phones accept.

Until 21 Dec 2026 every Bula build was signed with Flutter's **debug key**.
That key is the same on every developer's computer, so it protects nothing.

## Impact of switching now (the migration plan)

- **No café uses Bula yet.** The only installs are demo builds on the
  owner's A36 test phone (Bula Demo and the hub spike), holding made-up data
  only.
- The first build signed with the new key will not install over those debug
  builds. **Uninstall the demo apps once**, then install the new build.
  Nothing real is lost.
- From then on, every customer build uses the upload key, and no debug-signed
  build ever goes to a customer.
- **Play Store (later):** enrol in Play App Signing. Google keeps the app
  signing key; this upload key only proves uploads come from us, and Google
  can reset a lost upload key. Phones that installed the APK directly (not
  from Play) still depend on this key, so back it up as described below.

## One-time setup (owner, on the laptop or Mac)

1. Run `powershell -File scripts/new_upload_key.ps1`.
   - keytool asks for a password. Choose a long one (5 or more random
     words) and store it in your password manager.
   - The key is written to `%USERPROFILE%\bula-keys\bula-upload.jks`,
     outside the repository.
   - `apps/staff/android/key.properties` and
     `apps/prototype/android/key.properties` are written; they hold the
     path and alias only. Git ignores them.
2. **Back up the key file** to two places that are not this laptop:
   - an encrypted USB stick kept at home or in a safe;
   - the password manager's file attachment, or a second encrypted USB
     stick kept elsewhere.

   Write the key's SHA-256 fingerprint (the script prints it) on paper with
   the backups, so a restored key can be checked.
3. Never put the key file or its password in Git, email, chat, cloud notes
   or the server.

## Building a customer release

```powershell
$p = Read-Host 'Keystore password' -AsSecureString
$env:BULA_KEYSTORE_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($p))
powershell -File scripts/build_release.ps1 -App staff
Remove-Item Env:BULA_KEYSTORE_PASSWORD
```

`build_release.ps1`:

- refuses to build without `key.properties` and the password;
- builds APKs split per CPU type (smaller downloads) and an AAB for Play;
- obfuscates the Dart code (`--obfuscate`);
- keeps the debug symbols in `%USERPROFILE%\bula-symbols\<app>-<version>`.
  These are needed to read crash traces; keep them privately and back them
  up with the release;
- checks that each APK is **not** signed with the debug key.

## Without the key

`flutter run --release` and `flutter build apk` still work for development:
Gradle warns and uses the debug key. Such builds are for testing only.

## Rotation

Do not change the upload key. If it ever leaks:

- Play users: ask Google to reset the upload key.
- APK users: install a new key with Android's key rotation (APK Signature
  Scheme v3, `apksigner rotate`). Plan it first; never just switch keys.
