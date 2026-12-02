#!/usr/bin/env bash
# Local run wrapper for Termux proot (ARM64) — docs/local-termux-run.md
#
# Ensures the environment-side patches are in place, then starts
# `flutter run`. All non-script arguments are passed through (e.g.
# --dart-define=AGNES_API_KEY=...).
#
# Usage: scripts/local-run.sh [-d <device>] [--dart-define=AGNES_API_KEY=...]
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLUTTER=/opt/flutter/bin/flutter
cd "$REPO_DIR"

# 0) Sync deps first: a pub re-resolution may download a NEW plugin version
#    whose build.gradle lacks the local patch — patch AFTER resolution.
"$FLUTTER" pub get

# 1) Debian aapt2 can only parse SDK <=34. FlutterExtension drives the app
#    module AND plugins that read flutter.compileSdkVersion. Seds are
#    no-ops when the pin is already present.
FE=/opt/flutter/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt
if ! grep -q 'val compileSdkVersion: Int = 34' "$FE"; then
  sed -i 's/val compileSdkVersion: Int = 36/val compileSdkVersion: Int = 34/' "$FE"
  if ! grep -q 'val compileSdkVersion: Int = 34' "$FE"; then
    echo "[local-run] ERROR: no compileSdk 36 default left to patch in $FE" >&2
    echo "           Inspect it manually per docs/local-termux-run.md §1." >&2
    exit 1
  fi
  echo "[local-run] FlutterExtension compileSdk pinned to 34 (patch re-applied)."
fi
if ! grep -q 'val targetSdkVersion: Int = 34' "$FE"; then
  sed -i 's/val targetSdkVersion: Int = 36/val targetSdkVersion: Int = 34/' "$FE"
  grep -q 'val targetSdkVersion: Int = 34' "$FE" || {
    echo "[local-run] ERROR: targetSdk pin failed — see docs/local-termux-run.md §1." >&2
    exit 1
  }
fi

# 2) Plugins hard-coding SDK/AndroidX pins that exceed the Debian aapt2's
#    SDK-34 ceiling: cap them in every installed copy.
for J in ~/.pub-cache/hosted/pub.dev/jni-*/android/build.gradle; do
  [ -f "$J" ] || continue
  if grep -qE 'compileSdk = 3[56]' "$J"; then
    sed -i 's/compileSdk = 35/compileSdk = 34/; s/compileSdk = 36/compileSdk = 34/' "$J"
    echo "[local-run] jni compileSdk pinned to 34: $J"
  fi
done
for U in ~/.pub-cache/hosted/pub.dev/url_launcher_android-*/android/build.gradle.kts; do
  # 6.3.33 pins core 1.17.0 / browser 1.9.0 (demand compileSdk 36); the
  # rest of the graph resolves core 1.13.1. Seds are no-ops when values
  # differ — safe on any version.
  sed -i 's/androidx.core:core:1.17.0/androidx.core:core:1.13.1/; s/androidx.browser:browser:1.9.0/androidx.browser:browser:1.8.0/' "$U" 2>/dev/null || true
done
# 2b) Phase 5 pick/connectivity plugins declare AndroidX floors that
#     demand compileSdk 36 (activity 1.13 / core 1.18, plus their
#     navigationevent transitive), while each module itself compiles at
#     34 through the FlutterExtension pin. Cap them to the last floors
#     buildable against SDK 34 (core 1.13.1, activity 1.9.3 — carries
#     every ActivityResultContracts API the picker uses).
for P in ~/.pub-cache/hosted/pub.dev/image_picker_android-*/android/build.gradle.kts \
         ~/.pub-cache/hosted/pub.dev/android_file_picker-*/android/build.gradle.kts \
         ~/.pub-cache/hosted/pub.dev/connectivity_plus-*/android/build.gradle; do
  [ -f "$P" ] || continue
  if grep -qE 'androidx.(core:core(-ktx)?:1.18.0|activity:activity:1.13.0)' "$P"; then
    sed -i -e 's/androidx.core:core-ktx:1.18.0/androidx.core:core-ktx:1.13.1/' \
           -e 's/androidx.core:core:1.18.0/androidx.core:core:1.13.1/' \
           -e 's/androidx.activity:activity:1.13.0/androidx.activity:activity:1.9.3/' "$P"
    echo "[local-run] AndroidX SDK-34 floor applied: $P"
  fi
done
# 2c) Phase 6 plugins declare compileSdk 35 (jni_flutter 1.0.4+1,
#     sqlite3_flutter_libs 0.5.42); the SDK-34 Debian aapt2 ceiling needs
#     them pinned like the rest. Seds are no-ops when values already match.
for G in ~/.pub-cache/hosted/pub.dev/jni_flutter-*/android/build.gradle \
         ~/.pub-cache/hosted/pub.dev/sqlite3_flutter_libs-*/android/build.gradle; do
  [ -f "$G" ] || continue
  if grep -q 'compileSdk = 35' "$G"; then
    sed -i 's/compileSdk = 35/compileSdk = 34/' "$G"
    echo "[local-run] compileSdk pinned to 34: $G"
  fi
done

# 3) Fast loop: debug build is JIT — no gen_snapshot, no QEMU slowdown.
#    NOTE: `flutter run` does NOT accept --target-platform (build-only
#    flag); the device's ABI is selected automatically.
exec "$FLUTTER" run "$@"
