"""Report this app's TestFlight state without printing credentials or tester emails.

Run on the Mac:  cd scripts/mac-side && python3 check-testflight.py
"""

from __future__ import annotations

import asc

app = asc.app_id()
print("APP_RECORD_FOUND")

builds = asc.get("/v1/builds", {
    "filter[app]": app,
    "fields[builds]": "version,uploadedDate,processingState,usesNonExemptEncryption,expired",
    "sort": "-uploadedDate",
    "limit": "5",
}).get("data", [])
print(f"builds={len(builds)}")
for build in builds:
    a = build["attributes"]
    detail = asc.get(f"/v1/builds/{build['id']}/buildBetaDetail").get("data", {}).get("attributes", {})
    print(f"  build={a.get('version')} processing={a.get('processingState')} "
          f"nonExemptEncryption={a.get('usesNonExemptEncryption')} expired={a.get('expired')} "
          f"internalState={detail.get('internalBuildState')}")

groups = asc.get(f"/v1/apps/{app}/betaGroups", {
    "fields[betaGroups]": "name,isInternalGroup,hasAccessToAllBuilds", "limit": "20",
}).get("data", [])
print(f"betaGroups={len(groups)}")
for group in groups:
    a = group["attributes"]
    testers = asc.get(f"/v1/betaGroups/{group['id']}/betaTesters", {
        "fields[betaTesters]": "inviteType,state", "limit": "50",
    }).get("data", [])
    group_builds = asc.get(f"/v1/betaGroups/{group['id']}/builds", {"fields[builds]": "version"}).get("data", [])
    print(f"  group={a.get('name')} internal={a.get('isInternalGroup')} allBuilds={a.get('hasAccessToAllBuilds')} "
          f"testers={len(testers)} states={[t['attributes'].get('state') for t in testers]} "
          f"builds={[b['attributes']['version'] for b in group_builds]}")
