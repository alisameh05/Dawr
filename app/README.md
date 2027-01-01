# DAWR Mobile App (`app/`)

Flutter Android baseline for **DAWR (دور)**, structured per `AD-11` in [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) and verified with the same local checks used by `app-ci` (`GW-05` in [docs/GIT_WORKFLOW.md](../docs/GIT_WORKFLOW.md)).

## Tested Toolchain

| Component | Tested Version / Requirement | Notes |
| --- | --- | --- |
| Flutter SDK | `3.47.5` (`channel stable`) | Flutter 3.x required (`TR-17`) |
| Dart SDK | `3.13.4` (`sdk: ^3.13.4`) | Bundled with Flutter `3.47.5` |
| Java JDK | Java 21 (`Temurin 21.0.13.1+2`) | Required to run Gradle `9.3.1` / AGP `9.1.0`; `JAVA_HOME` must point to JDK 21 |
| Android SDK | `compileSdk` 37, `targetSdk` 36, `minSdk` 26 | `minSdk 26` targets Android 8.0+ (`TR-17`); tested with `platform-tools` `37.0.3`, `platforms;android-36`, `platforms;android-37.0`, `build-tools;36.0.0`, and `ndk;28.2.13676358` (space-free SDK path recommended) |

## Setup on a Clean Checkout

1. Install **Flutter 3.47.5+** (Dart 3.13.4+) and verify `flutter --version` and `dart --version`.
2. Install **Java 21** (e.g., Eclipse Temurin 21) and set `JAVA_HOME` and `PATH` so `java -version` reports Java 21.
3. Install the **Android SDK** (`platform-tools`, `platforms;android-36`, `platforms;android-37.0`, `build-tools;36.0.0`, and `ndk;28.2.13676358`) via Android Studio or Android SDK Command-Line Tools (`cmdline-tools/latest`) in a space-free directory, configure `ANDROID_HOME` (or `flutter config --android-sdk <path>`), and accept licenses:
   ```bash
   flutter doctor --android-licenses
   ```
4. No Firebase config (`google-services.json`, `firebase_options.dart`), cloud credentials, release `.jks` keystore (`key.properties`), or running backend is required to resolve dependencies, run tests, or build the Android debug APK.

## Local Verification Sequence (`app-ci`)

Run these commands from `app/` in order (each step must exit `0`):

```bash
cd app
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
flutter test
flutter build apk --debug
```

- **Debug APK artifact path:** `app/build/app/outputs/flutter-apk/app-debug.apk`
- **Reproducibility:** `app/pubspec.lock` and the Gradle wrapper (`app/android/gradlew`, `app/android/gradlew.bat`, `app/android/gradle/wrapper/`) are committed. `app/android/local.properties` and `app/build/` remain gitignored.

### Paper Pass tests

Use `test/support/app_harness.dart` to pump `DawrApp` with a test clock, preferences and build number. Visual checks are widget tests, not golden images: `test/paper_pass_screens_test.dart` pumps the launch, buttons, Settings, gates, Welcome and role shells in all eight locale, appearance and text-scale combinations and asserts the key widgets with no overflow exceptions. Run `flutter test test/paper_pass_screens_test.dart` to check them.

### Dev Scenario Panel (debug builds)

In debug builds, an unset `DAWR_ENV` defaults to `emulator` (requiring the local Firebase Emulator Suite on Auth `9099`, Firestore `8080`, and Functions `5001` in `europe-west3`, with no panel). `DAWR_ENV=staging` and `DAWR_ENV=prod` target live Firebase projects (`dawr-staging` / `dawr-prod`), and non-debug builds default to `prod` and reject `DAWR_ENV=fake`.

Run `flutter run --dart-define=DAWR_ENV=fake` and tap the tab on the trailing edge of the screen to open the Dev Scenario Panel. The panel signs in as each synthetic role, forces the app offline and back, sets how the next Google sign-in ends and whether that account has a name, toggles the maintenance gate, runs Call next, Skip, Pause and Auto-close active visit on the signed-in person's Queue (following the Staff desk's Queue switcher), and offers Run daily reset to cancel Waiting/Called Tickets, auto-close Serving Tickets and close every non-archived demo Queue across all demo Organizations as Cairo midnight does. It drives the shared in-memory `FakeBackend` and `FakeConnectivity`, so it needs no backend. While offline only the Offline and Maintenance switches and the Google sign-in controls respond.

`main.dart` keeps the panel and fake overrides behind the compile-time constant `kDebugMode`. `test/release_build_test.dart` compiles the app the way `flutter build --release` does and checks that `DevScenarioPanel`, `FakeBackend`, all 7 fake repositories, `FakeConnectivity`, and `DawrDebugAppCheckProvider` are tree-shaken out while the live Firebase repositories remain. The compile takes about a minute.

## Feature-First Architecture & `AD-11` Boundaries

```text
lib/
├── main.dart                     # Runs DawrApp inside the root ProviderScope
├── app.dart                      # Root DawrApp widget
├── dev/                          # Debug-only Dev Scenario Panel (absent from release builds)
├── core/
│   ├── core.dart                 # Public core exports
│   ├── data/                     # Shared device adapters
│   ├── domain/                   # Pure Dart domain constants/logic (no Flutter/Firebase)
│   └── presentation/             # Shared theme, buttons and launch widgets
└── features/
    ├── auth/                     # auth.dart + data/ domain/ presentation/
    ├── organization/             # organization.dart + data/ domain/ presentation/
    ├── queue_ops/                # queue_ops.dart + data/ domain/ presentation/
    ├── customer_ticket/          # customer_ticket.dart + data/ domain/ presentation/
    ├── analytics/                # analytics.dart + data/ domain/ presentation/
    ├── reviews/                  # reviews.dart + data/ domain/ presentation/
    └── settings/                 # settings.dart + data/ domain/ presentation/
```

### Boundary Enforcement: Tooling vs. Code Review

| Boundary / Rule | Enforced By | How It Fails |
| --- | --- | --- |
| Formatting consistency | `dart format --output=none --set-exit-if-changed .` | Exits non-zero on any formatting drift |
| Lint rules, strict types, unused code, `package:` imports (`always_use_package_imports`), external `src/` imports (`implementation_imports`) | `dart analyze --fatal-infos` + `analysis_options.yaml` (`package:flutter_lints/flutter.yaml`) | Exits non-zero on errors, warnings, and info diagnostics |
| `domain/` free of `package:flutter/`, `dart:ui`, `package:firebase_*`, `package:cloud_firestore`, `package:cloud_functions`, and Flutter-coupled `core.dart`; cross-feature/root imports limited to `<feature>.dart` barrels or `core/`; `core/` independent of `features/`; no relative imports; zero direct Cloud Firestore writes (`set`, `update`, `delete`, `add`, `batch`, `runTransaction`, `WriteBatch`, `SetOptions`, `FieldValue`) in client code | `flutter test` (`test/ad11_boundaries_test.dart`) | Unit test fails on violating imports, missing feature barrels, or Firestore write calls |
| Semantic layer separation (no UI logic in `domain/`, no business rules in `presentation/`), intra-feature layer direction (`presentation` -> `domain` -> `data`), and keeping `main.dart` / `app.dart` thin | **Code review** (`AGENTS.md` / `AD-11`) + server-side `Access Rules` | Caught in PR review (and denied at runtime by Firestore rules) |
