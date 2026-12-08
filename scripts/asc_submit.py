#!/usr/bin/env python3
"""Submit the editable version for App Review.

    R="uv run -q --with pyjwt[crypto] --with requests python3 scripts/asc_submit.py"
    $R                                     # show what would happen
    $R --release manual --clear-age-override --go

--release manual|after-approval  sets how the version goes out once approved (default: leave as is)
--clear-age-override             removes an age rating override, so the questionnaire's result applies

Run scripts/asc_readiness.py first. Without --go nothing is changed.
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from asc_listing import EDITABLE, Asc, BUNDLE_ID, load_env, token  # noqa: E402

RELEASE = {"manual": "MANUAL", "after-approval": "AFTER_APPROVAL"}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--release", choices=sorted(RELEASE))
    ap.add_argument("--clear-age-override", action="store_true")
    ap.add_argument("--go", action="store_true", help="do it (default: only show)")
    args = ap.parse_args()

    asc = Asc(token(load_env()))
    app = asc.call("GET", "/apps", params={"filter[bundleId]": BUNDLE_ID})["data"][0]
    versions = asc.call("GET", f"/apps/{app['id']}/appStoreVersions", params={"limit": 10})["data"]
    version = next((v for v in versions if v["attributes"].get("appVersionState") in EDITABLE), None)
    if not version:
        sys.exit("error: no editable version")
    va = version["attributes"]
    print(f"version {va['versionString']} ({va['appVersionState']}), release: {va['releaseType']}")
    will = "" if args.go else "would "

    if args.clear_age_override:
        for info in asc.call("GET", f"/apps/{app['id']}/appInfos")["data"]:
            if info["attributes"].get("state") not in EDITABLE:
                continue
            decl = asc.call("GET", f"/appInfos/{info['id']}/ageRatingDeclaration")["data"]
            now = {k: decl["attributes"].get(k) for k in ("ageRatingOverride", "ageRatingOverrideV2")}
            print(f"age rating override {now}: {will}clear")
            if args.go:
                asc.call("PATCH", f"/ageRatingDeclarations/{decl['id']}", json={"data": {
                    "type": "ageRatingDeclarations", "id": decl["id"],
                    # The API refuses both attributes in one request; V2 is the current one.
                    "attributes": {"ageRatingOverrideV2": "NONE"}}})
                rating = asc.call("GET", f"/appInfos/{info['id']}")["data"]["attributes"].get("appStoreAgeRating")
                print(f"  age rating is now {rating}")

    if args.release and RELEASE[args.release] != va["releaseType"]:
        print(f"release type: {will}set {RELEASE[args.release]}")
        if args.go:
            asc.call("PATCH", f"/appStoreVersions/{version['id']}", json={"data": {
                "type": "appStoreVersions", "id": version["id"],
                "attributes": {"releaseType": RELEASE[args.release]}}})

    open_subs = asc.call("GET", "/reviewSubmissions", params={
        "filter[app]": app["id"], "filter[platform]": "IOS",
        "filter[state]": "READY_FOR_REVIEW,WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES"})["data"]
    for s in open_subs:
        print(f"existing submission {s['id']}: {s['attributes']['state']}")
    print(f"{will}submit {va['versionString']} for App Review")
    if not args.go:
        return
    sub = next((s for s in open_subs if s["attributes"]["state"] == "READY_FOR_REVIEW"), None)
    if open_subs and not sub:
        sys.exit("error: a submission is already with App Review")
    if not sub:
        sub = asc.call("POST", "/reviewSubmissions", json={"data": {
            "type": "reviewSubmissions", "attributes": {"platform": "IOS"},
            "relationships": {"app": {"data": {"type": "apps", "id": app["id"]}}}}})["data"]
    items = asc.call("GET", f"/reviewSubmissions/{sub['id']}/items")["data"]
    if not items:
        asc.call("POST", "/reviewSubmissionItems", json={"data": {
            "type": "reviewSubmissionItems",
            "relationships": {
                "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sub["id"]}},
                "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version["id"]}}}}})
    done = asc.call("PATCH", f"/reviewSubmissions/{sub['id']}", json={"data": {
        "type": "reviewSubmissions", "id": sub["id"], "attributes": {"submitted": True}}})["data"]
    print(f"submission {done['id']}: {done['attributes']['state']}")


if __name__ == "__main__":
    main()
