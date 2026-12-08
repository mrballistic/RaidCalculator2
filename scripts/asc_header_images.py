#!/usr/bin/env python3
"""Put the product page header and the search results image on every locale of the editable version.

    R="uv run -q --with pyjwt[crypto] --with requests python3 scripts/asc_header_images.py"
    $R marketing/screenshots/2.0/store            # show what would change
    $R marketing/screenshots/2.0/store --only ja --go
    $R marketing/screenshots/2.0/store --go

Uses the asset library (App Store Connect API 4.5): an image is uploaded to the app's library
once per language, then placed on each of that language's locales. A locale holds one image per
placement, so an existing placement of the same kind is removed first. Sizes come from
GET /v1/appAssetLibraryRefData: the header is 3840 x 1646; the search image is 3:2, here 3840 x 2560.
"""
import argparse
import os
import sys
import time

import requests

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_listing import EDITABLE, Asc, BUNDLE_ID, load_env, token  # noqa: E402
from asc_screenshots import LOCALES  # noqa: E402

# Placement type -> the file in <folder>/<lang>/header/ that fills it.
PLACEMENTS = {
    "PRODUCT_PAGE_HEADER_ASSET": "header-3840x1646.png",
    "APP_STORE_SEARCH_RESULTS_ASSET": "header-3840x2560.png",
}
GROUP = "DEFAULT_PROFILE"


def upload(asc: Asc, library_id: str, path: str, name: str) -> str:
    """Reserve, send and commit one image; wait until it can be placed. Returns its id."""
    image = asc.call("POST", "/appAssetLibraryImages", json={"data": {
        "type": "appAssetLibraryImages",
        "attributes": {"fileName": os.path.basename(path), "fileSize": os.path.getsize(path),
                       "category": "CREATIVE_ASSETS", "referenceName": name},
        "relationships": {"assetLibrary": {"data": {"type": "appAssetLibraries", "id": library_id}}}}})["data"]
    with open(path, "rb") as f:
        data = f.read()
    for op in image["attributes"]["uploadOperations"]:
        r = requests.request(op["method"], op["url"], data=data[op["offset"]:op["offset"] + op["length"]],
                             headers={h["name"]: h["value"] for h in op["requestHeaders"]}, timeout=300)
        if r.status_code >= 400:
            sys.exit(f"error: upload of {path} -> {r.status_code}: {r.text[:300]}")
    asc.call("PATCH", f"/appAssetLibraryImages/{image['id']}", json={"data": {
        "type": "appAssetLibraryImages", "id": image["id"], "attributes": {"uploaded": True}}})
    for _ in range(100):
        a = asc.call("GET", f"/appAssetLibraryImages/{image['id']}")["data"]["attributes"]
        if a["state"] == "PREPARE_FOR_SUBMISSION":
            return image["id"]
        if a["state"] == "FAILED":
            sys.exit(f"error: {path} failed processing: {a.get('stateDetails')}")
        time.sleep(3)
    sys.exit(f"error: {path} still {a['state']} after 5 minutes")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("folder")
    ap.add_argument("--only", action="append", help="a language folder to do (repeatable); default all")
    ap.add_argument("--go", action="store_true", help="do it (default: only show)")
    args = ap.parse_args()

    asc = Asc(token(load_env()))
    app_id = asc.call("GET", "/apps", params={"filter[bundleId]": BUNDLE_ID})["data"][0]["id"]
    versions = asc.call("GET", f"/apps/{app_id}/appStoreVersions", params={"limit": 10})["data"]
    version = next((v for v in versions if v["attributes"].get("appVersionState") in EDITABLE), None)
    if not version:
        sys.exit("error: no editable version")
    vs = version["attributes"]["versionString"]
    print(f"version {vs} ({version['attributes']['appVersionState']})")
    locs = {l["attributes"]["locale"]: l for l in asc.call(
        "GET", f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations", params={"limit": 50})["data"]}
    library_id = asc.call("GET", f"/apps/{app_id}/assetLibrary")["data"]["id"]

    for lang, locales in LOCALES.items():
        if args.only and lang not in args.only:
            continue
        for kind, file_name in PLACEMENTS.items():
            path = os.path.join(args.folder, lang, "header", file_name)
            if not os.path.exists(path):
                print(f"{lang:8} {kind}: no {path}, left alone")
                continue
            image_id = None
            for locale in locales:
                if locale not in locs:
                    print(f"{locale}: not a locale of this version, skipped")
                    continue
                old = asc.call("GET", f"/appStoreVersionLocalizations/{locs[locale]['id']}/placements",
                               params={"filter[placementType]": kind, "limit": 50})["data"]
                verb = "replace" if args.go else "would replace"
                print(f"{locale:8} {kind}: {verb} {len(old)} with {lang}/header/{file_name}", end="", flush=True)
                if not args.go:
                    print()
                    continue
                # Upload before removing anything, so a failed upload leaves the locale as it was.
                image_id = image_id or upload(asc, library_id, path, f"{vs} {kind.split('_ASSET')[0].lower()} {lang}")
                for placement in old:
                    asc.call("DELETE", f"/appAssetLibraryPlacements/{placement['id']}")
                placed = asc.call("POST", "/appAssetLibraryPlacements", json={"data": {
                    "type": "appAssetLibraryPlacements",
                    "attributes": {"placementType": kind, "placementGroup": GROUP},
                    "relationships": {
                        "image": {"data": {"type": "appAssetLibraryImages", "id": image_id}},
                        "appStoreVersionLocalization": {"data": {
                            "type": "appStoreVersionLocalizations", "id": locs[locale]["id"]}}}}})["data"]
                print(f": {placed['attributes'].get('state', 'placed')}")


if __name__ == "__main__":
    main()
