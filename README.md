# AVM Tracker (Apple Watch + iPhone)

<p align="center"><img src="docs/screenshots/watch-metrics.png" height="260"> <img src="docs/screenshots/watch-markers.png" height="260"> <img src="docs/screenshots/iphone-live.png" height="420"></p>

**Web page:** https://uusitalo.github.io/avm-tracker/ · **Download:** [latest release](../../releases/latest) · **Version history:** [CHANGELOG.md](CHANGELOG.md)


Records heart rate, GPS route, facing direction and game events during airsoft
games, for the Automatic Airsoft Video Machine HUD.

| App | What it does |
|---|---|
| **AVM Tracker** on Apple Watch | Records the game: every heart-rate reading, GPS every second, barometric height, steps, wrist shots (recoil), markers, rounds (Peli käy / Peli ohi), sync clock. Sends the session to the iPhone when you end it. |
| **AVM Tracker** on iPhone | iPhone compass for a steady facing direction, session list with map and heart-rate chart, imports older workouts from Health, makes the files for the video editor. |

## Why it's better than the Health export

- **Heart rate:** all readings, including the individual values inside Health's series samples, with millisecond times. Also a once-per-second file (`heartrate_1hz.csv`) for a smooth HUD graph.
- **GPS:** every fix with its accuracy; the route is cleaned (jumps removed) and smoothed by accuracy, timestamps untouched. Distance is no longer inflated by GPS jitter.
- **Facing direction:** iPhone gyro + compass in a chest pouch (turns with your body, not your arm), auto-aligned to your walking direction; GPS course and the watch compass fill gaps.
- **Height:** barometer (±10 cm changes) instead of GPS height (±10 m).
- **Game events:** rounds, hit/kill/highlight markers, wrist shots – with times and places.
- **Sync clock:** film the watch for a second and the video lines up to one frame.
- **No more “Export All Health Data”:** a small file per game instead of a huge zip. Older games can be imported from Health on the phone.

## What you need
| | |
|---|---|
| **Apple Watch – works** | Series 4, 5, 6, 7, SE (any), Ultra (any) with **watchOS 10** or newer. GPS is built into every model; a cellular watch is not needed. |
| **Apple Watch – best** | **Series 8 or newer, or any Ultra.** Only these give apps the 800-times-a-second motion sensor, so wrist shots, casts and fast moves are picked up most precisely. Older watches use 100 times a second: everything works, shot and cast detection is just less sharp (the *Fast motion* setting then does nothing). |
| **Liquid Glass look** | watchOS 26 (Series 6 or newer, SE 2nd gen or newer, any Ultra) and iOS 26 (iPhone 11 or newer). Older systems get the classic look with the same functions. |
| **iPhone** | iPhone XS / XR or newer with **iOS 17** or newer. Bluetooth for the action cameras. |
| **Action cameras** | DJI Osmo Action 5 Pro and GoPro HERO9 Black or newer (Open GoPro over Bluetooth). Test version. |
| **To install** | A Mac with **Xcode 26** and a free Apple account (the app is not in the App Store). With a free account it must be reinstalled from Xcode every 7 days. |
| **Video editor** | AVM Swift 1.7.146 or newer (Mac, Apple silicon, macOS 14+), or AVM Windows / Linux 1.7.146 or newer. |

## Share with friends (TestFlight)
With a paid Apple Developer membership: see **[TESTFLIGHT.md](TESTFLIGHT.md)** – double-click *Prepare for TestFlight.command* once, then **Upload to TestFlight.command** for every new version (builds and uploads by itself), send your friends the public link: **https://testflight.apple.com/join/HrXmQtbV** (every upload is added to the Friends group and sent to Apple's beta review by itself).

## Build and install (Xcode 26, Mac)

1. Open `AVMTracker.xcodeproj`.
2. Select the project › each target (**AVMTracker** and **AVMTrackerWatch**) › *Signing & Capabilities* › choose your Team. A free Apple ID works (apps then need re-installing every 7 days); a paid account doesn't expire. If Xcode says the bundle id is taken, change `fi.osku.avmtracker` in both targets (the watch one must stay `<iPhone id>.watchkitapp`, and update `WKCompanionAppBundleIdentifier` in the watch target's build settings).
3. Scheme **AVMTracker** › your iPhone › Run. The watch app installs with it (or run scheme **AVMTrackerWatch** on the watch directly).
4. First start on the watch asks for Health, location and motion. On the iPhone, allow Health, and location **Always** (so the watch can start the iPhone compass with the app closed).

If the project won't open, `brew install xcodegen` and run `xcodegen` in this folder (it rebuilds the project from `project.yml`).

## On the watch

Start screen: **Airsoft** (team colour from Settings), Fishing, Walk. While recording, swipe up/down (or turn the crown):

1. **Main** – time, heart rate (colour = zone), round, distance, wrist shots, and the quick marker button (default Highlight; double tap presses it).
2. **Markers** – GAME ON / GAME OVER (start/end round) and Hit, Kill, Highlight, Note.
3. **Map** – your route.
4. **Sync clock** – before or after filming, point the camera at it for a second.
5. **Controls** – Pause, End, Lock screen (water lock: stops rain/gear taps; turn the crown to unlock).

Ending saves the workout and route to Health and sends the session to the iPhone. **Settings:** team, max HR, GPS (every second / battery saver), iPhone compass on/off, wrist shot detection and sensitivity, quick-button marker.

## Team games (1.27.0)

Share finished games with everyone on the same team code, and download theirs for your video editor: a game's page › **Share with team**, and ⋯ › **Team games** to download (to iCloud Drive › AVM Tracker › Team games, or anywhere with the share sheet). AVM Swift / Windows / Linux 1.7.152 use them as teammates (route, heart rate, dot on the map). Shared games come off after 60 days.

## Suomeksi / Finnish (1.25.0)

iPhone › ⋯ › Settings › **Language**: System, English or Suomi. The watch follows the iPhone. Restart the app after changing it. The texts live in `Shared/Localizable.xcstrings` and `TV/Localizable.xcstrings` (Xcode's String Catalog editor).

## Team map (1.21.0)
See your teammates on the watch while you play. iPhone › Settings › **Team map**: switch on *Share with my team*,
type your name and a team code (or tap *New* and share it) – everyone with the same code sees each other. During
a game the watch's **Team** page (swipe down from the map) shows a radar: you in the middle facing up, teammates as
coloured dots, the nearest with distance and clock direction. They show on the Map page too, next to your route (1.21.1), and afterwards in the video editor: AVM Swift / Windows 1.7.150 add your teammates' paths to the HUD's map (1.22.0). Needs mobile data and iCloud on the iPhone; your
position is taken off when the game ends. Check the game's rules – some games don't allow live positions.

## Without an Apple Watch: Garmin and chest straps (1.24.0)
iPhone › ⋯ › **Game on iPhone only (Garmin / no watch)**. The iPhone records the route and facing; heart rate comes over
Bluetooth from a Garmin watch with *Broadcast Heart Rate* on (fēnix 8 Pro: hold the middle-left button › Watch Settings ›
Health & Wellness › Wrist Heart Rate › Broadcast Heart Rate) or a chest strap. Big buttons for rounds and markers;
Team map and AVM Live work as with a watch. No wrist shots (those need the Apple Watch).

## Pings (1.33.0)
With Team map on, the watch's Team page has a yellow button: **Contact**, **Need help** or **Regroup**. Teammates' watches
buzz and show who sent it, how far and which way (*80 m · 2h*), and the symbol stays on their radar for 2 minutes.
The iPhone-only game screen has the same buttons. Needs the CloudKit fields `ping`, `pingAt`, `pingLat`, `pingLon` on `TeamPos`
in production (TESTFLIGHT.md › CloudKit schema).

## iPhone team map (1.34.0)
⋯ › **Team map** (also from the Live view and the iPhone-only game): you, your teammates and the calls on a satellite map.
Tap the map to mark a spot as **Enemy**, **Contact**, **Go here**, **Regroup** or **Need help**; teammates' watches buzz and
show it (alert, radar and Map page) for 2 minutes. Same iCloud fields as the pings – nothing new to deploy.

## Lock screen and game card (1.33.0)
**Live Activity:** while the watch records, the lock screen and Dynamic Island show the round/game time, heart rate, kills,
hits and shots. iOS starts it only with the app open, so open AVM Tracker once during the game. ⋯ › Settings › *Game on the lock screen*.
**Game card:** a game's page › *Share game card* – one 1080 × 1350 picture with the route on the satellite map, the numbers and the heart-rate line.

## AVM Live on Apple TV (1.23.0)
For people at home: the AVM Live app on an Apple TV follows a team code and shows the players live on a satellite map,
the kuulaportti.fi game they are at, and – for players who switch on *Show me on AVM Live* in iPhone › Settings › Team
map – their heart rate, shots, kills, hits and round. Needs Team map on in the players' iPhones.

## Themes (1.20.0)
Four looks for the watch's first game page, each with its own layout – Glass, Tactical, Tiles (lightest
on the battery) and Night ring (dim red for night games). Watch › Settings › Theme, or iPhone › Settings › Watch theme.

![Glass, Tactical, Tiles, Night ring](docs/screenshots/watch-themes.jpg)

## Shots by ear, gun teaching (1.19.0)
The watch's microphone listens for the crack of your shots (nothing is recorded or saved). Settings › Guns:
**Hear shots** on, then **Teach a gun…** – name it, fire about 10 shots, and the watch learns how loud it is at
your wrist and whether it kicks. An HPA is then counted from its sound, a gas blowback from sound + kick, and
other players' shots and bumps are left out. Keep several guns and tick the one you play with.

## Round timer and Siri (1.19.0)
*“Hey Siri, round timer 40 minutes in AVM Tracker”* – starts the timer (and GAME ON if no round is going).
*“Time left in AVM Tracker”*, *“Stop round timer in AVM Tracker”*. The big clock counts down, the watch buzzes at
5 and 1 minutes left, ticks the last 10 seconds and buzzes three times at zero. Without Siri: Controls › Round timer
(Digital Crown), or Settings › Round timer gives every round the same length.

## Cameras from the watch (1.19.0)
Controls › **Cameras** shows the cameras the iPhone has connected: Record / Stop and HiLight from your wrist.
The Highlight marker also puts a HiLight on GoPros (Settings › Highlight → cameras).

## On the iPhone

- **iPhone compass** card on top. It starts with the watch. Put the phone **upright in a chest pouch** (screen in or out, either works). Walk normally at the start so it learns its forward direction. If it asks, move the phone in a figure 8 to calibrate the compass.
- Sessions arrive by themselves. Tap one for the map, chart, rounds and markers.
- **Export for the video editor** (share sheet / AirDrop):
  - **Apple Health style export.zip** – AirDrop it to the Mac: AVM Swift picks up `export.zip` in Downloads by itself (heart rate, route, steps, energy; from 1.36.0 also floors, effort, noise level, blood oxygen, heart-rate variability and running speed for the editor's *Health meters*). Works with the Windows/Linux and Python apps too, like a normal Health export.
  - **GPX with heart rate** – for AVM's “Choose GPX” (it reads the heart rate from the GPX), and other tools.
  - **AVM package (.zip)** – everything (see FORMAT.md), including facing direction, markers, rounds and wrist shots for a future AVM import.
- **Statistics** (chart button): totals, kills and hits, records, fields and months over all your games.
- ⋯ › **Import from Health** turns older Workout-app games into sessions. **Refresh heart rate from Health** re-reads a session's heart rate.

## Shortcuts and widgets

**Shortcuts app (iPhone):** *Export AVM Session* (choose the type; gives the file, so add *AirDrop* or *Save File* after it), *Get Last Game*, *Find kuulaportti Game*, *Start / Stop iPhone Compass*. Example after-game shortcut: Export AVM Session (Apple Health style export.zip) → AirDrop to your Mac – AVM Swift picks it up from Downloads.

**Shortcuts on the watch:** *Start Airsoft*, *Add Marker*, *Start or End Round*. On an Ultra: Settings › Action Button › Shortcut › pick one (e.g. Add Marker = Highlight). Siri works too: “Mark it in AVM Tracker”.

**Widgets:** on the iPhone home or lock screen add *Last game* and *iPhone compass*. On the watch face (or Smart Stack) add *AVM Tracker*: it opens the app and shows the running game and round time.

If Xcode shows a signing error about App Groups the first time: select the target › Signing & Capabilities › App Groups and tick `group.fi.osku.avmtracker`.

## kuulaportti.fi names

When a session reaches the iPhone, the game you played is looked up on kuulaportti.fi from where (GPS) and when you recorded, and the session is named after it – “Häämäki – Häämäen lauantaipelit”. If you were on the sign-up list your side is saved too. A day without a listed game gets the field's name. Change or turn this off in Settings (⋯ › Settings › kuulaportti.fi); “Find the game again” is on each session's page. Your own rename (pencil) always wins.

## Straight to AVM Swift (iCloud Drive)

On the iPhone: Settings › AVM Swift on the Mac › Folder – make a folder called **AVM Tracker** in iCloud Drive and choose it (once). Each finished game is saved there as a zip. AVM Swift on the Mac watches iCloud Drive › AVM Tracker and uses the game whose time matches your clips. No iCloud capability is needed, so a free Apple developer account works.

## Live view

Open the iPhone app during a game (heart-line button, or tap the “Recording now” banner): heart rate with a 15-minute line, game and round time, wrist shots, energy, distance, GPS accuracy, markers, the route and the iPhone compass – live from the watch while the phone app is open and nearby.

## Indoor games

Pick **Airsoft indoor** on the watch. GPS takes one rough fix for the game's name and then turns off. The path is worked out from your steps and the direction you face (the iPhone, if it records, gives the steadiest direction), with floors from the barometer. It drifts a few metres a minute, so it works for a mini-map on the hall's floor plan but isn't exact to the metre. Action moments (sprints, pushes, shot bursts, heart-rate spikes, quiet spells) need no GPS and work indoors and outdoors.

## Faster GPS

Apple Watch and iPhone GPS give one position per second – there is no setting for more. Exports fill in 10 points per second between fixes along a smooth curve (`track_10hz.csv`, and the GPX by default), so the map moves smoothly on video; points marked `fix = 1` are real GPS fixes.

For more real fixes per second, pair an external Bluetooth GPS receiver (e.g. Garmin GLO 2) with the iPhone and keep the iPhone compass recording on (it starts with the watch); every fix it gets is saved and used for the route.

## Tips

- **Even better heart rate:** pair a chest strap (Polar H10 / Garmin HRM) with the watch (Settings › Bluetooth). Workouts then use the strap: a reading every second and no lag when you sprint with a rifle.
- Battery: a 4-hour game with GPS every second uses most of a Series watch's battery; Ultra lasts much longer. Use *Battery saver* GPS for long days on a Series watch.
- Wrist shots only see recoil: good with gas blowback rifles, weak with HPA/AEG.
- Watch on the support-hand wrist catches more recoil than on the trigger hand.

## Project layout

```
Shared/   log format + parser, analysis, route smoothing, heading fusion, recoil detector, exporters (Foundation only)
Watch/    watchOS app
iOS/      iPhone app
Config/   entitlements and Info.plist keys
```

Version shows in both apps. Bump `MARKETING_VERSION` and add a CHANGELOG entry for every change.


## Uploading without the Xcode sign-in (1.34.2)

*Upload to TestFlight* can use an App Store Connect API key instead of the Apple account signed in to Xcode, which expires now and then.

1. App Store Connect › Users and Access › Integrations › App Store Connect API › Team Keys › **+**. Name it e.g. *AVM upload*, access **Admin** (needed so the script can also make signing certificates), Generate.
2. **Download API Key** – Apple allows this only once. Put the file (`AuthKey_XXXXXXXXXX.p8`, keep the name) in `~/.appstoreconnect/private_keys/`.
3. Copy the **Issuer ID** shown above the keys list into `~/.appstoreconnect/issuer.txt`.

The script then says "Signing in with the App Store Connect API key …". Keep the key private; it is outside the project, so it is never published with it. To stop using it, revoke it on the same page.
