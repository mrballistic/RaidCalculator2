"""Print the editable version's listing text and the TestFlight groups. Read-only.

    uv run -q --with 'pyjwt[crypto]' --with requests python3 scripts/asc_read.py
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_listing import Asc, BUNDLE_ID, load_env, token  # noqa: E402

asc = Asc(token(load_env()))
app_id = asc.call("GET", "/apps", params={"filter[bundleId]": BUNDLE_ID})["data"][0]["id"]
versions = asc.call("GET", f"/apps/{app_id}/appStoreVersions", params={"limit": 3})["data"]
for v in versions[:2]:
    a = v["attributes"]
    print(f"== version {a['versionString']} {a.get('appVersionState')}")
    locs = asc.call("GET", f"/appStoreVersions/{v['id']}/appStoreVersionLocalizations", params={"limit": 50})["data"]
    for l in sorted(locs, key=lambda l: l["attributes"]["locale"]):
        la = l["attributes"]
        print(f"-- {la['locale']}")
        print(f"   keywords ({len(la.get('keywords') or '')}): {la.get('keywords')}")
        print(f"   promo: {la.get('promotionalText')}")
        print(f"   whatsNew: {json.dumps(la.get('whatsNew'), ensure_ascii=False)}")
        if la["locale"] == "en-US":
            print(f"   description: {json.dumps(la.get('description'), ensure_ascii=False)}")
    build = asc.call("GET", f"/appStoreVersions/{v['id']}/build")["data"]
    print(f"   attached build: {build['attributes']['version'] if build else None}")
groups = asc.call("GET", "/betaGroups", params={"filter[app]": app_id, "limit": 50})["data"]
for g in groups:
    ga = g["attributes"]
    n = asc.call("GET", f"/betaGroups/{g['id']}/betaTesters", params={"limit": 200})["data"]
    print(f"group {ga['name']!r} internal={ga['isInternalGroup']} allBuilds={ga.get('hasAccessToAllBuilds')} testers={len(n)} publicLink={ga.get('publicLinkEnabled')}")
