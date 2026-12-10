#!/usr/bin/env python3
"""(1.20.4) Puts your paid Apple team (and, if needed, your own bundle ID) into the project.

Config/Signing.txt holds two lines, written by "Prepare for TestFlight.command":
    TEAM=A1B2C3D4E5
    PREFIX=fi.osku.avmtracker
Every update of the source arrives with the old settings; this is run again after it, so your
team stays. Files are rewritten in place (nothing is deleted).
"""
import os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ORIGINAL_PREFIX = "fi.osku.avmtracker"

def settings():
    p = os.path.join(ROOT, "Config", "Signing.txt")
    if not os.path.exists(p):
        return None
    vals = {}
    for line in open(p, encoding="utf-8"):
        if "=" in line:
            k, v = line.strip().split("=", 1)
            vals[k.strip()] = v.strip()
    return vals

def rewrite(path, fn):
    with open(path, encoding="utf-8") as f:
        s = f.read()
    n = fn(s)
    if n != s:
        with open(path, "r+", encoding="utf-8") as f:
            f.seek(0); f.write(n); f.truncate()
        return True
    return False

def main():
    v = settings()
    if not v:
        print("No Config/Signing.txt – nothing to change.")
        return 0
    team = v.get("TEAM", "")
    prefix = v.get("PREFIX", ORIGINAL_PREFIX) or ORIGINAL_PREFIX
    if not re.fullmatch(r"[A-Z0-9]{10}", team):
        print(f"Team ID '{team}' does not look right (10 letters/digits)."); return 1
    if not re.fullmatch(r"[A-Za-z0-9.-]+", prefix):
        print(f"Bundle ID '{prefix}' does not look right."); return 1
    changed = []
    pbx = os.path.join(ROOT, "AVMTracker.xcodeproj", "project.pbxproj")
    if rewrite(pbx, lambda s: re.sub(r"DEVELOPMENT_TEAM = [A-Z0-9]*;", f"DEVELOPMENT_TEAM = {team};", s)):
        changed.append("team")
    if prefix != ORIGINAL_PREFIX:
        for base, _, files in os.walk(ROOT):
            if any(x in base for x in ("/.git", "/docs", "/Branding", "xcuserdata")):
                continue
            for name in files:
                if name.endswith((".pbxproj", ".entitlements", ".swift", ".plist")):
                    p = os.path.join(base, name)
                    if rewrite(p, lambda s: s.replace(ORIGINAL_PREFIX, prefix)):
                        changed.append(os.path.relpath(p, ROOT))
    print(f"Team {team}, bundle ID {prefix}: " + (", ".join(changed) if changed else "already in place"))
    return 0

if __name__ == "__main__":
    sys.exit(main())
