#!/usr/bin/env bash
# Local Android TV verification ladder for PRN Hub.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
export ANDROID_HOME="$SDK"
export ANDROID_SDK_ROOT="$SDK"
# Prefer the SDK adb — a Homebrew copy often starts a second daemon and hides emulators.
export PATH="$SDK/platform-tools:$SDK/emulator:$PATH"
AVD_NAME="${TV_AVD_NAME:-PrnHub_Android_TV_API34}"
TV_IMAGE="system-images;android-34;android-tv;arm64-v8a"
EMULATOR_BIN="$SDK/emulator/emulator"
AVDMANAGER="$SDK/cmdline-tools/latest/bin/avdmanager"
SDKMANAGER="$SDK/cmdline-tools/latest/bin/sdkmanager"
ADB_BIN="$SDK/platform-tools/adb"

usage() {
  cat <<'EOF'
Usage: tool/tv_local.sh <command>

Commands:
  test       Analyze + all unit/widget TV regressions (no device)
  desktop    Run TV UI on macOS with keyboard as a remote
  phone      Run TV UI on a connected phone (forced TV_MODE)
  emulator   Ensure Android TV AVD exists, boot it, print device id
  run-tv     Boot TV emulator if needed and flutter run in TV mode
  drive      Profile integration test for the TV player (needs device)
  help       Show this help

Environment:
  TV_AVD_NAME   AVD name (default: PrnHub_Android_TV_API34)
  ANDROID_HOME  Android SDK root
EOF
}

cmd_test() {
  flutter analyze
  flutter test
  echo
  echo "OK: local TV regressions passed."
  echo "Keyboard map for desktop/phone TV_MODE:"
  echo "  arrows = D-pad, Enter/Return = OK, Escape = Back"
}

cmd_desktop() {
  flutter run -d macos --dart-define=TV_MODE=true "$@"
}

cmd_phone() {
  local device
  device="$(flutter devices --machine | python3 -c '
import json,sys
devs=json.load(sys.stdin)
phone=next((d for d in devs if d.get("targetPlatform","").startswith("android") and d.get("emulator")==False), None)
print(phone["id"] if phone else "")
')"
  if [[ -z "$device" ]]; then
    echo "No physical Android device found. Connect one or use: $0 emulator" >&2
    exit 1
  fi
  echo "Using device: $device"
  flutter run -d "$device" --dart-define=TV_MODE=true "$@"
}

ensure_tv_image() {
  if [[ ! -d "$SDK/system-images/android-34/android-tv/arm64-v8a" ]]; then
    echo "Installing $TV_IMAGE ..." >&2
    "$SDKMANAGER" "$TV_IMAGE" < <(yes) >&2
  fi
}

ensure_tv_avd() {
  ensure_tv_image
  if ! "$EMULATOR_BIN" -list-avds 2>/dev/null | grep -qx "$AVD_NAME"; then
    echo "Creating AVD $AVD_NAME ..." >&2
    echo no | "$AVDMANAGER" create avd \
      -n "$AVD_NAME" \
      -k "$TV_IMAGE" \
      -d "tv_1080p" \
      --force >&2
  fi
}

find_tv_emulator() {
  local candidate name
  while read -r candidate; do
    name="$("$ADB_BIN" -s "$candidate" emu avd name 2>/dev/null | tr -d '\r' | head -n 1)"
    if [[ "$name" == "$AVD_NAME" ]]; then
      echo "$candidate"
      return 0
    fi
  done < <("$ADB_BIN" devices | awk '/^emulator-.*[[:space:]]device$/{print $1}')
  return 0
}

wait_for_emulator() {
  local serial=""
  for _ in $(seq 1 120); do
    serial="$(find_tv_emulator)"
    if [[ -n "$serial" ]]; then
      local boot
      boot="$("$ADB_BIN" -s "$serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
      if [[ "$boot" == "1" ]]; then
        echo "$serial"
        return 0
      fi
    fi
    sleep 2
  done
  echo "Timed out waiting for TV emulator (see /tmp/prn-hub-tv-emulator.log)" >&2
  return 1
}

cmd_emulator() {
  ensure_tv_avd
  "$ADB_BIN" start-server >/dev/null
  if [[ -n "$(find_tv_emulator)" ]]; then
    wait_for_emulator
    return 0
  fi
  echo "Starting $AVD_NAME ..." >&2
  # Cold boot avoids flaky offline states after a broken default_boot snapshot.
  # nohup/disown keep the emulator alive after the helper script exits.
  nohup "$EMULATOR_BIN" -avd "$AVD_NAME" -no-snapshot-load -gpu host -no-audio \
    -netdelay none -netspeed full >/tmp/prn-hub-tv-emulator.log 2>&1 &
  disown || true
  wait_for_emulator
}

cmd_run_tv() {
  local serial
  serial="$(cmd_emulator)"
  echo "TV emulator: $serial"
  flutter run -d "$serial" --dart-define=TV_MODE=true "$@"
}

cmd_drive() {
  local device="${1:-}"
  if [[ "$device" == -* ]]; then device=""; fi
  if [[ -n "$device" ]]; then shift; fi
  if [[ -z "$device" ]]; then
    device="$(find_tv_emulator)"
  fi
  if [[ -z "$device" ]]; then
    device="$(cmd_emulator)"
  fi
  flutter drive --profile \
    -d "$device" \
    --driver=test_driver/integration_test.dart \
    --target=integration_test/tv_player_remote_test.dart \
    "$@"
}

main() {
  local cmd="${1:-help}"
  shift || true
  case "$cmd" in
    test) cmd_test "$@" ;;
    desktop) cmd_desktop "$@" ;;
    phone) cmd_phone "$@" ;;
    emulator) cmd_emulator "$@" ;;
    run-tv) cmd_run_tv "$@" ;;
    drive) cmd_drive "$@" ;;
    help|-h|--help) usage ;;
    *) usage; exit 1 ;;
  esac
}

main "$@"
