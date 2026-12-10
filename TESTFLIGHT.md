# AVM Tracker on TestFlight

Everything to put AVM Tracker on your friends' iPhones and Apple Watches. Do the **once** part when your paid
Apple Developer membership is active; after that every new version is the **each version** part.

---

## Once

### 1. Your team into the project
Double-click **Prepare for TestFlight.command** (in the AVM Tracker folder).

**Every new version after that:** double-click **Upload to TestFlight.command** – pick 1 (iPhone + Watch), 2 (AVM Live, Apple TV) or 3 (both), press Enter twice. It archives, signs and uploads by itself; Apple emails when the build is processed.
- **Team ID:** developer.apple.com › Account › Membership details – 10 letters/digits.
- **Bundle ID:** press Enter to keep `fi.osku.avmtracker`.

The setting is kept in `Config/Signing.txt` and put back automatically after every update.

Open `AVMTracker.xcodeproj` again. Under each of the four targets › Signing & Capabilities the team should now be your
paid team (“Automatically manage signing” on).
If Xcode says **“An App ID with identifier … is not available”**, the old free team still holds that ID: run the
.command again and type a new bundle ID, e.g. `fi.uusitalo.avmtracker`.

### 2. The app in App Store Connect
appstoreconnect.apple.com › **Apps › + › New App**
| Field | Value |
|---|---|
| Platforms | iOS (the watch app comes inside it) |
| Name | AVM Tracker (must be unique on the App Store – if taken: *AVM Tracker – Airsoft*) |
| Primary language | English (U.K.) or English (U.S.) |
| Bundle ID | `fi.osku.avmtracker` (or the one you chose) |
| SKU | `avmtracker` |
| User Access | Full Access |

### 3. Upload the first build
In Xcode: destination **Any iOS Device (arm64)** › **Product › Archive** › Organizer › **Distribute App** ›
**App Store Connect** › Distribute (not *TestFlight Internal Only* – those builds can't go to the Friends group). It appears in App Store Connect › TestFlight after 10–30 minutes
(“Processing”). The encryption question is already answered in the app (standard HTTPS only).

### 4. Test Information (App Store Connect › TestFlight › Test Information)
Paste these.

**Beta App Description**
> AVM Tracker records your airsoft game on Apple Watch – every heart-rate reading, GPS route, rounds (GAME ON /
> GAME OVER), hit / kill / highlight markers, wrist and microphone shot detection – and sends it to the iPhone,
> where it becomes a package for the AVM video editor (Mac, Windows, Linux) to put a heart-rate and map HUD on
> your helmet-cam video. Also: round timer with Siri, DJI / GoPro camera control, watch themes, fishing and walk
> modes.

**Feedback Email:** your own email address.

**Privacy Policy URL**
`https://github.com/uusitalo/airsoft-video-machine/blob/main/tracker/PRIVACY.md`
(after the GitHub branch is merged; if GitHub Pages is on, `https://uusitalo.github.io/airsoft-video-machine/tracker/privacy.html` works too)

**Marketing URL (optional):** `https://github.com/uusitalo/airsoft-video-machine/tree/main/tracker`

**Beta App Review Information** – contact: your name, phone, email. **Sign-in required: No.**

**Review Notes**
> AVM Tracker has no account and no server. The main part runs on Apple Watch: start "Airsoft" on the watch to
> record; the iPhone app receives the finished session and shows it (route, heart rate, rounds) and exports it.
>
> Without an Apple Watch the iPhone app can still be checked: the session list, Settings, Stats, “Import from
> Health” (makes a session from a workout already in Health) and Action cameras (connects DJI Osmo Action and
> GoPro cameras over Bluetooth).
>
> Permissions:
> • Health – reads heart rate / distance / energy during a workout and saves the workout and route to Health.
> • Location (watch; iPhone “Always”) – the GPS route; the iPhone compass recording follows the watch even with
>   the phone in a pocket.
> • Motion – steps, height, wrist shots.
> • Microphone (watch only) – listens for the crack of the user's own airsoft shots during a game to count them.
>   Nothing is recorded or saved.
> • Bluetooth (iPhone) – remote control of the user's own action cameras.
> Session names can be looked up from kuulaportti.fi (a public Finnish airsoft event site; optional).

### 5. A group for your friends
TestFlight › **External Testing › +** › name it *Friends* › add the build › answer “What to Test” (below) ›
**Submit for Review**. The first build of a version is checked by Apple, usually within a day.
When it says *Ready to Test*: the group › **Public Link › Create Public Link** – that is the link you send.
Put it on the GitHub page too: `tracker/index.html` › `const TESTFLIGHT_URL = "";` – paste the link between the quotes (or send it to Claude) and the *Get it on TestFlight* buttons switch on.

---

## Each version

1. The update arrives on the Mac as always (version and build number are already raised).
2. Xcode › **Product › Archive** › Distribute App › TestFlight & App Store.
3. TestFlight › the build › **What to Test**: paste the new lines from CHANGELOG.md.
4. Add the build to the *Friends* group. A build of the same version usually goes out without a new review.

Builds stop working **90 days** after upload – send a new one before that.

---

## Message for your friends

> **AVM Tracker – airsoft tracker for Apple Watch**
> 1. Install **TestFlight** from the App Store.
> 2. Open this link on your iPhone: *(your public link)* › Accept › Install.
> 3. The watch app installs with it (if not: Watch app on the iPhone › AVM Tracker › Install).
> 4. Start the app on the iPhone once and allow Health; on the watch, start **Airsoft** and allow Health,
>    Location, Motion and the microphone.
> 5. Before a game: watch › Airsoft. GAME ON when the round starts; hold the big button 5 s to end.
>    The game goes to your iPhone by itself.
>
> Needs Apple Watch Series 4 or newer with watchOS 10+ and iPhone XS or newer with iOS 17+.
> Series 8 / Ultra or newer detect shots best. Feedback: take a screenshot in the app and TestFlight asks
> whether to send it.

---

## Checklist (already done in the project)
- [x] Version and build number go up with every update (`CHANGELOG.md`)
- [x] App icons 1024 px (iPhone, watch)
- [x] Usage texts: Health, Location, Motion, Microphone, Bluetooth
- [x] `ITSAppUsesNonExemptEncryption = NO` (no export-compliance question)
- [x] Privacy manifests (`PrivacyInfo.xcprivacy`) in the app, the watch app and both widgets
- [x] Privacy policy: `PRIVACY.md` / `docs/privacy.html`
- [ ] Your Team ID (Prepare for TestFlight.command)
- [ ] App in App Store Connect, first upload, Test Information, Friends group

## CloudKit schema (Team map fields)

The app always uses iCloud's **production** database (also when run from Xcode, see `Config/AVMTracker.entitlements`), and production only accepts fields that were deployed to it. So new fields are added by hand once.

When a version adds fields to `TeamPos` (1.28.0: `batt`; 1.33.0: `ping`, `pingAt`, `pingLat`, `pingLon`):

1. [CloudKit Console](https://icloud.developer.apple.com) › container `iCloud.fi.osku.avmtracker` › **Development** › Schema › Record Types › `TeamPos` › add the fields: `ping` String, `pingAt` Date/Time, `pingLat` Double, `pingLon` Double › Save.
2. **Deploy Schema Changes…** › Deploy (development → production).

Until then the app keeps working: positions are shared as before, and pings are left out (tried again the next day).
