#!/usr/bin/env python3
"""Gravity's packages, from the COPR repository its GitHub sources are built in.
  rpms.py update [538]    point packages/lock.json at the newest versions (or at kernel release 538,
                          when building an image from a Gravity image whose kernel is not the newest)
  rpms.py fetch DIR       download what the lock names, checking SHA-256
"""
import gzip, hashlib, json, os, re, subprocess, sys, xml.etree.ElementTree as ET
HERE = os.path.dirname(os.path.abspath(__file__)); LOCK = f"{HERE}/../packages/lock.json"
COPR = "https://download.copr.fedorainfracloud.org/results/adevwithanidea/gravity/fedora-44-aarch64/"
PACKAGES = {
 "linux-gravity": "kernel-16k-core kernel-16k-modules-core kernel-16k-modules kernel-16k-modules-extra",
 "gravity-boot": "gravity-bootloader uboot-images-armv8",
 "gravity-platform": "gravity-scripts update-m1n1 dracut-gravity gravity-fwupdate python3-gravity_firmware gravity-battery"
   " gravity-remix-scripts gravity-audio beatdropd avd-fw asahi-va-driver gravity-platform-metapackage-mesa",
 "mesa-gravity": "mesa-dri-drivers mesa-filesystem mesa-libEGL mesa-libGL mesa-libgbm mesa-vulkan-drivers",
}
NS = {"c": "http://linux.duke.edu/metadata/common"}
curl = lambda url: subprocess.run(["curl", "-fsSL", "--retry", "3", url], check=True, stdout=subprocess.PIPE).stdout
nums = lambda s: [int(x) for x in re.findall(r"\d+", s)]

def update(kernel=None):
    href = re.search(r'href="(repodata/([0-9a-f]{64})-primary\.xml\.gz)"', curl(COPR + "repodata/repomd.xml").decode())
    data = curl(COPR + href[1]); assert hashlib.sha256(data).hexdigest() == href[2]
    found = {}
    for p in ET.fromstring(gzip.decompress(data)).findall("c:package", NS):
        if p.find("c:arch", NS).text == "src": continue
        v = p.find("c:version", NS); ver, rel = v.get("ver"), v.get("rel")
        name = p.find("c:name", NS).text
        if "gravity" not in rel or (kernel and name.startswith("kernel-16k") and nums(rel)[0] != int(kernel)): continue
        found.setdefault(p.find("c:name", NS).text, []).append((nums(ver) + [-1] + nums(rel), ver, rel, p.find("c:location", NS).get("href"), p.find("c:checksum", NS).text))
    old = json.load(open(LOCK)) if os.path.exists(LOCK) else {}
    lock = {}
    for pkg, names in PACKAGES.items():
        new = {}
        for n in names.split():
            _, ver, rel, url, sha = max(found[n]); new[n] = {"ver": ver, "rel": rel, "url": url, "sha256": sha}
        if pkg == "linux-gravity" and len({(r["ver"], r["rel"]) for r in new.values()}) != 1:
            sys.exit("the kernel is only partly published; try again later")
        was = old.get(pkg, {})
        if was.get("rpms") == new: lock[pkg] = was; continue
        first = new[names.split()[0]]
        serial = was.get("serial", 0) + 1
        num = lambda r: re.match(r"\d+", r["rel"])[0]
        base = first["ver"].split("~")[0]
        lock[pkg] = {"serial": serial, "pkgver": f"{base}.r{num(first)}" + ("" if pkg == "linux-gravity" else f".s{serial}"), "rpms": new}
        print(f"{pkg}: {was.get('pkgver', 'new')} -> {lock[pkg]['pkgver']}")
    json.dump(lock, open(LOCK, "w"), indent=1); open(LOCK, "a").write("\n")

def fetch(out):
    for pkg, e in json.load(open(LOCK)).items():
        d = f"{out}/{pkg}"; os.makedirs(d, exist_ok=True)
        for n, r in e["rpms"].items():
            f = f"{d}/{n}.rpm"; h = lambda: hashlib.sha256(open(f, "rb").read()).hexdigest()
            if os.path.exists(f) and h() == r["sha256"]: continue
            subprocess.run(["curl", "-fsSL", "--retry", "3", "-o", f, COPR + r["url"]], check=True)
            if h() != r["sha256"]: sys.exit(f"checksum mismatch: {n}")
        open(f"{d}/pkgver", "w").write(e["pkgver"])

update(*sys.argv[2:3]) if sys.argv[1] == "update" else fetch(sys.argv[2])
