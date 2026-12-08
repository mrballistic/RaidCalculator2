"""List the editable version's screenshot sets per locale: display type, count and image sizes.

    uv run -q --with pyjwt[crypto] --with requests python3 scripts/asc_screenshot_sets.py [locale ...]

Read-only. Key handling as in scripts/asc_listing.py.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_listing import EDITABLE, Asc, BUNDLE_ID, load_env, token  # noqa: E402

asc = Asc(token(load_env()))
app_id = asc.call("GET", "/apps", params={"filter[bundleId]": BUNDLE_ID})["data"][0]["id"]
versions = asc.call("GET", f"/apps/{app_id}/appStoreVersions", params={"limit": 10})["data"]
version = next(v for v in versions if v["attributes"].get("appVersionState") in EDITABLE)
for loc in asc.call("GET", f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations",
                    params={"limit": 50})["data"]:
    locale = loc["attributes"]["locale"]
    if sys.argv[1:] and locale not in sys.argv[1:]:
        continue
    for s in asc.call("GET", f"/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets",
                      params={"limit": 50})["data"]:
        shots = asc.call("GET", f"/appScreenshotSets/{s['id']}/appScreenshots", params={"limit": 20})["data"]
        sizes = [f"{a['attributes']['imageAsset']['width']}x{a['attributes']['imageAsset']['height']}"
                 for a in shots if a["attributes"].get("imageAsset")]
        print(f"{locale:8} {s['attributes']['screenshotDisplayType']:24} {len(shots)}  {' '.join(sizes)}")
