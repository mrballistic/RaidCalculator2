#!/bin/bash
# iPhone Duo App Store captures, one pose at a time.
#
#   scripts/store-assets/capture_duo.sh outer-portrait|outer-landscape|inner-portrait|inner-landscape
#
# Neither simctl nor XCUITest can set the Duo's pose or rotate it, so set
# them by hand first (pose in Xcode's Device Hub, rotation with
# Device > Rotate Left in Simulator). This script then checks the pose by the
# capture's size and that the display isn't dark, overrides the status bar,
# launches the app into each scene in light and dark, captures, and composes.
#
# Raws go to marketing/screenshots/$VERSION/raw/<lang>/duo-<display>-<WxH>/NN-scene-<mode>.png
# and are never overwritten (a re-run adds -v2, -v3...). Composed images go to
# marketing/screenshots/$VERSION/store/<lang>/<same set>/, plus a contact sheet.
#
# Env: VERSION (default 2.0: the Datasheet look),
# DUO_UDID (default: the newest Simulator named "RAID Duo"),
# PY (default: /tmp/raid-store/venv/bin/python),
# L10N=<lang> (en es fr it ja de zh-Hant zh-Hans ko pt-BR ru; default en). Only the
# app runs in <lang>; the Simulator's own language is left alone so the pose
# survives, which is why every language can be captured without re-posing.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
VERSION="${VERSION:-2.0}"
LANG_CODE="${L10N:-en}"
# The newest Simulator with this name, so the script survives a recreated device.
U="${DUO_UDID:-$(xcrun simctl list devices available | sed -n 's/^ *RAID Duo (\([0-9A-F-]*\)).*/\1/p' | tail -1)}"
[ -n "$U" ] || { echo "no Simulator named RAID Duo: xcrun simctl create 'RAID Duo' 'iPhone Duo', or set DUO_UDID" >&2; exit 1; }
PY="${PY:-/tmp/raid-store/venv/bin/python}"
BUNDLE=53Q4825KDF
TMP="$(mktemp -d /tmp/raid-duo.XXXXXX)"

case "${1:-}" in
  outer-portrait)  display_w=1398; W=1398; H=2034 ;;
  outer-landscape) display_w=1398; W=2034; H=1398 ;;
  inner-portrait)  display_w=2007; W=2007; H=2853 ;;
  inner-landscape) display_w=2007; W=2853; H=2007 ;;
  *) echo "usage: $0 outer-portrait|outer-landscape|inner-portrait|inner-landscape" >&2; exit 2 ;;
esac
SET="duo-${1%%-*}-${W}x${H}"
RAW="$REPO/marketing/screenshots/$VERSION/raw/$LANG_CODE/$SET"
COMPOSE=(--version "$VERSION" --lang "$LANG_CODE")

[ -x "$PY" ] || { echo "Pillow venv missing: python3 -m venv /tmp/raid-store/venv && /tmp/raid-store/venv/bin/pip install pillow" >&2; exit 1; }
xcrun simctl list devices | grep -q "$U) (Booted)" || { echo "Device $U is not booted. Boot RAID Duo in Simulator first." >&2; exit 1; }
xcrun simctl get_app_container "$U" "$BUNDLE" >/dev/null 2>&1 || {
  echo "RAID Calculator is not installed on $U. Build and install it, e.g.:" >&2
  echo "  xcodebuild -project \"$REPO/RAID Calculator.xcodeproj\" -scheme \"RAID Calc\" -destination id=$U -derivedDataPath /tmp/raid-store/dd build" >&2
  echo "  xcrun simctl install $U \"/tmp/raid-store/dd/Build/Products/Debug-iphonesimulator/RAID Calc.app\"" >&2
  exit 1; }

# The display to capture, found by its native width (outer 1398, inner 2007).
DISPLAY_ID=$(xcrun simctl io "$U" enumerate | awk -v w="$display_w" '/UUID:/{u=$2} $0 ~ "Default width: " w "$" {print u; exit}')
[ -n "$DISPLAY_ID" ] || { echo "No display $display_w px wide on $U; is this an iPhone Duo?" >&2; exit 1; }

shoot() { xcrun simctl io "$U" screenshot --display="$DISPLAY_ID" "$1" >/dev/null 2>&1; }

# check <png>: exact size for this pose, and not a dark (unlit) display.
check() {
  "$PY" - "$1" "$W" "$H" <<'EOF'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
w, h = int(sys.argv[2]), int(sys.argv[3])
if im.size != (w, h):
    sys.exit(f"capture is {im.size[0]}x{im.size[1]}, expected {w}x{h}: check the pose and rotation")
if im.resize((16, 16)).convert("L").getextrema()[1] < 8:
    sys.exit("the display is dark: the pose is wrong for this display (open the Duo for inner, close it for outer)")
EOF
}

ORIG_APPEARANCE=$(xcrun simctl ui "$U" appearance 2>/dev/null || echo light)
cleanup() {
  xcrun simctl status_bar "$U" clear >/dev/null 2>&1 || true
  case "$ORIG_APPEARANCE" in light|dark) xcrun simctl ui "$U" appearance "$ORIG_APPEARANCE" >/dev/null 2>&1 || true ;; esac
  rm -rf "$TMP"
}
trap cleanup EXIT

# Pose check before touching anything else.
xcrun simctl launch "$U" "$BUNDLE" >/dev/null
sleep 3
shoot "$TMP/probe.png"
check "$TMP/probe.png"

xcrun simctl status_bar "$U" override --time 9:41 --batteryState discharging --batteryLevel 100 --cellularBars 4 --wifiBars 3

hex() { printf '%s' "$1" | xxd -p | tr -d '\n'; }
case "$LANG_CODE" in
  en) LOC=en_US ;; es) LOC=es_ES ;; fr) LOC=fr_FR ;; it) LOC=it_IT ;; ja) LOC=ja_JP ;; de) LOC=de_DE ;;
  zh-Hant) LOC=zh_TW ;; zh-Hans) LOC=zh_CN ;; ko) LOC=ko_KR ;; pt-BR) LOC=pt_BR ;; ru) LOC=ru_RU ;;
  *) echo "unsupported L10N: $LANG_CODE" >&2; exit 2 ;;
esac
COMMON=(-unit TB -AppleLanguages "($LANG_CODE)" -AppleLocale "$LOC")
NAS=(-selectedTab nas -nas.system synology -nas.bayCount 4 -nas.settings "" -nas.currentSetup "")

# keep <src> <dest base>: copy without ever overwriting an existing raw.
keep() {
  local dest="$2.png" n=2
  while [ -e "$dest" ]; do dest="$2-v$n.png"; n=$((n + 1)); done
  mkdir -p "$(dirname "$dest")"; cp "$1" "$dest"; echo "  $dest"
}

echo "Capturing $SET on display $DISPLAY_ID"
for mode in light dark; do
  xcrun simctl ui "$U" appearance "$mode"
  for scene in 01-usable-space 02-rebuild-caution; do
    xcrun simctl terminate "$U" "$BUNDLE" >/dev/null 2>&1 || true
    case "$scene" in
      01-usable-space)
        xcrun simctl launch "$U" "$BUNDLE" "${NAS[@]}" -synology.bays "<$(hex '[4,4,8,8]')>" \
          -synology.currentBays "" -nas.hasSavedCurrent NO "${COMMON[@]}" >/dev/null ;;
      02-rebuild-caution)
        xcrun simctl launch "$U" "$BUNDLE" -selectedTab raid -selectedLevel "R 5" -driveCount 8 \
          -driveSize 20 -groups 1 "${COMMON[@]}" >/dev/null ;;
    esac
    sleep 4
    shoot "$TMP/$scene-$mode.png"
    check "$TMP/$scene-$mode.png"
    keep "$TMP/$scene-$mode.png" "$RAW/$scene-$mode"
  done
done

"$PY" "$HERE/compose.py" ${COMPOSE[@]+"${COMPOSE[@]}"} --only "$SET" --contact
echo "Done. Check the contact sheet above before moving on to the next pose."
