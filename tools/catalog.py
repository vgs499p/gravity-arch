#!/usr/bin/env python3
"""catalog.py OUT: join the per-desktop entries into the list Gravity's installer reads."""
import json, os, sys
o = sys.argv[1]
l = [json.load(open(f)) for f in (f"{o}/os/arch-{d}.json" for d in ("kde", "gnome", "xfce")) if os.path.exists(f)]
json.dump({"os_list": l}, open(f"{o}/installer_data.json", "w"), indent=1)
