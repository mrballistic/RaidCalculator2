#!/usr/bin/env python3
"""Read-only: what App Store Connect holds for the editable version, as a pre-submission check.

    uv run -q --with 'pyjwt[crypto]' --with requests python3 scripts/asc_readiness.py

Prints the version's state and release type, the attached build, the App Review details, and
per locale which listing fields are empty and how many images each slot holds. Changes nothing.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_listing import EDITABLE, Asc, BUNDLE_ID, load_env, token  # noqa: E402

FIELDS = ("description", "keywords", "whatsNew", "promotionalText", "supportUrl", "marketingUrl")
PLACEMENTS = ("PRODUCT_PAGE_HEADER_ASSET", "APP_STORE_SEARCH_RESULTS_ASSET")


def main() -> None:
    asc = Asc(token(load_env()))
    app = asc.call("GET", "/apps", params={"filter[bundleId]": BUNDLE_ID})["data"][0]
    versions = asc.call("GET", f"/apps/{app['id']}/appStoreVersions", params={"limit": 10})["data"]
    for v in versions[:4]:
        a = v["attributes"]
        print(f"version {a['versionString']:6} {a.get('appVersionState')}  release: {a.get('releaseType')}"
              f"  earliest: {a.get('earliestReleaseDate')}  copyright: {a.get('copyright')}")
    version = next((v for v in versions if v["attributes"].get("appVersionState") in EDITABLE), None)
    if not version:
        sys.exit("no editable version")
    vid = version["id"]

    r = asc.s.get(f"https://api.appstoreconnect.apple.com/v1/appStoreVersions/{vid}/build", timeout=60)
    build = r.json().get("data") if r.ok else None
    if build:
        b = build["attributes"]
        print(f"build {b['version']}: {b['processingState']}, expired {b['expired']}, "
              f"encryption exempt: {b.get('usesNonExemptEncryption') is False}")
    else:
        print("build: NONE ATTACHED")

    r = asc.s.get(f"https://api.appstoreconnect.apple.com/v1/appStoreVersions/{vid}/appStoreReviewDetail", timeout=60)
    detail = (r.json().get("data") or {}).get("attributes") if r.ok else None
    if detail:
        print("review detail:", ", ".join(
            f"{k}: {'set' if detail.get(k) else 'EMPTY'}" for k in
            ("contactFirstName", "contactLastName", "contactPhone", "contactEmail", "notes")),
            f", demo account required: {detail.get('demoAccountRequired')}")
    else:
        print("review detail: NONE")

    r = asc.s.get(f"https://api.appstoreconnect.apple.com/v1/appStoreVersions/{vid}/appStoreVersionPhasedRelease", timeout=60)
    print("phased release:", (r.json().get("data") or {}).get("attributes", {}).get("phasedReleaseState") if r.ok else "none")

    infos = asc.call("GET", f"/apps/{app['id']}/appInfos", params={"limit": 5})["data"]
    for info in infos:
        ia = info["attributes"]
        print(f"app info: {ia.get('state') or ia.get('appStoreState')}, age rating: {ia.get('appStoreAgeRating')}")

    locs = asc.call("GET", f"/appStoreVersions/{vid}/appStoreVersionLocalizations", params={"limit": 50})["data"]
    for loc in sorted(locs, key=lambda l: l["attributes"]["locale"]):
        a = loc["attributes"]
        empty = [f for f in FIELDS if not a.get(f)]
        sets = asc.call("GET", f"/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets",
                        params={"limit": 50, "include": "appScreenshots"})["data"]
        shots = ", ".join(f"{s['attributes']['screenshotDisplayType'].replace('APP_', '')}={len(s['relationships']['appScreenshots']['data'])}"
                          for s in sorted(sets, key=lambda s: s["attributes"]["screenshotDisplayType"]))
        placed = []
        for kind in PLACEMENTS:
            n = len(asc.call("GET", f"/appStoreVersionLocalizations/{loc['id']}/placements",
                             params={"filter[placementType]": kind, "limit": 5})["data"])
            placed.append(f"{'header' if 'HEADER' in kind else 'search'}={n}")
        print(f"{a['locale']:8} empty: {', '.join(empty) or 'none':28} {shots}  {' '.join(placed)}")


if __name__ == "__main__":
    main()
