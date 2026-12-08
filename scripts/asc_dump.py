"""Write the editable version's whole listing (every locale) to a JSON file. Read-only.

    uv run -q --with 'pyjwt[crypto]' --with requests python3 scripts/asc_dump.py out.json
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_listing import EDITABLE, Asc, BUNDLE_ID, load_env, token  # noqa: E402
from asc_release import editable_version, state  # noqa: E402

asc = Asc(token(load_env()))
app_id = asc.call("GET", "/apps", params={"filter[bundleId]": BUNDLE_ID})["data"][0]["id"]
version = editable_version(asc, app_id)
info = next(i for i in asc.call("GET", f"/apps/{app_id}/appInfos")["data"] if state(i) in EDITABLE)
out = {}
for l in asc.call("GET", f"/appInfos/{info['id']}/appInfoLocalizations", params={"limit": 50})["data"]:
    a = l["attributes"]
    out[a["locale"]] = {"name": a.get("name"), "subtitle": a.get("subtitle")}
for l in asc.call("GET", f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations", params={"limit": 50})["data"]:
    a = l["attributes"]
    out.setdefault(a["locale"], {}).update({k: a.get(k) for k in ("promotionalText", "keywords", "whatsNew", "description")})
with open(sys.argv[1], "w", encoding="utf-8") as f:
    json.dump(dict(sorted(out.items())), f, ensure_ascii=False, indent=1)
print(f"version {version['attributes']['versionString']}: {len(out)} locales -> {sys.argv[1]}")
