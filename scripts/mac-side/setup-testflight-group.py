"""Create (or reuse) an internal TestFlight group with access to all builds and add the team user to it.

Run on the Mac:  python3 scripts/mac-side/setup-testflight-group.py [email]
Without an email, it uses the only App Store Connect user on the team.
"""

from __future__ import annotations

import sys

import asc

GROUP_NAME = "내부 테스트"

app = asc.app_id()

# Pick the tester: the given email, or the only user on the team.
if len(sys.argv) > 1:
    email = sys.argv[1]
else:
    users = asc.get("/v1/users", {"fields[users]": "username,roles", "limit": "50"}).get("data", [])
    if len(users) != 1:
        raise SystemExit(f"NEED_EMAIL: team has {len(users)} users; pass the tester's Apple ID email")
    email = users[0]["attributes"]["username"]
print(f"tester={asc.mask(email)}")

# Group
groups = asc.get(f"/v1/apps/{app}/betaGroups", {"fields[betaGroups]": "name,isInternalGroup", "limit": "50"}).get("data", [])
group = next((g for g in groups if g["attributes"]["name"] == GROUP_NAME), None)
if group:
    print("group=reused")
else:
    group = asc.request("POST", "/v1/betaGroups", body={"data": {
        "type": "betaGroups",
        "attributes": {"name": GROUP_NAME, "isInternalGroup": True, "hasAccessToAllBuilds": True},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}},
    }})["data"]
    print("group=created")
group_id = group["id"]

# Tester: creating the tester with the group relationship works even when the person is already a
# tester of another app (linking the existing betaTester record to an internal group returns 409).
asc.request("POST", "/v1/betaTesters", body={"data": {
    "type": "betaTesters",
    "attributes": {"email": email},
    "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": group_id}]}},
}})
print("tester=invited")

print("SETUP_DONE")
