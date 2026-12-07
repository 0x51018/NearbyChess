"""Set the App Store name (and optional subtitle / privacy policy URL) on every localization of the app info.

Run on the Mac:  cd scripts/mac-side && python3 set-app-name.py "Offline Chess - No Internet" [subtitle] [privacy-url]
"""

from __future__ import annotations

import sys

import asc

name = sys.argv[1]
subtitle = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] else None
privacy = sys.argv[3] if len(sys.argv) > 3 else None

app = asc.app_id()
infos = asc.get(f"/v1/apps/{app}/appInfos", {"limit": "5"}).get("data", [])
# The editable app info is the one not yet live (state names differ across API versions).
editable = [i for i in infos if i["attributes"].get("appStoreState", i["attributes"].get("state")) not in ("READY_FOR_SALE", "READY_FOR_DISTRIBUTION")] or infos
for info in editable:
    locs = asc.get(f"/v1/appInfos/{info['id']}/appInfoLocalizations", {"limit": "20"}).get("data", [])
    for loc in locs:
        attrs = {"name": name}
        if subtitle is not None:
            attrs["subtitle"] = subtitle
        if privacy:
            attrs["privacyPolicyUrl"] = privacy
        asc.request("PATCH", f"/v1/appInfoLocalizations/{loc['id']}",
                    body={"data": {"type": "appInfoLocalizations", "id": loc["id"], "attributes": attrs}})
        updated = asc.get(f"/v1/appInfoLocalizations/{loc['id']}")["data"]["attributes"]
        print(f"{updated.get('locale')}: name={updated.get('name')!r} subtitle={updated.get('subtitle')!r} "
              f"privacy={updated.get('privacyPolicyUrl')!r}")
