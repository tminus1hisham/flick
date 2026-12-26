# Hardening: obfuscation and anti-clone

How Flick's release build is protected against casual decompiling and against being
repackaged into a clone ("mirrored"). This is the manual for the measures in the build;
the code lives in `android/app/build.gradle.kts`, `android/app/proguard-rules.pro`,
`android/app/src/main/.../Integrity.kt`, the manifest, and `.github/workflows/release.yml`.

## What this does and doesn't do

Client-side hardening **raises the cost** of decompiling and cloning. It does not — and
cannot — prevent either. Everything the app does at runtime is, by definition, reachable on a
device the attacker controls:

- A rooted phone + Frida reads any value the app decrypts or assembles in memory.
- `jadx`/`apktool` + a text editor patches out any check the app makes about itself.

So the goal is **deterrence against the 95%**: the person who runs a one-click decompiler, or
rebrands the APK and reposts it, not the one who writes a Frida script. We spend effort where
that payoff is good and name the ceiling on each measure. The honest ranking:

| Measure | Stops | Ceiling |
|---|---|---|
| Dart `--obfuscate` | reading app logic from `libapp.so` symbol names | string literals stay readable; AOT logic still traceable |
| R8 on Kotlin | reading the FCTV/Moviepire/torrent orchestration | open-source libs stay readable; determined RE still works |
| `allowBackup=false` | `adb backup` lifting saved data off a non-rooted phone | useless on a rooted device |
| Signature check | a rebranded, re-signed clone running unmodified | patched out in minutes by anyone who can decompile |

Threat model in scope: casual decompile, APK repackage/rebrand, update-channel hijack.
Out of scope: runtime extraction on a rooted/instrumented device.

## Layer 1 — Dart (`--obfuscate`)

CI builds with `flutter build apk --release --obfuscate --split-debug-info=build/symbols`.

- **Renames** Dart class/method/field names in the AOT snapshot inside `libapp.so`, so a
  decompile no longer reads `StreamStarter._race`, `rankStreams`, etc.
- **Does NOT touch string literals.** The TMDB key, the FCTV AES key, the Firestore bootstrap
  URL are still plain strings in the binary — `--obfuscate` is not secret protection. See
  "Secrets" below for why we don't try to hide them.
- **Symbols are a liability if leaked.** `build/symbols/` + `mapping.txt` de-obfuscate crash
  traces, so CI keeps them as a GitHub Actions artifact (`symbols-<version>`, 90-day retention), not a
  release asset. The repository is public, so anyone signed in to GitHub can download it. To read a release crash:
  `flutter symbolize -i <stack.txt> -d build/symbols/app.android-arm64.symbols`.

## Layer 2 — R8 / ProGuard (Kotlin)

`android/app/build.gradle.kts` release buildType sets `isMinifyEnabled = true` with
`proguard-rules.pro`. This renames and shrinks the Kotlin layer — the part worth hiding, since
`dev.local.flick.**` holds the FCTV CDN signing, Moviepire browser flow and torrent control.

**Why the keep rules are what they are.** R8 strips/renames anything it can't see a reference
to. Flick's own classes are reached by direct Kotlin references from `MainActivity` (or kept
automatically because the manifest names `.MainActivity` / `.DownloadService`), so they rename
safely. We keep only third-party packages that resolve classes **by name at runtime**, which
R8 cannot follow:

- `org.libtorrent4j.**` — SWIG/JNI; native code calls back into listener classes by name.
- `com.alexmercerind.**` — media_kit's video surface, touched from native playback.
- `com.bbflight.background_downloader.**` — WorkManager instantiates its Workers by name.
- `native <methods>` — never renamed (JNI entry points).

`io.flutter.**` is covered by the Flutter embedding AAR's own consumer rules; no manual keep.

**`isShrinkResources` is off** on purpose. It is size-only (not anti-decompile) and can strip
assets looked up dynamically — the intro WAV, the launcher banner. Turn it on only after a
device build confirms those still load.

**Debugging an R8 crash.** A release build can compile clean and then crash with
`ClassNotFoundException` / `NoSuchMethodError` / `UnsatisfiedLinkError` on a path that uses
reflection or JNI in a package we didn't keep. Fix = add a `-keep class <pkg>.** { *; }` for
it, not disable R8. Symbolicate the trace with `build/app/outputs/mapping/release/mapping.txt`.

## Layer 3 — Anti-clone

`Integrity.kt` + a call in `MainActivity.configureFlutterEngine`. A repackaged mirror has a
different package name or a different signing certificate; a mismatch shows a non-dismissable
"modified build" notice and closes the app.

**Ships disabled by default.** `EXPECTED_CERT_SHA256` is empty, so the check is a no-op until
you paste the real value — a wrong constant can then never brick a legitimate install. To turn
it on:

1. Get your release cert's SHA-256:
   `keytool -list -v -keystore <release.jks>` → the `SHA256:` line, or
   `apksigner verify --print-certs app-release.apk` → "certificate SHA-256 digest".
2. Strip the colons, lowercase it, paste into `EXPECTED_CERT_SHA256` in `Integrity.kt`.
3. The check is skipped in debug/profile builds (`FLAG_DEBUGGABLE`), so dev and the Kotlin
   tests are unaffected. Verify a release build of the real APK still starts.

**Ceiling:** the comparison is in code. Someone who can decompile can delete the call. R8
renaming makes it harder to find; that's all. This is deterrence, not a lock.

**The update channel is already safe, by OS guarantee.** The in-app updater
(`lib/screens/sources.dart`, `flutter_ota_update`) is pinned in code to `owner: 'tminus1hisham',
repo: 'flick'` over HTTPS, and **Android refuses to install an update APK signed with a
different key than the installed app.** So a clone server can't push a foreign APK as an
"update" to real users, and a sideloaded clone is caught by the signature check above. We add
no custom APK-verification code — it would duplicate an OS guarantee.

## Secrets — why we don't obfuscate them

The "secrets" in the binary are not Flick's and are not secret:

- **TMDB key** (`lib/moviepire.dart`) is TMDB's **public** v3 API key, shared by every user of
  the Moviepire frontend. Hiding it protects nothing.
- **FCTV AES key/IV and CDN salt** (`lib/live/fctv.dart`, `Fctv.kt`) were reverse-engineered
  **out of** the FCTV app — already extractable from the original by anyone who wanted them.

Obfuscating them in Flick buys no protection, and would double the Dart↔Kotlin byte-identical
fragility those values must keep. So we don't. The only robust fix for a genuine app secret is
to never embed it — put it behind a **server-side proxy** the app calls. Flick has no backend,
so that's deferred; if one is ever added, route provider lookups through it and the keys leave
the client entirely.

**What is handled correctly:** Flick's own **release signing key** — the one secret that
matters — is gitignored (`android/key.properties`) and injected in CI from GitHub secrets
(`KEYSTORE_BASE64` etc.). Keep it that way; it never belongs in the repo.

## What we deliberately skipped

- **Root / debugger detection** — not added. It is bypassed trivially, carries high
  false-positive risk, and punishes legitimate users on rooted phones for no real security gain.
- **`usesCleartextTraffic`** — left `true`. The loopback torrent `StreamServer` and FCTV HLS
  proxy are plain HTTP, and user-added addons may be HTTP. It is not a decompile/clone vector.
  If addons were ever forced to HTTPS, scope cleartext to `127.0.0.1` via a
  `network_security_config.xml`.
- **Local release signing fallback** — `build.gradle.kts` falls back to the **debug** key when
  `android/key.properties` is absent, so a local `flutter build apk --release` can produce a
  debug-signed APK. CI refuses to publish an APK that isn't signed by the upload key.

## Build & verify checklist

1. `flutter analyze lib test` — clean.
2. `cd android && ./gradlew :app:testDebugUnitTest` — Kotlin tests pass (incl. `IntegrityTest`).
   Debug variant, so this does **not** exercise R8.
3. `flutter build apk --release --obfuscate --split-debug-info=build/symbols` — succeeds;
   confirm `build/app/outputs/mapping/release/mapping.txt` exists.
4. Confirm obfuscation took: `strings libapp.so | grep rankStreams` → absent; `jadx` the
   release `classes.dex` → `dev.local.flick` classes renamed, keep-packages intact.
5. **Release-build device smoke (the real gate — R8 breaks at runtime, not compile time):**
   torrent playback, a Live/FCTV channel, a direct addon stream, a download, and an OTA update
   check. The phone is the user's — ask before driving it; emulator first, phone for final.
6. With a configured `EXPECTED_CERT_SHA256`, a release build of the genuine APK starts normally
   (no "modified build" notice).
