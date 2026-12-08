"""Replace the editable version's App Store screenshots with a composed set, per locale.

    R="uv run -q --with pyjwt[crypto] --with requests python3 scripts/asc_screenshots.py"
    $R marketing/screenshots/2.0/store                   # show what would change, every locale
    $R marketing/screenshots/2.0/store --only de --go    # one language first
    $R marketing/screenshots/2.0/store --go

The folder holds one directory per language (en, es, fr-style names as compose.py writes them),
each with a directory per device size. For every App Store locale of the editable version, each
display type below has its screenshots deleted and the composed ones uploaded in file-name order.
Display types not listed (iPhone Duo) are left alone unless named with --slot:

    $R marketing/screenshots/2.0/store --slot APP_IPHONE_DUO=duo-outer-1398x2034 --only ja --go
    $R marketing/screenshots/2.0/store --slot APP_IPHONE_DUO=duo-outer-1398x2034+duo-inner-2853x2007 --go

(the translated listings show the closed Duo in portrait; English shows both displays in
landscape, which is a set composed by hand from two folders). Only prints unless --go is given; nothing
here submits the app for review. Key handling as in scripts/asc_listing.py.
"""
import argparse
import hashlib
import os
import sys
import time

import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_listing import EDITABLE, Asc, BUNDLE_ID, load_env, token  # noqa: E402

# Display type -> the composed folder that fills it. 6.9" and 13" are the sizes Apple requires;
# 6.1" is filled too because the version already carries a set there, which would otherwise keep
# showing the old look on those phones.
SLOTS = {
    "APP_IPHONE_67": "iphone-1320x2868",
    "APP_IPHONE_61": "iphone-1179x2556",
    "APP_IPAD_PRO_3GEN_129": "ipad-2064x2752",
}
# Composed language folder -> the App Store locales it serves.
LOCALES = {
    "en": ["en-US"], "es": ["es-ES", "es-MX"], "fr": ["fr-FR"], "de": ["de-DE"], "it": ["it"],
    "ja": ["ja"], "ko": ["ko"], "pt-BR": ["pt-BR"], "ru": ["ru"], "zh-Hans": ["zh-Hans"],
    "zh-Hant": ["zh-Hant"],
}


def upload(asc: Asc, set_id: str, path: str) -> None:
    with open(path, "rb") as f:
        data = f.read()
    shot = asc.call("POST", "/appScreenshots", json={"data": {
        "type": "appScreenshots",
        "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
        "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}}}})["data"]
    for op in shot["attributes"]["uploadOperations"]:
        headers = {h["name"]: h["value"] for h in op["requestHeaders"]}
        part = data[op["offset"]:op["offset"] + op["length"]]
        r = requests.request(op["method"], op["url"], headers=headers, data=part, timeout=120)
        if r.status_code >= 400:
            sys.exit(f"error: upload of {path} -> {r.status_code}: {r.text[:300]}")
    asc.call("PATCH", f"/appScreenshots/{shot['id']}", json={"data": {
        "type": "appScreenshots", "id": shot["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})


def wait_processed(asc: Asc, set_id: str, expected: int) -> str:
    """Apple checks each image after upload; a wrong size fails here, not at upload."""
    for _ in range(40):
        shots = asc.call("GET", f"/appScreenshotSets/{set_id}/appScreenshots", params={"limit": 20})["data"]
        states = [(s["attributes"].get("assetDeliveryState") or {}).get("state") for s in shots]
        if len(shots) == expected and all(s == "COMPLETE" for s in states):
            return "ok"
        if any(s == "FAILED" for s in states):
            errors = [(s["attributes"].get("assetDeliveryState") or {}).get("errors") for s in shots]
            return f"FAILED {errors}"
        time.sleep(3)
    return f"still processing ({states})"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("folder")
    ap.add_argument("--only", action="append", help="a language folder to do (repeatable); default all")
    ap.add_argument("--slot", action="append", metavar="TYPE=FOLDER",
                    help="do these display types instead of the usual three (repeatable), "
                         "e.g. APP_IPHONE_DUO=duo-outer-1398x2034")
    ap.add_argument("--go", action="store_true", help="do it (default: only show)")
    args = ap.parse_args()
    slots = dict(s.split("=", 1) for s in args.slot) if args.slot else SLOTS

    asc = Asc(token(load_env()))
    app_id = asc.call("GET", "/apps", params={"filter[bundleId]": BUNDLE_ID})["data"][0]["id"]
    versions = asc.call("GET", f"/apps/{app_id}/appStoreVersions", params={"limit": 10})["data"]
    version = next((v for v in versions if v["attributes"].get("appVersionState") in EDITABLE), None)
    if not version:
        sys.exit("error: no editable version")
    print(f"version {version['attributes']['versionString']} ({version['attributes']['appVersionState']})")
    locs = {l["attributes"]["locale"]: l for l in asc.call(
        "GET", f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations", params={"limit": 50})["data"]}

    failed = False
    for lang, locales in LOCALES.items():
        if args.only and lang not in args.only:
            continue
        for locale in locales:
            if locale not in locs:
                print(f"{locale}: not a locale of this version, skipped")
                continue
            sets = {s["attributes"]["screenshotDisplayType"]: s for s in asc.call(
                "GET", f"/appStoreVersionLocalizations/{locs[locale]['id']}/appScreenshotSets",
                params={"limit": 50, "include": "appScreenshots"})["data"]}
            for slot, device in slots.items():
                # FOLDER may be several joined with "+": their images, in that order, fill the slot.
                files = []
                for part in device.split("+"):
                    folder = os.path.join(args.folder, lang, part)
                    if os.path.isdir(folder):
                        files += [os.path.join(part, f) for f in sorted(os.listdir(folder)) if f.endswith(".png")]
                folder = os.path.join(args.folder, lang)
                if not files:
                    print(f"{locale:8} {slot}: no images in {folder}/{device}, left alone")
                    continue
                current = sets.get(slot)
                old = current["relationships"]["appScreenshots"]["data"] if current else []
                verb = "replace" if args.go else "would replace"
                print(f"{locale:8} {slot}: {verb} {len(old)} with {len(files)} from {lang}/{device}", end="", flush=True)
                if not args.go:
                    print()
                    continue
                if not current:
                    current = asc.call("POST", "/appScreenshotSets", json={"data": {
                        "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": slot},
                        "relationships": {"appStoreVersionLocalization": {"data": {
                            "type": "appStoreVersionLocalizations", "id": locs[locale]["id"]}}}}})["data"]
                for shot in old:
                    asc.call("DELETE", f"/appScreenshots/{shot['id']}")
                for name in files:
                    upload(asc, current["id"], os.path.join(folder, name))
                result = wait_processed(asc, current["id"], len(files))
                failed = failed or result != "ok"
                print(f": {result}")
    if failed:
        sys.exit("error: some sets did not finish; see above")


if __name__ == "__main__":
    main()
