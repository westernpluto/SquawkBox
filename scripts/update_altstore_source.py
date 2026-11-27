#!/usr/bin/env python3
"""Prepend a new version to the AltStore source (altstore-source.json)."""
import argparse
import datetime
import json
import os

p = argparse.ArgumentParser()
p.add_argument("--source", required=True)
p.add_argument("--ipa", required=True)
p.add_argument("--version", required=True)
p.add_argument("--build", required=True)
p.add_argument("--url", required=True)
p.add_argument("--notes", default="")
p.add_argument("--keep", type=int, default=10)
a = p.parse_args()

with open(a.source) as f:
    source = json.load(f)

app = source["apps"][0]
entry = {
    "version": a.version,
    "buildVersion": a.build,
    "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "localizedDescription": a.notes or f"Build {a.build}",
    "downloadURL": a.url,
    "size": os.path.getsize(a.ipa),
    "minOSVersion": "27.1",
}
versions = [v for v in app.get("versions", []) if v.get("downloadURL") != a.url]
app["versions"] = ([entry] + versions)[: a.keep]

# Legacy (AltStore 1.x) top-level fields, kept in sync for older installers.
app["version"] = entry["version"]
app["versionDate"] = entry["date"]
app["versionDescription"] = entry["localizedDescription"]
app["downloadURL"] = entry["downloadURL"]
app["size"] = entry["size"]

with open(a.source, "w") as f:
    json.dump(source, f, indent=2, ensure_ascii=False)
    f.write("\n")
print(f"Added {a.version} ({a.build}) -> {a.url}")
