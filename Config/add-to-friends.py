#!/usr/bin/env python3
"""(1.35.2) Puts an uploaded build into the TestFlight "Friends" group (the public link) and sends it to
Apple's beta review – what you used to do by hand in App Store Connect.

  python3 Config/add-to-friends.py <build number> [version] [IOS|TV_OS]

Waits (up to an hour) until Apple has processed the build, sets its "What to Test" text from the
newest CHANGELOG.md entry, adds it to Friends and submits it for beta review.
Signs in with the same App Store Connect API key as the upload script (~/.appstoreconnect).
Needs only python3 and openssl."""
import base64, glob, json, os, re, subprocess, sys, tempfile, time, urllib.error, urllib.request

APP_ID = "6841773245"
GROUP = "Friends"
API = "https://api.appstoreconnect.apple.com/v1"
HERE = os.path.dirname(os.path.abspath(__file__))


def b64(b): return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


def der_to_raw(der):
    # ECDSA DER signature (SEQUENCE of two INTEGERs) → 64 raw bytes, as JWT ES256 wants
    i = 2 if der[1] < 0x80 else 3
    out = b""
    for _ in range(2):
        assert der[i] == 0x02
        n = der[i + 1]; v = der[i + 2:i + 2 + n]; i += 2 + n
        out += v.lstrip(b"\x00").rjust(32, b"\x00")
    return out


def token():
    keyfile = sorted(glob.glob(os.path.expanduser("~/.appstoreconnect/private_keys/AuthKey_*.p8")))[0]
    kid = os.path.basename(keyfile)[8:-3]
    issuer = re.search(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}",
                       open(os.path.expanduser("~/.appstoreconnect/issuer.txt")).read(), re.I).group(0)
    head = b64(json.dumps({"alg": "ES256", "kid": kid, "typ": "JWT"}).encode())
    body = b64(json.dumps({"iss": issuer, "iat": int(time.time()), "exp": int(time.time()) + 1100,
                           "aud": "appstoreconnect-v1"}).encode())
    msg = f"{head}.{body}".encode()
    with tempfile.NamedTemporaryFile() as f:
        f.write(msg); f.flush()
        der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", keyfile, f.name],
                             capture_output=True, check=True).stdout
    return f"{head}.{body}.{b64(der_to_raw(der))}"


def call(method, path, data=None):
    req = urllib.request.Request(API + path if path.startswith("/") else path, method=method,
                                 data=json.dumps(data).encode() if data is not None else None,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        msg = e.read().decode(errors="replace")
        raise RuntimeError(f"{method} {path} → {e.code}: {msg[:600]}")


def whats_new():
    try:
        text = open(os.path.join(HERE, "..", "CHANGELOG.md")).read()
    except OSError:
        return None
    m = re.search(r"^## .*?\n(.*?)(?=^## )", text, re.S | re.M)
    if not m:
        return None
    # (1.35.4) testers only get what concerns the apps: changelog points about the web page, the upload tools
    # or other behind-the-scenes work are left out
    skip = ("web page", "behind the scenes", "developer", "for developers", "tools", "upload script", "internal")
    keep = []
    for point in re.split(r"\n(?=- )", m.group(1).strip()):
        lead = re.sub(r"^-\s*\**", "", point).strip().lower()
        if not lead.startswith(skip):
            keep.append(point)
    s = re.sub(r"\*\*|\*|`", "", "\n".join(keep)).strip()
    return s[:3900] or None


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    build_no = sys.argv[1]
    version = sys.argv[2] if len(sys.argv) > 2 else None
    want = sys.argv[3] if len(sys.argv) > 3 else "IOS"          # (1.35.5) TV_OS = the AVM Live build
    label = "AVM Live build" if want == "TV_OS" else "build"

    # 1. wait for the build to be processed
    print(f"▶ Friends: waiting for Apple to process {label} {build_no}…", flush=True)
    build = None
    for _ in range(120):
        q = f"/builds?filter[app]={APP_ID}&filter[version]={build_no}&include=preReleaseVersion&limit=10"
        res = call("GET", q)
        for b in res.get("data", []):
            pre = next((i for i in res.get("included", []) if i["type"] == "preReleaseVersions"
                        and i["id"] == b["relationships"]["preReleaseVersion"]["data"]["id"]), None)
            plat = pre["attributes"].get("platform") if pre else "IOS"
            ver = pre["attributes"].get("version") if pre else None
            if plat == want and (version is None or ver == version):
                build = b
        if build and build["attributes"]["processingState"] == "VALID":
            break
        if build and build["attributes"]["processingState"] in ("FAILED", "INVALID"):
            sys.exit(f"✗ Friends: Apple could not process build {build_no} ({build['attributes']['processingState']}).")
        time.sleep(30)
    else:
        sys.exit(f"✗ Friends: build {build_no} was not processed within an hour – run this again later.")
    bid = build["id"]
    print(f"  {label} {build_no} is processed.", flush=True)

    # 2. export compliance (the Info.plists already say no non-exempt encryption; this is only a fallback)
    if build["attributes"].get("usesNonExemptEncryption") is None:
        try:
            call("PATCH", f"/builds/{bid}", {"data": {"type": "builds", "id": bid,
                                                       "attributes": {"usesNonExemptEncryption": False}}})
        except RuntimeError as e:
            print("  (export compliance not set:", str(e)[:200], ")")

    # 3. What to Test, from the changelog
    text = whats_new()
    if text:
        locs = call("GET", f"/builds/{bid}/betaBuildLocalizations").get("data", [])
        try:
            if locs:
                for l in locs:
                    call("PATCH", f"/betaBuildLocalizations/{l['id']}",
                         {"data": {"type": "betaBuildLocalizations", "id": l["id"], "attributes": {"whatsNew": text}}})
            else:
                call("POST", "/betaBuildLocalizations",
                     {"data": {"type": "betaBuildLocalizations", "attributes": {"locale": "en-US", "whatsNew": text},
                               "relationships": {"build": {"data": {"type": "builds", "id": bid}}}}})
            print("  What to Test set from CHANGELOG.md.")
        except RuntimeError as e:
            print("  (What to Test not set:", str(e)[:200], ")")

    # 4. beta review first – Apple refuses to add a new build to an external group ("no such build") before it is submitted
    try:
        call("POST", "/betaAppReviewSubmissions",
             {"data": {"type": "betaAppReviewSubmissions",
                       "relationships": {"build": {"data": {"type": "builds", "id": bid}}}}})
        print("✓ Sent to Apple's beta review – testers on the public link get it once Apple approves.")
    except RuntimeError as e:
        if "already" in str(e).lower() or "409" in str(e):
            print("  (already in beta review or approved)")
        else:
            print("  Beta review not submitted:", str(e)[:300])

    # 5. add it to the Friends group
    groups = call("GET", f"/apps/{APP_ID}/betaGroups?limit=50").get("data", [])
    g = next((x for x in groups if x["attributes"]["name"].strip().lower() == GROUP.lower()), None)
    if not g:
        sys.exit(f"✗ Friends: no TestFlight group called {GROUP}.")
    # right after processing Apple sometimes still answers "no such build" for a few minutes: try again
    for attempt in range(20):
        try:
            call("POST", f"/betaGroups/{g['id']}/relationships/builds", {"data": [{"type": "builds", "id": bid}]})
            break
        except RuntimeError as e:
            if "404" not in str(e) or attempt == 19:
                raise
            time.sleep(30)
    print(f"✓ {label[0].upper() + label[1:]} {build_no} added to {GROUP}.")

if __name__ == "__main__":
    main()
