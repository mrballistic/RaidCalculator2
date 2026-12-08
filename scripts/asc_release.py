"""Prepare a release in App Store Connect: listing text, the build, and TestFlight.

    R="uv run -q --with pyjwt[crypto] --with requests python3 scripts/asc_release.py"
    $R listing marketing/app-store-listing-2.0.json [--go]     # subtitle, keywords, What's New per locale
    $R attach 223 [--go]                                       # attach the build to the editable version
    $R testflight 223 marketing/testflight-notes-2.0-b223.md [--go]
    $R details --copyright "2026 mrBallistic" --marketing-url URL --support-url URL \\
               --privacy-url URL --review-notes marketing/app-review-notes-2.0.md [--go]
                                                               # copyright, links, notes for App Review
                                                               # What to Test, external groups, Beta App Review

Every step only prints what it would do unless --go is given. Nothing here
submits the app for App Review. Key handling as in scripts/asc_listing.py.
"""
import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_listing import EDITABLE, Asc, BUNDLE_ID, load_env, token  # noqa: E402


def state(item: dict) -> str:
    a = item["attributes"]
    return a.get("appVersionState") or a.get("state") or a.get("appStoreState")


def editable_version(asc: Asc, app_id: str) -> dict:
    versions = asc.call("GET", f"/apps/{app_id}/appStoreVersions", params={"limit": 10})["data"]
    version = next((v for v in versions if state(v) in EDITABLE), None)
    if not version:
        sys.exit("error: no editable version (make one with scripts/asc_listing.py --version)")
    return version


def find_build(asc: Asc, app_id: str, number: str) -> dict:
    builds = asc.call("GET", "/builds", params={"filter[app]": app_id, "filter[version]": number, "limit": 5})["data"]
    if not builds:
        sys.exit(f"error: build {number} not found (still processing?)")
    build = builds[0]
    if build["attributes"].get("processingState") != "VALID":
        sys.exit("error: the build isn't processed yet")
    return build


def listing(asc: Asc, app_id: str, args) -> None:
    with open(args.file, encoding="utf-8") as f:
        copy = json.load(f)
    version = editable_version(asc, app_id)
    print(f"version {version['attributes']['versionString']} ({state(version)})")
    info = next((i for i in asc.call("GET", f"/apps/{app_id}/appInfos")["data"] if state(i) in EDITABLE), None)
    if not info:
        sys.exit("error: no editable app info")
    info_locs = {l["attributes"]["locale"]: l for l in
                 asc.call("GET", f"/appInfos/{info['id']}/appInfoLocalizations", params={"limit": 50})["data"]}
    ver_locs = {l["attributes"]["locale"]: l for l in
                asc.call("GET", f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations", params={"limit": 50})["data"]}
    missing = sorted(set(info_locs) | set(ver_locs) - set(copy)) if set(ver_locs) - set(copy) else []
    if missing:
        print("note: no copy for", ", ".join(sorted(set(ver_locs) - set(copy))))
    for locale, text in sorted(copy.items()):
        if locale not in info_locs or locale not in ver_locs:
            print(f"{locale}: not a locale of this app, skipped")
            continue
        il, vl = info_locs[locale], ver_locs[locale]
        changes = []
        info_attrs = {k: text[k] for k in ("name", "subtitle") if k in text and il["attributes"].get(k) != text[k]}
        if info_attrs:
            changes += sorted(info_attrs)
            if args.go:
                asc.call("PATCH", f"/appInfoLocalizations/{il['id']}", json={"data": {
                    "type": "appInfoLocalizations", "id": il["id"], "attributes": info_attrs}})
        for k in ("description", "promotionalText", "keywords"):
            limit = {"description": 4000, "promotionalText": 170, "keywords": 100}[k]
            if len(text.get(k) or "") > limit:
                sys.exit(f"error: {locale} {k} is {len(text[k])} characters (limit {limit})")
        attrs = {k: text[k] for k in ("keywords", "whatsNew", "promotionalText", "description") if k in text and (vl["attributes"].get(k) or "").strip() != text[k].strip()}
        if attrs:
            changes += sorted(attrs)
            if args.go:
                asc.call("PATCH", f"/appStoreVersionLocalizations/{vl['id']}", json={"data": {
                    "type": "appStoreVersionLocalizations", "id": vl["id"], "attributes": attrs}})
        print(f"{locale:8} {'set' if args.go else 'would set'}: {', '.join(changes) or 'nothing (already current)'}")


def attach(asc: Asc, app_id: str, args) -> None:
    version = editable_version(asc, app_id)
    build = find_build(asc, app_id, args.build)
    current = asc.call("GET", f"/appStoreVersions/{version['id']}/build")["data"]
    print(f"version {version['attributes']['versionString']}: build {current['attributes']['version'] if current else None} -> {args.build}"
          + ("" if args.go else " (dry run)"))
    if args.go and (not current or current["id"] != build["id"]):
        asc.call("PATCH", f"/appStoreVersions/{version['id']}/relationships/build",
                 json={"data": {"type": "builds", "id": build["id"]}})


def testflight(asc: Asc, app_id: str, args) -> None:
    with open(args.notes, encoding="utf-8") as f:
        notes = f.read().strip()
    if len(notes) > 4000:
        sys.exit(f"error: notes are {len(notes)} characters; TestFlight allows 4000")
    build = find_build(asc, app_id, args.build)
    a = build["attributes"]
    print(f"build {args.build}: expired {a.get('expired')}, non-exempt encryption {a.get('usesNonExemptEncryption')}")
    groups = asc.call("GET", f"/apps/{app_id}/betaGroups", params={"limit": 50})["data"]
    for g in groups:
        ga = g["attributes"]
        kind = "internal" if ga.get("isInternalGroup") else "external"
        print(f"group {ga['name']} ({kind})" + (", gets every build automatically" if ga.get("hasAccessToAllBuilds") else ""))
    external = [g for g in groups if not g["attributes"].get("isInternalGroup")]
    locs = asc.call("GET", f"/builds/{build['id']}/betaBuildLocalizations")["data"]
    en = next((l for l in locs if l["attributes"].get("locale") == "en-US"), None)
    print(f"What to Test (en-US, {len(notes)} characters): {'update' if en else 'create'}")
    if not args.go:
        print("Dry run only: --go sets the notes, adds the build to the external groups and submits it for Beta App Review.")
        return
    if en:
        asc.call("PATCH", f"/betaBuildLocalizations/{en['id']}", json={"data": {
            "type": "betaBuildLocalizations", "id": en["id"], "attributes": {"whatsNew": notes}}})
    else:
        asc.call("POST", "/betaBuildLocalizations", json={"data": {
            "type": "betaBuildLocalizations", "attributes": {"locale": "en-US", "whatsNew": notes},
            "relationships": {"build": {"data": {"type": "builds", "id": build["id"]}}}}})
    print("notes set")
    for g in external:
        asc.call("POST", f"/betaGroups/{g['id']}/relationships/builds", json={"data": [{"type": "builds", "id": build["id"]}]})
        print(f"added to {g['attributes']['name']}")
    if external:
        asc.call("POST", "/betaAppReviewSubmissions", json={"data": {
            "type": "betaAppReviewSubmissions",
            "relationships": {"build": {"data": {"type": "builds", "id": build["id"]}}}}})
        print("submitted for Beta App Review")


def details(asc: Asc, app_id: str, args) -> None:
    """The version's copyright line, its links in every locale, and the notes for App Review."""
    version = editable_version(asc, app_id)
    show = "set" if args.go else "would set"
    print(f"version {version['attributes']['versionString']} ({state(version)})")
    if args.copyright and version["attributes"].get("copyright") != args.copyright:
        print(f"copyright: {version['attributes'].get('copyright')!r} -> {args.copyright!r} ({show})")
        if args.go:
            asc.call("PATCH", f"/appStoreVersions/{version['id']}", json={"data": {
                "type": "appStoreVersions", "id": version["id"], "attributes": {"copyright": args.copyright}}})
    wanted = {k: v for k, v in (("marketingUrl", args.marketing_url), ("supportUrl", args.support_url)) if v}
    for loc in asc.call("GET", f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations", params={"limit": 50})["data"]:
        attrs = {k: v for k, v in wanted.items() if loc["attributes"].get(k) != v}
        if attrs:
            print(f"{loc['attributes']['locale']:8} {show}: {', '.join(sorted(attrs))}")
            if args.go:
                asc.call("PATCH", f"/appStoreVersionLocalizations/{loc['id']}", json={"data": {
                    "type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": attrs}})
    if args.privacy_url:
        info = next((i for i in asc.call("GET", f"/apps/{app_id}/appInfos")["data"] if state(i) in EDITABLE), None)
        if not info:
            sys.exit("error: no editable app info")
        for loc in asc.call("GET", f"/appInfos/{info['id']}/appInfoLocalizations", params={"limit": 50})["data"]:
            if loc["attributes"].get("privacyPolicyUrl") != args.privacy_url:
                print(f"{loc['attributes']['locale']:8} {show}: privacyPolicyUrl")
                if args.go:
                    asc.call("PATCH", f"/appInfoLocalizations/{loc['id']}", json={"data": {
                        "type": "appInfoLocalizations", "id": loc["id"],
                        "attributes": {"privacyPolicyUrl": args.privacy_url}}})
    if args.review_notes:
        with open(args.review_notes, encoding="utf-8") as f:
            notes = f.read().strip()
        if len(notes) > 4000:
            sys.exit(f"error: review notes are {len(notes)} characters; App Review allows 4000")
        detail = asc.call("GET", f"/appStoreVersions/{version['id']}/appStoreReviewDetail")["data"]
        if not detail:
            sys.exit("error: the version has no App Review details yet; fill in the contact in App Store Connect first")
        if (detail["attributes"].get("notes") or "").strip() != notes:
            print(f"review notes ({len(notes)} characters): {show}")
            if args.go:
                asc.call("PATCH", f"/appStoreReviewDetails/{detail['id']}", json={"data": {
                    "type": "appStoreReviewDetails", "id": detail["id"], "attributes": {"notes": notes}}})


def main() -> None:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="step", required=True)
    p = sub.add_parser("listing"); p.add_argument("file")
    p = sub.add_parser("attach"); p.add_argument("build")
    p = sub.add_parser("testflight"); p.add_argument("build"); p.add_argument("notes")
    p = sub.add_parser("details")
    p.add_argument("--copyright"); p.add_argument("--marketing-url"); p.add_argument("--support-url")
    p.add_argument("--privacy-url"); p.add_argument("--review-notes")
    for p in sub.choices.values():
        p.add_argument("--go", action="store_true", help="do it (default: only show)")
    args = ap.parse_args()
    asc = Asc(token(load_env()))
    apps = asc.call("GET", "/apps", params={"filter[bundleId]": BUNDLE_ID})["data"]
    if not apps:
        sys.exit(f"error: no app with bundle id {BUNDLE_ID}")
    {"listing": listing, "attach": attach, "testflight": testflight, "details": details}[args.step](asc, apps[0]["id"], args)


if __name__ == "__main__":
    main()
