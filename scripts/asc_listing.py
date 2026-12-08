"""Show, and with --go change, the app's App Store listing through the App Store Connect API.

    uv run -q --with 'pyjwt[crypto]' --with requests python3 -I scripts/asc_listing.py            # show
    uv run -q --with 'pyjwt[crypto]' --with requests python3 -I scripts/asc_listing.py --version 2.0 --name "NAS Calculator" [--go]

Without --go it only reads and prints what it would do. With --name it sets the
app name on the editable app info, in every language whose name is the current
English one or one given with --only LOCALE; --version makes that version
record first if no editable one exists (a name can only change alongside a new
version). It never submits anything for review.

The API key is the team's, read from ~/.appstoreconnect (raid-calculator.env,
or the-dungeon-hates-you.env) as scripts/ios-testflight.sh does. Nothing secret
is printed.
"""
import argparse
import os
import sys
import time

import jwt
import requests

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE_ID = "53Q4825KDF"
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "WAITING_FOR_REVIEW", "INVALID_BINARY"}


def load_env() -> dict:
    for name in ("raid-calculator.env", "the-dungeon-hates-you.env"):
        path = os.path.expanduser(f"~/.appstoreconnect/{name}")
        if os.path.exists(path):
            env = {}
            with open(path, encoding="utf-8") as f:
                for line in f:
                    line = line.strip()
                    if line and not line.startswith("#") and "=" in line:
                        k, v = line.split("=", 1)
                        env[k.strip()] = v.strip().strip("'\"")
            return env
    sys.exit("error: no App Store Connect settings in ~/.appstoreconnect")


def token(env: dict) -> str:
    key_path = env.get("ASC_KEY_PATH") or os.path.expanduser(
        f"~/.appstoreconnect/private_keys/AuthKey_{env['ASC_KEY_ID']}.p8")
    with open(key_path, encoding="utf-8") as f:
        key = f.read()
    now = int(time.time())
    return jwt.encode({"iss": env["ASC_ISSUER_ID"], "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"},
                      key, algorithm="ES256", headers={"kid": env["ASC_KEY_ID"]})


class Asc:
    def __init__(self, tok: str):
        self.s = requests.Session()
        self.s.headers["Authorization"] = f"Bearer {tok}"

    def call(self, method: str, path: str, **kw):
        r = self.s.request(method, API + path, timeout=60, **kw)
        if r.status_code >= 400:
            sys.exit(f"error: {method} {path} -> {r.status_code}: {r.text[:700]}")
        return r.json() if r.content else {}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", help="make this version record if no editable one exists, e.g. 2.0")
    ap.add_argument("--name", help="the new app name")
    ap.add_argument("--only", action="append", default=[], help="also rename this locale, whatever its name is now")
    ap.add_argument("--go", action="store_true", help="do it (default: only show)")
    args = ap.parse_args()

    asc = Asc(token(load_env()))
    apps = asc.call("GET", "/apps", params={"filter[bundleId]": BUNDLE_ID})["data"]
    if not apps:
        sys.exit(f"error: no app with bundle id {BUNDLE_ID}")
    app = apps[0]
    app_id = app["id"]
    print(f"app {app_id}: {app['attributes']['name']} (primary locale {app['attributes']['primaryLocale']})")

    versions = asc.call("GET", f"/apps/{app_id}/appStoreVersions", params={"limit": 10})["data"]
    for v in versions:
        a = v["attributes"]
        print(f"  version {a['versionString']:8} {a['platform']:5} {a.get('appVersionState') or a.get('appStoreState')}")
    editable_version = next((v for v in versions if (v["attributes"].get("appVersionState") or v["attributes"].get("appStoreState")) in EDITABLE), None)

    builds = asc.call("GET", "/builds", params={"filter[app]": app_id, "sort": "-uploadedDate", "limit": 3,
                                                 "include": "preReleaseVersion"})
    pre = {i["id"]: i["attributes"]["version"] for i in builds.get("included", []) if i["type"] == "preReleaseVersions"}
    for b in builds["data"]:
        rel = (b["relationships"].get("preReleaseVersion", {}).get("data") or {}).get("id")
        print(f"  build {pre.get(rel, '?')} ({b['attributes']['version']}) {b['attributes']['processingState']}")

    if args.version and not editable_version:
        print(f"{'creating' if args.go else 'would create'} version {args.version}")
        if args.go:
            editable_version = asc.call("POST", "/appStoreVersions", json={"data": {
                "type": "appStoreVersions",
                "attributes": {"platform": "IOS", "versionString": args.version},
                "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})["data"]

    infos = asc.call("GET", f"/apps/{app_id}/appInfos")["data"]
    for info in infos:
        a = info["attributes"]
        state = a.get("state") or a.get("appStoreState")
        print(f"  app info {info['id'][:8]}… {state}")
        locs = asc.call("GET", f"/appInfos/{info['id']}/appInfoLocalizations", params={"limit": 50})["data"]
        english = next((l["attributes"]["name"] for l in locs if l["attributes"]["locale"] == "en-US"), None)
        for l in sorted(locs, key=lambda l: l["attributes"]["locale"]):
            la = l["attributes"]
            line = f"    {la['locale']:8} name: {la['name']!r}  subtitle: {la.get('subtitle')!r}"
            rename = args.name and state in EDITABLE and la["name"] != args.name and (la["name"] == english or la["locale"] in args.only)
            if rename:
                line += f"  -> {args.name!r}" + ("" if args.go else " (dry run)")
                if args.go:
                    asc.call("PATCH", f"/appInfoLocalizations/{l['id']}", json={"data": {
                        "type": "appInfoLocalizations", "id": l["id"], "attributes": {"name": args.name}}})
            print(line)


if __name__ == "__main__":
    main()
