#!/usr/bin/env python3
"""gravity-image.py OUT: get the boot files of Gravity's current KDE image and its first-stage boot loader (not its 6 GB root)."""
import hashlib, io, json, os, shutil, subprocess, sys, urllib.request, zipfile
CDN = "https://cdn.gravitylinux.org"; HERE = os.path.dirname(os.path.abspath(__file__)); out = sys.argv[1]
req = lambda u, **k: urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "curl/8", **k.pop("h", {})}, **k))
class Remote(io.RawIOBase):
    def __init__(s, u): s.u, s.p, s.n = u, 0, int(req(u, method="HEAD").headers["Content-Length"])
    def seekable(s): return True
    def readable(s): return True
    def tell(s): return s.p
    def seek(s, o, w=0): s.p = {0: o, 1: s.p + o, 2: s.n + o}[w]; return s.p
    def readinto(s, b):
        if s.p >= s.n: return 0
        d = req(s.u, h={"Range": f"bytes={s.p}-{min(s.p + len(b), s.n) - 1}"}).read()
        b[:len(d)] = d; s.p += len(d); return len(d)
os_ = next(o for o in json.load(req(CDN + "/installer/installer_data.json"))["os_list"] if "KDE" in o["name"])
print(os_["name"])
g = f"{out}/gravity"; shutil.rmtree(g, ignore_errors=True)
with zipfile.ZipFile(io.BufferedReader(Remote(f"{CDN}/os/{os_['package']}"), 8 << 20)) as z:
    for i in z.infolist():
        if i.is_dir() or not (i.filename == "boot.img" or i.filename.startswith("esp/")): continue
        z.extract(i, g)
json.dump({"volume_id": os_["partitions"][0]["volume_id"], "name": os_["name"]}, open(f"{g}/info.json", "w"))
b = req(CDN + "/boot/m1n1.bin").read(); h = req(CDN + "/boot/m1n1.bin.sha256").read().decode().split()[0]
assert hashlib.sha256(b).hexdigest() == h
os.makedirs(f"{out}/boot", exist_ok=True); open(f"{out}/boot/m1n1.bin", "wb").write(b)
subprocess.run([sys.executable, f"{HERE}/../packages/gravity-boot/logo.py", f"{HERE}/../image/logo-stage1.rgba", f"{out}/boot/m1n1.bin"], check=True)
b = open(f"{out}/boot/m1n1.bin", "rb").read()
open(f"{out}/boot/m1n1.bin.sha256", "w").write(hashlib.sha256(b).hexdigest() + "  m1n1.bin\n")
