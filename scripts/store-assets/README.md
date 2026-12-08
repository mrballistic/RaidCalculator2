# Store assets

`compose.py` turns raw simulator captures into composed App Store screenshots: one headline and the device on a flat orange or indigo background, rendered natively at the exact Apple size, saved as PNG with no alpha channel.

## Requirements

- macOS (uses SF Pro Display from `/System/Library/Fonts/SFNS.ttf`).
- Python 3 with Pillow, in a throwaway venv:

  ```bash
  python3 -m venv /tmp/raid-assets/venv
  /tmp/raid-assets/venv/bin/pip install pillow
  ```

## Sizes

iPhone: 1320 × 2868 (Pro Max, the capture size), plus the 1206 × 2622 and 1179 × 2556 sizes App Store Connect asks for, laid out natively from the Pro Max raws. iPad 13″: 2064 × 2752. iPhone Duo: inner 2007 × 2853 and 2853 × 2007, outer 1398 × 2034 and 2034 × 1398. Header and search images: 3840 × 1646, 5244 × 2950, 3840 × 2560 and 1920 × 1280.

## Folders

```
marketing/screenshots/1.7.0/
  raw/<set>/<NN-scene>-light.png   uncomposed captures, both modes for every
  raw/<set>/<NN-scene>-dark.png    scene, native size, status bar overridden
  store/<set>/<NN-name>.png        composed App Store images
  store/header/header-<WxH>.png    header / search images
  store/contact-<set>.png          one contact sheet per set
```

`<set>` is the device and size, e.g. `iphone-1320x2868`, `ipad-2064x2752`, `duo-inner-2853x2007`, `duo-outer-1398x2034`. Raws are kept for the website as well as the store, so they are never overwritten or deleted: a re-capture is saved as `-v2`, `-v3`, and `compose.py` uses the newest version.

## Usage

```bash
# everything: all sets, header images, contact sheets
/tmp/raid-assets/venv/bin/python scripts/store-assets/compose.py --headers --contact

# shots whose set or file name contains a string
/tmp/raid-assets/venv/bin/python scripts/store-assets/compose.py --only iphone --contact

# ad hoc
/tmp/raid-assets/venv/bin/python scripts/store-assets/compose.py \
  --raw raw.png --out out.png --size 1320x2868 \
  --bg orange --device iphone --headline "See what your next drive adds"
```

Header and search images are placed inside Apple’s template “Art Safe Area”, held as named constants at the top of the header section of `compose.py` (`SAFE_HEADER_21x9`, `SAFE_UNIVERSAL_16x9`, `SAFE_SEARCH_3x2`, mapped by size in `SAFE_RECTS`). Change those if Apple updates the templates. `--debug-safe` (with `--headers`) also writes overlays of the safe rectangle and a crude phone-preview crop to `/tmp/raid-assets/debug`:

```bash
/tmp/raid-assets/venv/bin/python scripts/store-assets/compose.py --headers --debug-safe
```

Visual rules: backgrounds are orange `#FF9500` or indigo `#5856D6`, headlines are near-black on orange and white on indigo, set in SF Pro Display Bold, with a flat 20% long shadow behind the device.

Backgrounds: `orange` (near-black text) and `indigo` (white text); the script asserts both pairs pass 4.5:1. Devices: `iphone`, `ipad`, `duo-outer`, `duo-inner`. Portrait canvases put the headline on top; landscape canvases put it on the left.

The script refuses headlines with em dashes, straight quotes, or a misspelled “iPhone”/“iPad”. Check the rest of the copy rules (trademarks, true claims) by eye.

Verify every output:

```bash
sips -g pixelWidth -g pixelHeight -g hasAlpha marketing/screenshots/1.7.0/store/*/*.png
```

## Capturing

Use the iPhone 17 Pro Max simulator (1320 × 2868 natively). Override the status bar first:

```bash
xcrun simctl status_bar <udid> override --time 9:41 --batteryState discharging --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl ui <udid> appearance light   # or dark
```

Drive the app with launch arguments (see `launchApp` / `launchNAS` in the UI tests). A saved current setup can be seeded through the legacy key, for example:

```bash
hex() { printf '%s' "$1" | xxd -p | tr -d '\n'; }
xcrun simctl launch <udid> <bundle-id> -selectedTab nas -nas.system synology -nas.bayCount 4 \
  -synology.bays "<$(hex '[8,4,8,8]')>" -synology.currentBays "<$(hex '[4,4,8,8]')>" \
  -nas.settings "" -nas.currentSetup "" -nas.hasSavedCurrent YES -unit TB
```

States that need a scroll or a tap need a temporary UI test that saves `XCUIScreen.main.screenshot()`; delete it afterwards. Clear the status bar override (`xcrun simctl status_bar <udid> clear`) when done.

## iPhone Duo

The pose and rotation can't be scripted, so set them by hand, then run one pose at a time:

```bash
scripts/store-assets/capture_duo.sh inner-landscape   # open, Device > Rotate Left
scripts/store-assets/capture_duo.sh inner-portrait    # open, portrait
scripts/store-assets/capture_duo.sh outer-portrait    # closed, portrait
scripts/store-assets/capture_duo.sh outer-landscape   # closed, rotated (if Device Hub allows)
```

The script checks the capture size matches the pose and that the display is lit, sets the status bar, captures each scene in light and dark into `raw/duo-…/`, composes that set, and writes its contact sheet. It uses the “RAID Duo” simulator unless `DUO_UDID` is set.

## Localized sets (1.7.1)

`capture_localized.sh iphone|ipad <lang>…` captures the iPhone and iPad sets with the app running in each language (es, fr, it, ja, de, zh-Hant, zh-Hans, ko, pt-BR), then composes them with `compose.py --lang <lang>`:

- The scenes come from the `StoreScreenshots` UI test, which is skipped unless `STORE_SHOTS_DIR` is set.
- The script also sets the Simulator's own language, so the iPad status bar's date matches, and resets it to English at the end.
- Raws go to `marketing/screenshots/1.7.1/raw/<lang>/`, and composed images to `marketing/screenshots/1.7.1/store/<lang>/`.
- Headlines are in `HEADLINES` in `compose.py`. Chinese and Japanese mark their allowed line breaks with `|`, between phrases.
- The headline faces are Hiragino Sans W7 (ja), PingFang TC/SC Semibold (zh) and Apple SD Gothic Neo Bold (ko).
- English and every Duo set stay as in 1.7.0.

## 2.0: the Datasheet look, every language

From 2.0 the sets live under `marketing/screenshots/2.0/`, English included (`raw/en`, `store/en`), and wear the app’s new look:

- Backgrounds are the Datasheet paper `#F7F3EA` (ink type) and accent `#C22500` (paper type), alternating where orange and indigo did. Headers are on paper.
- Headlines are Archivo ExtraBold, the app’s bundled face. Russian stays in SF Pro (Archivo has no Cyrillic), Japanese and Korean keep their faces, and Chinese uses Heiti TC Medium and Hiragino Sans GB W6 when the static PingFang asset is missing: macOS 27 ships PingFang only in a variable format Pillow cannot read.
- Same scenes and headlines as 1.7.1.

```bash
python3 -m venv /tmp/raid-store/venv && /tmp/raid-store/venv/bin/pip install pillow
scripts/store-assets/capture_localized.sh iphone en          # dry-run one language first
scripts/store-assets/capture_localized.sh iphone es fr it ja de zh-Hant zh-Hans ko pt-BR ru
scripts/store-assets/capture_localized.sh ipad en es fr it ja de zh-Hant zh-Hans ko pt-BR ru
for l in en es fr it ja de zh-Hant zh-Hans ko pt-BR ru; do
  /tmp/raid-store/venv/bin/python scripts/store-assets/compose.py --version 2.0 --lang $l --only header --headers --contact
done
```

`VERSION` (default 2.0) and `WORK` (default `/tmp/raid-store`) are read from the environment, and the Simulators are found by name (“iPhone 17 Pro Max”, “iPad Pro 13-inch (M5)”). A run takes four to eight minutes per language. Look at every raw afterwards: the first capture after a Simulator reboot once caught the app mid-launch, which is why the test now waits three seconds. The Duo's closed display (`duo-outer-1398x2034`) is captured for 2.0 in every language with `L10N=<lang> scripts/store-assets/capture_duo.sh outer-portrait`: a new “RAID Duo” Simulator starts closed, so that pose needs no hand. The open display and the landscape poses still have to be set by hand first.
