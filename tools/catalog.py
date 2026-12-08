#!/usr/bin/env python3
"""catalog.py OUT URL: join the per-desktop entries into the list Gravity's installer reads, with the images at URL."""
import json, sys
out, url = sys.argv[1:]
l = [json.load(open(f"{out}/os/arch-{d}.json")) for d in ("kde", "gnome")]
for e in l: e["package"] = f"{url}/{e['package']}"
json.dump({"os_list": l}, open(f"{out}/installer_data.json", "w"), indent=1)
