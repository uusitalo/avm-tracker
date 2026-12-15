# Changelog

Every change bumps `MARKETING_VERSION` (and `CURRENT_PROJECT_VERSION`) in the
project and gets an entry here. The version shows in both apps (watch: start
screen and Settings; iPhone: top left of the list and Settings).

## 1.36.3 – 2026-12-15

- **Wrist shots, wrist motion and altitude are now written at the right time.** On the game day 13.12. the watch wrote every wrist shot about 2 h 22 min too early (on a teammate's watch 2 h 3 min), so the shots never lined up with the videos. Altitude was stamped 26 years off.
  - Why: the wrist sensor and the barometer keep time with clocks of their own. The watch worked out the gap to the real clock once, when the app opened, and trusted it from then on. By game time that gap was wrong. The barometer's clock also counts from a different year than the wrist sensor's.
  - Now the watch **measures the gap from the readings themselves, all through the game**, separately for the wrist sensor and the barometer. If a sensor's clock falls behind in the middle of a game, the gap is set anew within a few seconds.
  - Heart rate, GPS, steps, rounds and marks were never affected – they use the normal clock.
- This also mends two things that depend on the shot's time: leaving out the jolt of a **tap on the screen** (not counted as a shot), and pairing a wrist kick with the **sound of the shot** when the microphone is on.
- The log says when a sensor's clock was set (`sensor-clock`), and how far off the old way would have been – so the next game's file shows whether this was the whole story.
- Games recorded before this version keep their wrong shot times in the file. AVM Swift 1.7.178 leaves such shots out instead of counting them in the wrong clips.
- Nothing new to see on screen.
- Build 90.

## 1.36.2 – 2026-12-14

- **A long press can no longer end the whole recording by accident.** On 13.12. a game was ended and saved 13 minutes in, and the next two hours were not recorded – so no heart rate for most of the videos. Holding the big button for five seconds ended the whole game when no round was running, and a sleeve or a glove resting on the screen can hold a button too.
  - Now the hold only **asks**: *End & save?* with two buttons, **Keep recording** (the big one) and **End & save**. Only a separate tap on *End & save* ends the game. The question ignores touches for the first second, so the finger (or sleeve) that held cannot answer it, and with no answer in 12 seconds the recording simply goes on.
  - Ending a **round** by holding works as before. So does the *End* button on the Controls page (tap, 5-second count with Cancel).
- **The watch buzzes three times when a game ends**, so an end you did not mean is felt on the wrist.
- **The log now says what ended a game**: the hold, the End button, or watchOS itself (for example when another workout is started on the watch). Next time a game ends by surprise, the reason can be read from the file.
- Tip: the *Lock* button on the Controls page (water lock) turns the touch screen off for the whole game – turn the crown to unlock.
- In Finnish too.
- Build 89.

## 1.36.1 – 2026-12-14

- **Your own camera is the default.** A camera you connect once has been saved under *My cameras* since 1.35.8. Now:
  - **The app looks for your saved cameras as soon as it opens** and connects them by itself – no need to go to the Action cameras page. On/off: Action cameras › *Connect my cameras when the app opens* (on to start with). It makes no "turn Bluetooth on" pop-up when Bluetooth is off.
  - **The first camera you save is the default**, marked *DEFAULT*: always first in the list, on the iPhone and on the watch. With several cameras of your own, change it from a camera's ⋯ › *Make this the default*.
  - **Other people's cameras stay out of the way.** Once you have a camera of your own, the others nearby are behind one row, *Show other cameras nearby (5)*, instead of filling the page.
- **The easy way to save yours:** at home, with only your own camera on, open Action cameras, press *This is my camera – connect* and allow it on the camera. From then on it is found by itself at the field, however many of the same model are around.
- In Finnish too.
- Build 88.

## 1.36.0 – 2026-12-14

- **More health data for the video's Health meters.** A game now carries everything the Watch measured, not only heart rate, steps, energy and distance:
  - **Floors climbed** – counted by the Watch's step sensor during the game (on a watch without it: from the barometer, one floor for every 3 m gained).
  - **Effort (MET), noise level, blood oxygen, heart-rate variability and breathing rate** – read from Apple Health when the game ends. The Watch decides itself when it measures these: effort comes all through a game; noise level needs *Environmental Sound Measurements* on (Watch › Settings › Noise); blood oxygen and heart-rate variability are taken now and then, mostly when your arm is still (a reading from up to an hour before the game counts too); breathing rate only while you sleep, so a game hardly ever has it.
  - **Running speed and stride length** – from the tracker's own GPS and step rhythm, whenever you run (140+ steps a minute and 6.5+ km/h).
  - **Running power, ground contact time and vertical oscillation** – the Watch makes these only in a workout recorded as an *Outdoor Run*. A game is saved as a hike, so these stay empty; if Health has them for the time of the game, they are taken along.
  - **Temperature and humidity** – taken along when the workout itself carries a weather note (Apple's Workout app writes one; for games imported from Health this now comes through).
- **The Watch asks once more for Health access** when the next game starts, for the new readings. Anything you leave off is just left out.
- **iPhone:** a game's *Refresh heart rate from Health* now also brings the readings above that reached Health after the game ended, and *Import from Health* takes them along for older workouts.
- **Export:** the readings are in `apple_health_export/export.xml` as the same records Apple's own export uses, so the video editors show them without an update, and in a new `health.csv`. The log has a new `hx` line and `floors` in the `ped` line (FORMAT.md).
- Elevation was already there (the route's height), as were steps, energy and distance. If a video shows *no data* for those, the game's export has not been loaded into it.
- Build 87.

## 1.35.9 – 2026-12-14

- **Watch Team radar: zoom.** **+** and **−** on the left of the radar change its range in steps: 50, 100, 200, 400, 800 m, 1.6 km and 5 km. The range is shown top right with an *AUTO* lamp: lit, the radar picks the range that fits everyone, as before; tap it to switch between that and holding the range shown. The watch remembers your choice.
- **Teammates outside the range** are shown as a hollow dot on the rim, in their direction.
- **Bigger radar on small watches.** With three teammates listed, the radar used to shrink to a thumbnail on a 40 mm watch. Now the radar gets the room and the list shows as many names as fit under it – nearest first.
- The range label, which was hidden under the yellow call button, is now visible.

## 1.35.8 – 2026-12-14

- **Finding your own camera in a crowd.** When many people have the same camera, the list used to be a row of look-alike names. Now:
  - **Nearest first, with signal bars.** The list is ordered by signal strength and updates live. Hold the phone right against your own camera and it comes to the top with full bars and a *NEAREST* tag.
  - **My cameras.** A camera you have connected once is kept in its own group at the top with a star, and connects by itself as before. It is listed there even before it is found (*Not found yet – is it on?*).
  - **Your own names.** Give a camera a name – *Helmet*, *Gun* – from the ⋯ button. The camera's own name stays visible underneath.
  - **Off = grey.** A camera that stops answering during a search goes grey (*No signal now*). Not sure which one is yours? Turn yours off and see which row goes grey.
  - **A question before a likely mistake.** Connecting to a camera with a weak signal, or to one that is not the nearest, first asks *Is this really your camera?*
  - **DJI code check.** While waiting for the camera, the app now says plainly: your camera's screen shows this code – if your camera shows nothing, it is someone else's, so cancel. There is now a *Cancel* button while connecting.
  - **Not my camera – forget it** (⋯ button) for a camera connected by mistake, so the phone never connects to it by itself again.
  - **Shorter list.** Only the three nearest of other people's cameras are shown; *Show all* opens the rest. Each new search starts with a fresh list.
- **The watch's camera count** now counts your own cameras, not every camera nearby.
- The Bluetooth log on the cameras page is closed by default; tap it to open.

## 1.35.7 – 2026-12-14

- **iPhone Team map: zoom buttons.** **+** and **−** on the right edge of the map – each press shows half or twice as much. Pinching with two fingers still works too.
- **Team map keeps your zoom.** The map now keeps following you at the zoom you chose, with the buttons or by pinching. Before, a pinch stopped the map from following you, and when it came back to you after 20 seconds it forgot your zoom. The map's own location arrow still gives Apple's normal following.

## 1.35.6 – 2026-12-13

- **Watch map: zoom.** Two buttons on the right edge of the map – **+** closer, **−** further, in seven steps from about 80 metres across to the whole town. One more press of − shows the *whole route* at once. The map still keeps you in the middle as you move, and the watch remembers the zoom you chose. (The Digital Crown still changes the page, so the zoom is on buttons.)

## 1.35.5 – 2026-12-13

- **The start count on the iPhone too:** GAME ON in *Start on iPhone* now counts *1 · 2 · 3* and shows the ARM logo – *ARM:ed* – as the round starts, like on the watch. Tap during the count to cancel. Turn it off in Settings › Game on iPhone › *Start countdown*.
- **Watch: no false ARM:ed.** If you pressed GAME ON in the first second of a session, before the watch was really recording, the count ran and showed ARM:ed although no round started. Now the watch gives a short "no" buzz instead; press again a moment later.
- **Watch: the hold-to-end countdown** has a plain black background and an angled Cancel button, like the start count.
- **Finnish on the iPhone:** the mark buttons in the iPhone game (Kohokohta, Tappo, Osuma, Muistiinpano), the Live page's tile titles, the period picker in Statistics and the heart-rate zone names (Lepo, Alue 1…) are now translated.
- **Behind the scenes:** the upload script now also puts the Apple TV build in the Friends group and sends it to Apple's beta review.

## 1.35.4 – 2026-12-13

- **GAME ON counts you in:** starting a round now counts *1 · 2 · 3* big on the watch and then shows the ARM logo – *ARM:ed* – as the round starts. Tap during the count to cancel. Turn it off in the watch's Settings › Game › *Start countdown*.
- **New watch theme *Tech*, now the default:** graphite and orange like the menus – the clock, your heart-rate zones, and heart rate and distance on angled plates. If you never chose a theme you get Tech; if you picked one (Glass, Tactical…) it stays.
- **New watch theme *Matriarkka ARM*:** black and ARM's cyan, the ARM logo beside the clock, cards in the logo's bracket frame and a cyan GAME ON.
- **Night ring fixes:** the big button's text is white on dark red again (it was black and hard to read), and GAME ON is dim red instead of bright green, to save your night vision.
- **Big button with a team colour:** icon and text now always have the same colour – white on dark colours, black on bright ones.
- **The rest of the watch in the new look:** team switcher, round history, controls (Pause / End / Lock, round timer, cameras), camera and teammate alerts, the summary after a game and the hold-to-end countdown are now angled plates with instrument-style numbers.
- **Watch face complication:** shows the app's GPS pin instead of the old crosshair, with instrument-style text.
- **iPhone in the new look:** the game list, game details, stats, live, cameras, import, team games and settings now match the menu page – dark graphite, angled plates, orange accents.
- **Apple TV (AVM Live):** new icon and top-shelf picture with the GPS pin.
- **Finnish:** about 45 texts that were still in English are translated, including the theme names and descriptions.
- **Behind the scenes:** the notes testers see in TestFlight no longer include web-page or tooling items; uploads send the build to Apple's beta review before adding it to the Friends group.
- **Web page:** new watch pictures (Tech, the start count, ARM:ed, controls, all themes including Matriarkka ARM).

## 1.35.3 – 2026-12-11

- **New app icon:** a big orange GPS pin on graphite, with the AVM house and heartbeat inside its head. Same icon on the iPhone, the watch and the small logo inside the apps.

## 1.35.2 – 2026-12-10

- **Watch game page in the new look:** in the Tactical and Tiles themes the heart rate, distance and shot cards are now angled dark plates with a colour stripe and instrument-style numbers. The big button (GAME ON, Highlight…) is a hard angled plate instead of a glass bubble. The Glass theme keeps its glass look.

## 1.35.1 – 2026-12-10

- **Watch start screen on small watches:** long names such as *Airsoft indoor* now shrink to fit instead of being cut off. The small heading above the buttons reads *// MODE*.
- **Web page:** new pictures of the iPhone menu page, the watch start screen and the watch markers page in the new look.

## 1.35.0 – 2026-12-10

- **New, harder technical look for the menus.** Buttons are now angled dark metal plates with a colour stripe, instrument-style numbers and the AVM orange as the main colour.
- **iPhone: the menu is its own page.** The square button at the top right opens it (the ⋯ drop-down is gone). Big orange *Start on iPhone* plate, then numbered plates for Team map (shows how many teammates are live), Team games, Cameras, Live (shows when a game is recording), Stats (how many games), Import from Health and Settings.
- **Watch start screen:** Airsoft is a big orange plate (your team's colour when you have chosen a team); Indoor and Walk are dark plates below it.
- **Watch game controls:** GAME ON / GAME OVER is a solid green / red plate; Kill, Hit, Highlight and Note show their counts as big digital numbers (05, 02…) and flash when pressed.
- **Watch settings** are grouped: Unit, Sensors, Guns, Game and Power, each setting on its own plate.

## 1.34.5 – 2026-12-10

- **Live view with the watch's battery saver on.** Before, battery saver sent nothing live to the iPhone, so the Live view went on showing the previous game as *Ended* while a new one was running. Now the watch still sends every 30 seconds with battery saver on (every 2 seconds without), and the Live view shows the game that is running.

## 1.34.4 – 2026-12-10

- **Live view's map keeps up.** It follows you every few seconds and also shows the iPhone's own position (the blue dot), so it moves even when the watch's route pauses. When the watch's route hasn't arrived for a while, the map says how old it is.
- **Long games:** the watch no longer sends the whole route at once to the iPhone – after about an hour it became too big and was dropped, and the Live map stopped updating.

## 1.34.3 – 2026-12-10

- **Team map: two calls at once.** A call you put on the map (*Enemy*, *Go here*…) now stays when you send *Contact*, *Need help* or *Regroup* where you are – your team sees both, so they still know where you were heading. A new call replaces only the one of the same kind (on the map, or where you are). Each has its own *Remove*. Teammates need this version to see the second call.
- **Team map comes back to you.** After you move the map away by hand (or tap a teammate or a call), it follows you again after 20 seconds – not while you are marking a spot. Only zooming keeps it where it is.

## 1.34.2 – 2026-12-09

- **Fishing is hidden.** The watch's start screen no longer offers *Fishing*, and its settings section is gone from the watch's Settings. Fishing recordings you already have still open as before.
- **Upload to TestFlight can sign in by itself** with an App Store Connect API key (kept in your home folder, in `~/.appstoreconnect`), so the Xcode sign-in no longer has to be renewed. Without the key it works as before.
- **New web page** (docs/index.html): a product page with the team map, watch, game card, features, Garmin and the beta.
- **AVM Tracker for Garmin – first version** (`Garmin/` folder, a Connect IQ app): game time, kills, hits, highlights, rounds, heart rate and GPS on a Garmin; saved as a Garmin activity with the markers in the .FIT file. How to build it: `Garmin/README.md`.
- Build 73.

## 1.34.1 – 2026-12-09

- **Cleaner maps.** Fishing spots, shops and other places are no longer shown on any map: the watch's Map page, the iPhone's Live view, the game replay map and the TV. The Team map already hid them.
- Build 72.

## 1.34.0 – 2026-12-09

- **iPhone: Team map.** A satellite map with you, your teammates (team colour, initial, which way they face; faded when their position is over 30 s old) and the team's calls. Teammates have a cone showing which way they face and a name tag; across the top is the team with how far and which way each one is (tap to find them). Calls are coloured map pins that pulse while new, with who sent them and when. Everyone using your team code is shown, in the colour of the side they chose – the ⓘ button explains; to see only your side, use a code only your side knows. Open it from ⋯ › **Team map**, from the Live view's map button, or on the iPhone-only game screen (*Team map – mark enemy*). The screen stays on while it is open.
  - **Tap the map to mark a spot**, then choose **Enemy**, **Contact**, **Go here**, **Regroup** or **Need help**. It shows how far the spot is from you. Your teammates' watches buzz and show it big – who, what, how far and which way – it is on their Team radar and now also on the watch's Map page, for 2 minutes. *Remove* takes your call off the map early.
  - Without tapping the map, *Contact*, *Need help* and *Regroup* are sent where you are, as before.
  - A teammate's new call buzzes the iPhone and shows at the top of the map; tap it to zoom there.
  - Uses the same iCloud fields as the pings in 1.33.0 – no new iCloud update needed beyond that one. A newer call from you replaces your earlier one (one call per player at a time).
- **Watch:** the new calls *Enemy* (purple binoculars) and *Go here* (blue flag) show on the Team radar, the Map page and the big alert. The watch's own ping button still sends Contact, Need help or Regroup where you are.
- In Finnish too.
- App build 71.

## 1.33.0 – 2026-12-09

- **iPhone: the game on the lock screen and in the Dynamic Island (Live Activity).** While the watch records: the round's time (or the game's), heart rate in its zone colour, kills, hits and shots, the round number, and *Paused* / *Game over*. The clocks run by themselves; the numbers follow the watch (kills, hits and rounds at once, the rest every few seconds). Tap it to open the Live view. iOS lets an app start one only while it is open, so open AVM Tracker once during the game (or have it open when the game starts) – it then stays until the game ends and shows the final numbers for 15 minutes. Also for a game on the iPhone only. On/off: ⋯ › Settings › *Game on the lock screen* (on to start with).
- **Pings to the team (Team map).** On the watch's Team page, the yellow button sends **Contact**, **Need help** or **Regroup** with where you are. Your teammates' watches buzz (Need help buzzes harder) and show it big on whatever page is open – who, what, how far and which way (*80 m · 2h*) – and it stays on the radar as a coloured symbol for 2 minutes. The same three buttons are on the iPhone-only game screen (Garmin players), which also shows the newest ping.
  - **Needs a one-time iCloud update:** the ping travels in the team-map record, which gets four new fields (`ping`, `pingAt`, `pingLat`, `pingLon`). See TESTFLIGHT.md › *CloudKit schema*. Until then positions are shared as before and the iPhone's Team map status says *Pings need the iCloud update*.
- **Share a game as one picture.** A game's page › **Share game card**: a 1080 × 1350 picture (Instagram's portrait size) with the route on the satellite map in heart-rate colours, kills and hits where they happened, start and finish, the name, date and field, kills, hits and shots big (fishing: fish, bites, kcal), time, distance and heart rate, the heart-rate line with the rounds and every kill and hit on it, the time in each heart-rate zone, and the team colour. Straight to the share sheet (Instagram, WhatsApp, Photos, AirDrop); a copy stays in Files › AVM Tracker › Exports.
- **Watch: new look for the end of the game.** Kills, hits and shots big at the top (fishing: fish, bites, casts), then time, distance and average/max heart rate, the game's heart-rate line with the rounds shaded and every kill and hit on it, and the zone bar. Battery and the other small numbers are under *Details*.
- **Watch map:** the route is coloured by your heart rate along the way (not one colour for all of it), with a dark edge so it shows on any ground; kills and hits are pins where they happened, the start is green, and the kill/hit count sits at the top.
- **Watch: camera warnings.** If an action camera stops recording by itself, or drops out (*Camera lost – 1 of 2 still connected*), the watch buzzes twice and shows it big in red on whatever page is open, with the likely reason (too hot, battery empty, card full) – until you tap it. Running low gets one orange note: camera battery under 15 %, under 10 minutes of card left, or too hot. The cameras are now checked all through the game (every 5 s), not only while the first page or the controls are on screen. A stop you press on the watch yourself is not a warning, and a single odd answer is checked again 3 s later before warning.
- **Watch marker buttons are bigger:** large icon and the count as a big number on the button, and the button flashes in its colour when pressed – easy to hit with gloves and to see that it registered.
- The game page's big numbers (*time*, *avg bpm*, *distance*) are in Finnish too.
- In Finnish too.
- App build 70.

## 1.32.0 – 2026-12-09

- **Watch: old games leave the watch by themselves.** A game the iPhone has had for 14 days is removed from the watch, so the watch no longer fills up over a season (a game with the fast wrist sensor is many megabytes). Games the iPhone does not have, and the one being recorded, are never removed. Swipe left in Sessions still deletes one by hand.
- **Watch: a warning if the game stops saving.** If the log can't be written (watch storage full), a red *Not saving – watch storage full?* shows on the recording pages and the watch buzzes once. What could not be written is kept and tried again, and the warning goes away when it saves again. Before, it failed silently.
- **Watch: a failed send to the iPhone is tried again by itself** after 1, 2 and 4 minutes (before, only the next time the app was opened). If it still fails, Sessions shows *Not sent – tap to retry*.
- **iPhone: a game sent again from the watch no longer wipes the iPhone's extra data.** Before, the watch's copy replaced the iPhone's, and the iPhone compass data merged into the game (and the kuulaportti.fi name) were lost for good. Now everything only the iPhone's copy has is kept. If the iPhone already has all of it, it just says *“…” is already on the iPhone*: no second team share, iCloud copy or kuulaportti.fi lookup.
- **iPhone: the messages at the bottom of the game list are in Finnish too** (*Received … from Apple Watch*, *Shared with your team*, *Sent for AVM Swift*, kuulaportti.fi, Health import). They were always in English.
- iPhone: deleting a game also removes its cached summary.
- The Sessions list's status (*On iPhone*, *Sending…*, *Not sent*) and the *Workout not saved to Health* / *Health access* messages are now in Finnish too (they were always in English).
- Xcode: the *AVMTrackerWatch* scheme works again (it pointed at old target ids, so it showed twice and could not build), and new unit tests (*AVMCoreTests*, ⌘U in the AVMTracker scheme) check wrist-shot detection, the log format, the log writer, the GPS smoothing and the merge of a game sent again.
- App build 69.

## 1.31.0 – 2026-12-03

- **Watch › Settings › Double-tap screen: choose what it does.** It was on/off for Highlight; now pick **Off, Hit, Kill, Highlight, Note** or **Big button** (the same as the big button: GAME ON between rounds, your quick marker in a round, Fish! when fishing). The chosen marker's symbol shows big for a moment. Your old setting carries over (on = Highlight, off = Off). Handy on watches without Double Tap with the fingers (Series 8 and older, SE).
- In Finnish too.
- App build 68.

## 1.30.2 – 2026-12-03

- **AVM Live keeps the Apple TV awake.** With no one touching the remote, the Apple TV went to its screen saver and then to sleep; now it stays on while AVM Live's map is on screen (back to normal when you leave the app).
- **Closer zoom on the team:** about 200 m across at the least (was about 450 m), with less empty room around the players.
- App build 67.

## 1.30.1 – 2026-12-03

- AVM Live: the ARM pop-ups are always on – the *Show new products from ARM* switch was taken away (as asked).
- App build 66.

## 1.30.0 – 2026-12-03

- **AVM Live: new products from ARM as a pop-up.** Like AVM Swift's product notification: a glass card slides in at the lower-left corner – the product photo, *NEW AT ARM*, the name and the price – for 8 seconds, one product every 3 minutes (the first a minute after opening), in turns.
  - The Apple TV finds them by itself: every 6 hours it reads the ARM shop's public product list (verkkokauppa.matriarkka.fi), and each product it has not seen before is read (name, price, picture). The first time it shows the five most recently changed products. Products stay in the turn for 30 days.
  - Only ARM for now (Atom Airsoft not on the TV).
  - On/off: AVM Live › Change › *Show new products from ARM* (on to start with).
- In Finnish too.
- App build 65.

## 1.29.0 – 2026-12-03

- **AVM Live (Apple TV): a new, more modern look with smaller text.** The map fills the whole screen; the players are in a floating glass panel on the right (Liquid Glass on tvOS 26, frosted glass before), and a small *● LIVE · code · players* badge sits in the top-left corner. Each player is a compact card: team-colour dot, name, heart rate in a zone-coloured pill, watch battery, a round chip, and three small tiles for shots, kills and hits. Everything shown before is still there; the map now fits the players in the part the panel does not cover.
- App build 64.

## 1.28.3 – 2026-12-03

- **Watch: the pages scroll from the big button again – for good.** The GAME ON / Highlight / Fish! button still held on to a swipe that started on it. The button now has no gesture of its own: the hold-to-stop (5…0) reads the button's own pressed state, which watchOS lets go of the moment your finger starts to swipe. The marker tiles (Hit, Kill, Note…) no longer use the "interactive" glass that could also keep a swipe. Same look and same functions.
- App build 63.

## 1.28.2 – 2026-12-03

- **AVM Live (Apple TV) opens on the team's area.** When no one is sharing yet, the map shows where the team last played instead of all of Finland; as soon as players share, it zooms to fit them (and follows them, every 30 s or when someone joins or leaves).
- App build 62.

## 1.28.1 – 2026-12-03

- **AVM Live (Apple TV): the team-code buttons are easy to reach.** The map no longer catches the remote (it follows the players by itself), so swiping on the remote moves between the sidebar's buttons: *Change* at the top and *Change team code* at the bottom. **⏯ Play/Pause** on the remote opens the team code straight away. The *Change* button no longer breaks onto two lines.
- App build 61.

## 1.28.0 – 2026-12-03

- **Watch battery on the iPhone and the Apple TV.** iPhone › Live has a *Watch battery* tile (%, ⚡︎ while charging; yellow under 40 %, red under 20 %). AVM Live shows each player's watch battery next to their heart rate (with *Show me on AVM Live* on). In Finnish too.
- iCloud: the team record gets a `batt` field (Number). Until it is set up in iCloud, the phone leaves it out by itself and Team map works as before.
- App build 60.

## 1.27.1 – 2026-12-03

- **Routes show up on the satellite map.** The route of a calm game (resting heart-rate zone) was drawn grey and disappeared on the satellite picture. Every route now has a dark edge under it, and the resting part is white; the other zones keep their colours (blue, green, yellow, orange, red). On a game's page and on Live.
- App build 59.

## 1.27.0 – 2026-12-03

- **Team games: share your games with your team.** Everyone with the same team code (⋯ › Settings › Team map) can share a finished game and download the others':
  - On a game's page › **Share with team** (or Settings › Team map › *Share every game with the team* to share each game by itself when it ends).
  - ⋯ › **Team games**: the team's shared games, newest first, with who played, when, how long and the size. Tap ⬇︎ to download – it goes to iCloud Drive › AVM Tracker › **Team games** (and Files › On My iPhone › AVM Tracker › Team games), and the share sheet opens so you can AirDrop it to a computer, save it to Files or mail it.
  - The video editors (AVM Swift 1.7.152, AVM Windows / Linux 1.7.152) use a downloaded teammate's game as a teammate: their route with heart rate and their dot on your video's map – never as your own game.
  - Your shared games are listed under *Shared by you*: swipe left to take one off. Shared games come off by themselves after 60 days.
  - Uses the app's iCloud (record type `TeamGame`); the package is the same one you export for the video editor.
- In Finnish too.
- App build 58.

## 1.26.2 – 2026-12-03

- **iPhone › Live: the map follows you.** It used to stay where the game started and zoom out as the route grew; now it keeps your position in the middle, zoomed to about 700 m across. Drag the map to look around and it stops following; tap **Follow** to bring it back.
- App build 57.

## 1.26.1 – 2026-12-02

- **Upload to TestFlight.command** (in the AVM Tracker folder): double-click, choose iPhone + Watch, AVM Live (Apple TV) or both, press Enter – it builds, signs and uploads to App Store Connect with no clicking in Xcode. Uses the Apple account signed in to Xcode and the team from *Prepare for TestFlight*. If Apple already has that build number, type a bigger one when it asks.
- App build 56.

## 1.26.0 – 2026-12-02

- **AVM Live (Apple TV): clearer player cards.** Shots, kills and hits are always shown with their names (0 too), the round says *Waiting for GAME ON* before the first round, and the heart-rate place shows ♥ – when no heart rate is coming, with a line saying why (no game on the watch, or no sensor in an iPhone-only game). A player who shares only the location gets a note on how to share heart rate and shots. In Finnish too.
- App build 55.

## 1.25.1 – 2026-12-02

- AVM Live (Apple TV) upload fix: App Store Connect refused the tvOS app without the push entitlement (`aps-environment`), which Apple requires for tvOS apps that use iCloud. Added it; Xcode adds Push Notifications to the AVM Live App ID by itself when it signs.
- App build 54.

## 1.25.0 – 2026-12-02

- **Suomeksi – Finnish language.** Every screen on the iPhone, watch, widgets and AVM Live (Apple TV) is translated. iPhone › ⋯ › Settings › **Language**: System / English / Suomi. The watch follows the iPhone's choice. Restart AVM Tracker (and the watch app) after changing it. *System* follows the phone's own language.
- App build 53.

## 1.24.0 – 2026-12-02

- **Games without an Apple Watch – Garmin fēnix 8 Pro and others.** iPhone › ⋯ › **Game on iPhone only (Garmin / no watch)**: a full-screen game page with big buttons (GAME ON / GAME OVER, Highlight, Kill, Hit, Note), the game time and live heart rate. The iPhone records the route (GPS) and which way you face; the game is saved like a watch game (game list, kuulaportti.fi name, export for AVM Swift / Windows), and Team map and AVM Live work with it.
- **Bluetooth heart-rate sensor:** a Garmin watch with *Broadcast Heart Rate* on (fēnix, epix, Forerunner, Venu, tactix…), a chest strap (Polar H10, Garmin HRM…) or Powerbeats Pro 2. Choose it once (Look for sensors); it is found again by itself and reconnects if it drops.
- Video editors: AVM Swift / Windows 1.7.151 read Garmin **.FIT** files directly.
- App build 52.

## 1.23.1 – 2026-12-02

- **Fix: AVM Live (run from Xcode) found no one.** Apps run from Xcode used iCloud's test database while the TestFlight iPhone app writes to the live one, so they never saw each other. Now every build uses the live iCloud database.
- AVM Live: a **Change team code** button under the player list (easier to reach with the remote), and a note on what the players need when no one shows up.
- App build 51.

## 1.23.0 – 2026-12-02

- **AVM Live – a new Apple TV app** for family and friends who are not playing. Type the team code once and the TV shows, live (every 4 s):
  - a satellite map with every player sharing the code: a dot in their team colour with their initial, and their way of the last 10 minutes; the map zooms to fit everyone;
  - the kuulaportti.fi game they are at, with the place;
  - a card per player: heart rate (in its zone colour), round or between rounds, shots, kills and hits, and "last seen … ago" when a player stops sending.
- **iPhone › Settings › Team map › Show me on AVM Live (Apple TV)** (off by default): only then are your heart rate, shots, hits, kills, round and the game sent with your position. Without it the TV shows only your dot.
- The iPhone finds the kuulaportti.fi game you are at (within 5 km, from 3 h before to 1 h after it) every 10 minutes.
- New Xcode target **AVMLive** (tvOS 17+, same bundle ID as the iPhone app, so it is the same App Store / TestFlight app with Apple TV added). Icon and Top Shelf picture from the Uusitalo logo.
- App build 50.

## 1.22.0 – 2026-12-02

- **Teammates' paths in the video editor afterwards.** With Team map on, the iPhone now also keeps every teammate position it gets (about every 4 s each) in the game's log (`pmate` lines). The game's package gets one `teammate_<n>_<name>.gpx` per teammate and a `teammates.csv`. AVM Swift / AVM Windows 1.7.150 add them as friends with their route in their team colour, so the HUD's map shows them next to you and the squad list how far each one is.
- App build 49.

## 1.21.1 – 2026-12-02

- **Teammates on the Map page too:** with Team map on, your friends appear on the watch's map as dots in their team colour with their initial, next to your own route. Positions older than 30 s fade. (The iPhone now sends each teammate's real position to the watch as well as the distance and direction.)
- App build 48.

## 1.21.0 – 2026-12-02

- **Team map:** see your teammates on the watch while you play. New **Team** page on the watch (swipe down from the map): a radar with you in the middle, turned the way you face (iPhone compass in the chest pouch), teammates as dots in their team colour with their initial, and the three nearest listed with distance and clock direction (“80 m · 2h”). The radar zooms by itself (50 m … 5 km). Old positions (over 30 s) fade.
- **iPhone › Settings › Team map:** *Share with my team*, your name on the map and a **team code** (*New* makes one, the share button sends it to friends). Everyone with the same code sees each other. Off by default.
- How it works: while a game records, the iPhone puts your position in iCloud every 4 seconds under the team code and reads your teammates' back (needs mobile data and iCloud on the iPhone). Only positions from the last 2 minutes are read; yours is taken off when the game ends.
- The watch tells the iPhone your team colour, so the dots are red / yellow / blue (green when no colour).
- Privacy manifest: precise location listed (used only for Team map, not linked to you, no tracking).
- App build 47 (1.20.6 build 46 is what is on TestFlight now).

## 1.20.7 – 2026-12-02

- Same app as 1.20.6, new build number (46) for TestFlight: build 45 was uploaded as *TestFlight Internal Only*, which can't be given to external testers (the Friends group). Upload this one with **Distribute App › App Store Connect**.

## 1.20.6 – 2026-12-02

- **TestFlight upload fix:** Apple refused build 44 (error 90626 “Invalid Siri Support”) because the Shortcuts actions for the phone compass said “iPhone” in their descriptions – Apple does not allow its product names there. They now say “phone” (Start Phone Compass, Stop Phone Compass; the widget's description too).
- **GitHub page: “Get it on TestFlight” button** at the top and a *Get it on TestFlight* section (install steps). Until the public link exists they say “coming soon”; the link goes in one place (`TESTFLIGHT_URL` in the page) and both buttons switch on.

## 1.20.5 – 2026-12-02

- **Watch: the microphone is switched on in the background**, not on the screen's thread. Xcode warned that `AVAudioSession setActive` “can lead to UI unresponsiveness if called on the main thread” – starting a game (and the gun teaching) could stutter for a moment. The game log still notes `mic-on` / `mic-failed` once it has started.

## 1.20.4 – 2026-12-01

- **Ready for TestFlight** (sharing the app with friends). See **TESTFLIGHT.md**: the once-only steps, every text to paste into App Store Connect (description, review notes for Apple, privacy policy link), each-version steps and a message for your friends.
- **Prepare for TestFlight.command** – double-click, type your paid team's Team ID (and a new bundle ID only if Xcode asks). Kept in `Config/Signing.txt` and put back after every update.
- Privacy manifests (`PrivacyInfo.xcprivacy`) in the app, the watch app and both widgets, as Apple requires for uploads; no export-compliance question on each upload (`ITSAppUsesNonExemptEncryption = NO`).
- Privacy policy: `PRIVACY.md`, also on the GitHub page (`tracker/PRIVACY.md`, `tracker/privacy.html`).

## 1.20.3 – 2026-12-01

- The top bar shows just the round and its timer (▶ ROUND 3 · ⏱40); the kills / hits count (2K 1H) is no longer there – the counts are on the Markers page's Kill and Hit tiles.

## 1.20.2 – 2026-12-01

- **The camera pill no longer sits under the watch's own clock.** The top right of the screen belongs to the system clock (and the orange microphone dot), so the top bar keeps to the left and the cameras moved down: in Glass beside the big clock (above the game time), in Tactical under the clock, in Tiles under the top line, in Night ring under the ring.
- The camera pill now starts asking the iPhone even while no camera is connected yet (it could stay hidden until the Controls page was opened).

## 1.20.1 – 2026-12-01

- **The top bar on every theme, the original Glass too:** ▶ ROUND 3 · ⏱40 · 2K 1H on the left, the cameras (pulsing red dot, recording time, battery) on the right. In Glass it takes the place of the round chip.
- **The other themes redone, modern:**
  - **Tactical** – dark green with a soft glow behind the big round clock, heart rate and distance on rounded cards below.
  - **Tiles** (was Big numbers) – four big gradient tiles: time, heart rate, distance, shots. Still nothing moving – lightest on the battery.
  - **Night ring** – a thick glowing gradient ring for heart rate on a dark-red background, time / distance / shots in one capsule under it.

## 1.20.0 – 2026-12-01

- **Themes for the watch's first game page – each with its own layout.** Choose on the watch (Settings › Theme) or on the iPhone (Settings › Watch theme); the two stay in step.
  - **Glass** – the look so far: Liquid Glass over the live heartbeat line.
  - **Tactical HUD** – night-vision green head-up display with corner brackets: the clock big in the middle, heart rate, distance and shots in the corners.
  - **Big numbers** – Workout-app style rows of large numbers. Nothing moves – the lightest on the battery.
  - **Night ring** – dim red only, for night games: heart rate inside a ring that fills up to your max.
- **Cameras on the first page:** a small pill at the top right – a pulsing red dot and how long the cameras have been recording, and the camera battery (orange under 20 %). It appears when the iPhone has a camera connected; GoPros now report their recording time too.

## 1.19.3 – 2026-12-01

- **Camera stats.** iPhone › Action cameras now shows, under each connected camera:
  - DJI (from the status it sends twice a second): resolution, frame rate and stabilisation (e.g. “4K 60 · RockSteady”), video time left on the card, free card space, and a red “Camera is hot” warning. Battery as before.
  - GoPro (asked every 12 s): battery, video time left, free card space, “too hot” warning and whether it is recording.
  - Under 10 minutes of card left turns orange.
- **On the watch:** the Cameras row on the Controls page shows the lowest camera battery and the shortest card time left (orange when low) and a thermometer if a camera is hot.

## 1.19.2 – 2026-12-01

- **DJI cameras: a refused Record / Stop is handled.** The camera answered the record command with “failed (223)”. Now the app checks the camera's own status 0.8 s later: if it is recording (or stopped) as asked, it says so; if not, it presses the camera's record button the way DJI's own remote does, and tells you the result (“recording”, “stopped”, or “camera said no – check it is on the video screen with a card in”). The full reply goes to the Bluetooth log.
- Record on a DJI camera that is already recording (or Stop on one that is stopped) is no longer sent – the camera refuses those.

## 1.19.1 – 2026-12-01

- **Smoother swiping between the watch's game screens.**
  - Screens that are off screen stop drawing: the heartbeat line and the once-a-second clock pause until you swipe back (they used to keep running behind the other pages).
  - The map no longer redraws the whole route every second for every screen: it gets a light copy of the route (at most 500 points) every 5 seconds. The full route is still recorded and saved as before.
- **The game screens open at once** when you start: no “Starting…” wait – the numbers fill in as the workout starts.

## 1.19.0 – 2026-12-01

- **Shots heard by the watch's microphone.** The microphone is the sensor closest to the gun: it hears the crack of each shot, even from an HPA rifle that hardly kicks the wrist. Nothing is recorded or saved – the sound is only scanned for the sharp start of a shot. Settings › Guns › **Hear shots** (on by default; the watch asks for the microphone once).
- **Teach a gun** (Settings › Guns › Teach a gun…): name it (HPA, AEG, GBB… or your own), fire about 10 shots and the watch learns how loud it is at your wrist and whether it kicks. With a taught gun an HPA is counted from its sound, a gas blowback from sound + kick, and quieter shots (other players) and bumps without a shot sound are left out. Keep several guns and tick the one you play with.
- Without a taught gun the wrist kick counts as before and the shot's loudness is added. Loud sounds that weren't your shot are saved as `bang` for the editor.
- **Round timer** – also with Siri: *“Hey Siri, round timer 40 minutes in AVM Tracker”*, *“Time left in AVM Tracker”*, *“Stop round timer in AVM Tracker”*. If no round is going, GAME ON starts it. The big clock counts down (yellow in the last minute, red over time), the watch buzzes at 5 and 1 minutes left, ticks the last 10 seconds and buzzes three times at zero. Set one from the Controls page with the Digital Crown, or give every round a length in Settings › Round timer.
- **Action cameras from the watch:** a Cameras row on the Controls page shows the cameras the iPhone has connected, with Record / Stop and a HiLight button. The watch's Highlight marker also puts a HiLight on GoPros (Settings › Highlight → cameras).

## 1.18.6 – 2026-12-01

- **English round button: GAME ON / GAME OVER** (was PELI KÄY / PELI OHI) – on the watch's big button, the stop countdown, the iPhone's round list, the GPX waypoints and Siri. Siri still also understands “Peli käy”.
- GitHub page: new previews with the new logo (start screen, watch overview, iPhone home) and a **What you need** section (which Apple Watch and iPhone, Xcode, cameras).

## 1.18.5 – 2026-12-01

- **Watch: no more freeze a few seconds after opening the app.** Checking old sessions and sending the unsent ones to the iPhone ran on the screen's own thread and read every saved log, so scrolling stopped until it finished. It now runs in the background.
- The start screen's session count no longer re-reads the whole Sessions folder on every redraw, and the Sessions list reads its files once in the background (a spinner shows for a moment) instead of for every row on every redraw.
- **Watch: Done after a game returns at once.** The start screen no longer reads every saved log when it opens, and the end of a game (the last write of the log and working out its summary) happens in the background instead of on the screen's thread.

## 1.18.4 – 2026-12-01

- **iPhone: the version bubble at the top left is gone.** The top bar is just the logo and name now; the version is still in Settings.

## 1.18.3 – 2026-12-01

- **New logo: Uusitalo Airsoft** (house, scope and heartbeat on an olive patch with stitching). It's the app icon on the watch (round) and the iPhone, and the small logo in the top bar of both apps.
- The old icon and logo are kept in `Branding/previous/`; all logo options (SVG + PNG) are in `Branding/logo-options/`.

## 1.18.2 – 2026-12-01

- **Watch summary: the Done button is centred and full width**, with a check mark (it sat to the left, narrower than the cards). “Sending to iPhone…” / “On iPhone” is a centred pill with a small spinner while it sends. The Teach screen's buttons are full width too.

## 1.18.1 – 2026-12-01

- **Double-tap the screen for a Highlight.** While recording, a double tap anywhere on the recording page (not on a button) adds a Highlight marker – a click on the wrist and a big star for a moment. Works on the airsoft and fishing pages. Switch it off in Settings › Double-tap screen. The finger double-tap gesture (Apple Watch Series 9 / Ultra 2 and newer) and the big button work as before.
- **Tapping the screen is not counted as a wrist shot.** A tap jolts the watch like a recoil; shots found from 0.8 s before to 0.3 s after any tap on the screen (double tap, the big button, markers, rounds, team, cast − / +) are now left out. Wrist shots are written a second later so this can be checked; left-out ones are noted in the log as `tap-not-shot`.

## 1.18.0 – 2026-12-01

- **Action cameras from the iPhone** (list › Action cameras) – a first, test version:
  - **DJI** Osmo Action 4 / 5 Pro / 6 and Osmo 360, with the protocol DJI's own GPS Bluetooth remote uses (published by DJI). The first time the camera asks on its screen to allow the remote; after that the phone connects by itself.
  - **GoPro** HERO9 and newer, with GoPro's Open GoPro Bluetooth API. The first time, put the GoPro in pairing mode; iOS asks to pair. Its clock is set to the phone's when it connects.
  - **Record / Stop** for each camera, **Start all / Stop all**, **HiLight** on GoPros.
  - **GPS into DJI videos:** the phone's GPS is sent 10 times a second to connected DJI cameras, as DJI's GPS remote does.
  - **Start and stop with the watch** (switch): starting a recording on the watch starts the connected cameras; ending it stops them.
  - When each camera was told to start / stop is kept (camera_events.csv) for lining clips up later.
  - A **Bluetooth log** of every byte in and out, with Share – send it if a camera does not answer.
- The DJI frame format and checksums were checked against DJI's own example frames (they match byte for byte). Nothing has been tried with a real camera yet.

## 1.17.2 – 2026-12-01

- **The app's logo in the top bar.** iPhone: the logo next to “AVM Tracker” in the middle of the bar. Watch: the logo at the top left of the start screen, the name at the right as before. (A new AppLogo picture in both asset catalogues, made from the app icon with rounded corners.)

## 1.17.1 – 2026-12-01

- **Watch menu: Sessions shows how many sessions are on the watch.** The orange number before was only the sessions still being sent to the iPhone, so it looked like there was just one. Now it is the count, with “1 sending” under it while something is on its way.
- **Settings, Sessions and Teach stay readable with large text sizes** (the watch's Text Size setting): their text no longer grows past the size the rows are made for. Long labels were shortened so nothing wraps on a 41 mm watch (Quick button, Wrist shots, Shot sens., Heartbeat line, Live to iPhone, Fast sensor). Max HR and Cast sensitivity are the compact rows from 1.15.3.

## 1.17.0 – 2026-12-01

- **Power settings** (watch › Settings › Power):
  - **Battery saver** – one switch for a long game day: the heartbeat line stands still, nothing is sent live to the iPhone, the wrist sensor reads 100 times a second instead of 800, and GPS saves battery. Heart rate, rounds, markers and the route are recorded as always.
  - Or each on its own: **Live heartbeat line**, **Live view on iPhone**, **Fast wrist sensor** (off = wrist shots are found less sharply). GPS (every second / battery saver) and the iPhone compass keep their own switches.
- **Battery used** is shown in the summary after a recording (and per hour), so you can see what a setting saves. The level is written into the log every 5 minutes (`bat` lines; `watchBatteryUsed` in summary.json).
- The sensor and GPS choices are read when a recording starts; the heartbeat line and the live view change at once.

## 1.16.0 – 2026-11-30

- **Reeling is no longer counted as casts.** A cast now has to be one burst: clearly stronger than the two seconds before it, dying away within a second after it, and not while the watch already sees reeling. Reeling is steady, so it fails all three; the first turn of the handle after a pause is not a cast either.
- **Teaching mode** (watch › Settings › Fishing › Teach my casts…). With the rod in your hands: cast three times or more when it says CAST NOW (25 s), then reel steadily when it says REEL NOW (15 s). The watch measures your own casts and your own reeling and puts the cast limit between them (and sets what counts as reeling from yours). Best done during a Fishing recording (the second page has **Teach my casts…** too): the sensor then keeps running with your wrist down, and the new limits are in use at once. It shows what it learned, and “Forget the teaching” goes back to the sensitivity setting. If your reeling is almost as strong as your casts on that wrist, it says so.
- The fishing page shows when the taught limits are in use.

## 1.15.3 – 2026-11-30

- **Watch Settings: Max HR fits on one line.** The system's stepper filled the screen; Max HR and Cast sensitivity are now a compact row – the value with small − / + buttons.

## 1.15.2 – 2026-11-30

- **The page scrolls from the big button again.** A swipe that started on PELI KÄY / Highlight / Fish! was swallowed by the button's hold-to-stop. The hold now lets go the moment your finger moves, so the swipe turns the page; holding still for the 5…0 count works as before.

## 1.15.1 – 2026-11-30

- **Casts were not counted – the limit was far too high and measured the wrong thing.** The swing was measured as the change in the total force on the wrist, which a cast that mostly turns the wrist hardly changes. It is now the movement in every direction, and the limit is much lower (0.55 g instead of about 0.8 g).
- **Cast sensitivity 1–5** (watch › Settings › Fishing; 3 to start with: 1 = only hard casts, 5 = gentle flicks too).
- **A swing meter** on the fishing page's second screen: the bar is how hard your wrist moved in the last second, the white line is where a cast counts, the orange dot the best of the last 10 seconds – cast once and you see whether to turn the sensitivity up or down.

## 1.15.0 – 2026-11-30

- **Fishing knows how you fish.** The watch reads which wrist it is on from its own settings, and the app has two new settings (watch › Settings › Fishing): **Rod hand** (left / right) and **Two-hand casts** (on by default).
  - Two-hand casts: both wrists swing, so casts are counted on either wrist (the limit is set for that).
  - Watch on the reel hand: reeling is measured directly, as before.
  - Watch on the rod hand: reeling is found from the small steady shake that comes through the rod (more sensitive limits; the time is rougher).
  - One-hand casts with the watch on the other hand: a much lower limit, since that hand barely moves.
- Settings and the fishing page say what the watch thinks: “Watch on your left wrist = reel hand”. The setup is written in the log.

## 1.14.0 – 2026-11-30

- **Fishing is its own mode now** (it was the airsoft screens with another name).
  - **Casts are counted** from the swing of your arm (a tick on the wrist for each), with the time since the last one.
  - **Reeling is timed** from the steady turning of your hand: “● REELING 0:07” live, the total reeling time, and about how many turns of the handle. Walking is not counted as reeling.
  - The big button is **Fish!** (a fish caught); the second page has Fish, Bite, Highlight and Note, a − / + to fix the cast count, reel turns and casts per fish. Holding the big button still ends and saves.
  - No rounds, teams or wrist shots while fishing.
- iPhone: a Fishing section on the trip's page (casts, fish, bites, reeling time, turns, casts per fish). The package has `fishing.csv` with every cast, reeling spell, fish and bite.
- Where to wear it: on the casting arm the casts are best; on the hand that turns the reel the reeling is best. The limits are first guesses from simulated movement – the sensitivity setting (Settings › Shot sensitivity) moves them.
- Log format: `cast` and `reel` lines (FORMAT.md).

## 1.13.0 – 2026-11-30

- **Watch start screen redone.** The yellow and orange cards are gone: every activity is a calm, clear glass row on one line, with a small play arrow. The only colour is the round icon – your team's colour when one is chosen, neutral otherwise. “Airsoft indoor” no longer wraps over four lines.
- **Stopping shows a big countdown.** Holding the big button, or tapping End on the controls page, shows 5 … 0 large over the whole screen. Holding: let go to cancel. End: a Cancel button (it replaces the old “End and save?” question).
- **The iPhone stops with the watch.** When the recording ends, the iPhone compass recording stops too – by the stop message, the watch's saved state, or the live feed, whichever reaches the phone.

## 1.12.0 – 2026-11-30

- **One button for the whole game** (watch recording page):
  - After you start Airsoft, the big button is **PELI KÄY** (green) – tap it when the game starts.
  - In a round it is your quick marker (**Highlight**), as before; double tap works for both.
  - **Hold it down:** it counts 5 … 0 (a tick each second) and then ends the round – PELI OHI – and is PELI KÄY again. Held between rounds, it ends and saves the recording. Let go before 0 and nothing happens.
- The heartbeat line in the background is red.

## 1.11.0 – 2026-11-30

- **Watch recording page, glass over a live heartbeat.** Behind everything a heartbeat line now runs across the whole screen at your own heart rate (in the zone's colour, with the last five minutes as a faint wave along the bottom). It pauses when the screen dims and with Reduce Motion.
- Everything on top is Liquid Glass (watchOS 26): the round pill, the distance and shots capsules, and the quick-marker button.
- **The quick-marker button:** with no team colour chosen it is clear glass (the marker's icon keeps its colour); with a team it is glass in the team's colour. It is centred now – before it sat to the left and was narrower than the row above.
- With no team chosen the clock is white instead of yellow.
- The small heart-rate graph that was under the zone bar is now the wave in the background.

## 1.10.0 – 2026-11-30

- **Watch redesigned around rounds.**
  - Recording page: in a round, the **round's own time** is the big green clock (game time small beside it), with this round's kills and hits next to the round pill. Between rounds it shows the game time and your score (won–lost).
  - Round page (was Markers): PELI KÄY / PELI OHI on top; right after a press an **Undo** button for 15 s (a wrong tap no longer leaves a ghost round or cuts one short); after a round ends, **Won / Lost / Draw** buttons; then the marker tiles, the team switcher and the list of rounds.
  - **Rounds list:** each round's time, team dot, kills / hits and result; tap a round to change its result. Score on top.
- **Team while recording.** Change team any time on the Round page (or on the start screen before starting) – mixed teams between rounds are now recorded right. Each round remembers the team it was played for; the colours on the watch follow.
- iPhone: rounds show their team colour and result. `rounds.csv` has new columns: team, result, kills, hits.
- Log format: `team` lines, and `round` lines with `cancel-start`, `cancel-end`, `result` (FORMAT.md). Older logs read as before.

## 1.9.0 – 2026-11-30

- **Modern look on the iPhone.**
  - List: your totals (games, hours, distance) as tiles on top; each game has a team-coloured icon tile, stat pills and a thin bar of its time in heart-rate zones.
  - Game page: a team-coloured header with the three big numbers (time, average heart rate, distance) and the zone bar; all other stats as coloured tiles with icons; rounder zone bars.
  - Liquid Glass on iOS 26 for the controls: the big “AVM package” export button, the compass Start / Stop button and the message that floats over the list. Bars, sheets and menus are the system's glass. On iOS 17–18 the same buttons are the normal filled ones.
  - Statistics: gradient bars, smoother lines, rounded numbers.
- **Watch, second pass:** the route on the map is drawn in your current heart-rate zone colour with round ends; a frosted “Saving…” screen; the summary shows your time in zones as one bar; Settings rows have coloured icons; the Sessions list shows sent / sending with an icon.
- **The iPhone compass starts with the watch more reliably.** Starting a recording on the watch already started it, but only if the phone got that one message. Now the watch also keeps its “recording now” state for the phone: the compass starts when the phone app next wakes or opens, and whenever live data arrives while it isn't running. For it to start with the phone locked in your pouch and the app closed, location must be allowed **Always** (the compass card has the button).
- Nothing removed: every number and button that was there is still there.

## 1.8.2 – 2026-11-30

- **Fixed: the iPhone app crashed opening or exporting a game** (“failed to allocate 130 GB of memory” in headingReport). On watches with the 800 Hz motion sensor, the wrist-motion and wrist-shot times were written about 26 years in the future: that sensor counts seconds since 2001, and the app added the watch's boot time to it. A game without an end line then looked 26 years long, and the facing-direction step tried to make a point for every 0.2 s of it.
- The watch now reads that sensor's time correctly.
- Games already recorded are repaired when they are opened: their wrist motion and wrist shots are moved back to the start of the recording (AVM Swift then lines the shots up to the sound to the hundredth of a second).
- A game's end time can no longer be more than 3 days after its start, whatever a log says.
- Watch: the game timer is in your team colour again (a Swift `.none` mix-up made it always yellow).

## 1.8.1 – 2026-11-30

- **Works with a free Apple developer account again.** 1.7.0's iCloud capability can't be signed by a personal team (“Personal development teams do not support the iCloud capability”), so it is gone. Instead you choose a folder once in Settings › AVM Swift on the Mac › Folder (make “AVM Tracker” in iCloud Drive in the picker); every game's package is saved there, and AVM Swift on the Mac finds it in iCloud Drive › AVM Tracker. Same result, no special permission.
- If no folder is chosen yet, the list says so when a game arrives.

## 1.8.0 – 2026-11-30

- **Liquid Glass on watchOS 26.** The controls are now Apple's Liquid Glass: the quick-marker button and PELI KÄY / PELI OHI are tinted glass (the one main action of each page), the marker tiles and the Pause / End / Lock circles are glass that reacts to your touch (grouped so they render together), the start buttons are glass (Airsoft and Airsoft indoor in your team colour) and the summary's Done is tinted glass.
- The numbers, heart-rate line, stat chips and info cards stay solid (Apple's rule: glass is for controls, not content), and the GPS label over the map uses a frosted material.
- On watchOS 10–11 the app keeps the 1.6 look; nothing was removed. Reduce Transparency, Increase Contrast and Show Borders are handled by the system glass.

## 1.7.0 – 2026-11-30

- **Games go to iCloud Drive by themselves.** When a game arrives from the watch, its package (heart rate, 10 Hz route, GPX, wrist shots, markers, action moments, indoor path, Health-style files) is put in iCloud Drive › AVM Tracker › Sessions. AVM Swift on the Mac picks it up from there – nothing to AirDrop or import from Health.
- A newer export of the same game (renamed from kuulaportti.fi) replaces the old one in iCloud.
- Settings › AVM Swift on the Mac: turn it on/off, and **Send all games now** for the games you already have.
- The iPhone app now has the iCloud Documents capability (container `iCloud.fi.osku.avmtracker`, shown as the “AVM Tracker” folder in iCloud Drive).

## 1.6.0 – 2026-11-30

- **Live view on the iPhone** (heart-line button at the top, or the red “Recording now” banner): what the watch records, as it records it – big heart rate in its zone colour, a heart-rate line of the last 15 minutes with zone lines, low/avg/high, game time, round and round time, wrist shots (round / all), energy, distance, watch GPS accuracy, markers, the route on a satellite map, and the iPhone compass (facing direction and calibration). The screen stays on while it's open.
- The watch sends this every 2 s while the iPhone app is open and near (the whole last 15 minutes every 15 s and when the app opens). Nothing is sent when the app is closed, so it costs no battery then.
- **New look on the watch:** the screen glows in your heart-rate zone colour; zone bar with a dot where you are; heart-rate line of the last 5 minutes; round shown as a pill; distance and shots as chips; quick marker as a capsule button. Markers page: big PELI KÄY / PELI OHI button and coloured marker tiles with count badges. Controls: round buttons like the Workout app's. Start screen: big team-coloured Airsoft cards. Summary: big tiles for time, heart rate and distance. Everything that was there before is still there.

## 1.5.0 – 2026-11-30

- **Airsoft indoor** on the watch start screen. Health records it as an indoor workout; GPS takes one rough fix (for the kuulaportti name, up to 250 m accuracy indoors) and then switches off to save battery. Wrist motion runs even if wrist shots are off.
- The iPhone compass recording follows the watch: indoors it uses the gyro-only frame (steel and wiring in halls bend the compass), so turns stay steady.
- **Indoor path from steps:** steps × stride (from the pedometer) along the direction you faced; floors from the barometer. Shown on the session page (one colour per floor) and saved as `indoor_path.csv`. Also made for outdoor games with almost no GPS.
- **Action moments without GPS:** sprints (cadence), pushes (new body-movement measure from the wrist), shot bursts, heart-rate spikes, and quiet spells to cut. Listed on the session page and saved as `actions.csv`; counts in `summary.json`.
- Wrist motion lines now also carry `act` (body movement, g); `motion.csv` has a `movement_g` column.
- kuulaportti naming falls back to rough fixes when no good GPS fix exists.

## 1.4.0 – 2026-11-30

- **Statistics page** on the iPhone (chart button at the top of the list): all games or this year / last 90 days, airsoft only or every activity.
  - Totals: games, time, in-game time, distance, average and max heart rate, rounds, energy, sprints, climb, highlights, wrist shots.
  - Kills, hits and kills per hit (from the watch markers).
  - Hours played per month, heart rate per game, time in heart-rate zones over all games.
  - Records (highest heart rate, longest game, most distance, top speed, most kills…) – tap one to open that game.
  - Fields: games, time, distance, heart rate and kills/hits per field (from the kuulaportti match).
- Session summaries now remember the field; they are worked out again once (cache version 2).

## 1.3.0 – 2026-11-30

- **Smoother route on video: 10 points per second.** Apple Watch and iPhone GPS give one fix per second; the exports now fill in between fixes along a smooth curve that follows your speed and direction (cubic Hermite on the smoothed route, exact 0.1 s grid, GPS gaps over 5 s left empty). Tested on a simulated walk: 0.4 m from the true path.
- New `track_10hz.csv` in the package: position, speed, direction of travel, facing direction and heart rate every 0.1 s; `fix` = 1 marks real GPS fixes.
- GPX now has 10 route points per second by default (Settings › GPX route points: every GPS fix / 5 / 10 per second).
- An external Bluetooth GPS receiver paired to the iPhone gives real fixes several times a second; the iPhone compass recording already saves every fix it gets.

## 1.2.0 – 2026-11-30

- **Shortcuts (iPhone):** Export AVM Session (newest or chosen session; package, GPX, Health-style export.zip or raw log – returns the file for AirDrop / Save File), Get Last Game, Find kuulaportti Game, Start iPhone Compass, Stop iPhone Compass. Siri phrases like “Export my last game in AVM Tracker”.
- **Shortcuts (watch):** Start Airsoft, Add Marker (hit / kill / highlight / note), Start or End Round. Can be put on the Action button (Ultra) or run with Siri.
- **iPhone widgets:** Last game (small, medium, lock screen) – tap opens the session; iPhone compass (small, lock screen) – shows the running time, tap starts/stops it.
- **Watch complication / Smart Stack widget:** tap to open AVM Tracker; while recording it shows the game time and the round time.
- New targets AVMTrackerWidgets and AVMWatchWidgets; App Group `group.fi.osku.avmtracker` shares data between each app and its widgets.

## 1.1.0 – 2026-11-30

- **Sessions are named after the kuulaportti.fi game** you played: when a session arrives from the watch, the iPhone looks up the game at that place (GPS within 2 km of the field) and time (overlapping the game, ±2 h) and names the session, e.g. “Häämäki – Häämäen lauantaipelit”. Cancelled games are skipped.
- If two games fit, the one you signed up for wins (username in Settings, default uusitalo), and your side and its colour are saved.
- No game that day: the field's name is used (“Kakskerta – Airsoft 30.11.2026”).
- Session page: the game, organiser, your side, a link to the game, and “Find the game again”.
- Works for Health imports too. Without network it tries again when the app next opens.
- Exports: the name is used for the package and GPX; summary.json has the game (id, link, side); the GPX links to it.

## 1.0.2 – 2026-11-30

- Watch app now installs on the watch: its Info.plist was missing `WKApplication = YES`, the key that marks a single-target watchOS app.

## 1.0.1 – 2026-11-30

- Fixed the iPhone build error in SessionDetailView ("Trailing closure passed to parameter of type 'Binding<MapFeature?>'"): the app's own marker type was named `Marker`, which hid MapKit's `Marker` used for the map pins. It is now `SessionMarker`.

## 1.0.0 – 2026-11-30

First version.

**Apple Watch**
- Airsoft / Fishing / Walk sessions as a Health workout (keeps the heart-rate sensor in workout mode and the app running with the screen off).
- Heart rate: every value Health stores, as it arrives, plus a full re-read when the session ends that opens Health's series samples (the individual readings inside them).
- GPS every second with accuracy, speed and course; barometric height; compass; steps and cadence.
- Wrist shot detection from recoil (800 Hz on Series 8 / Ultra and newer, 100 Hz on older watches).
- Markers: Hit, Kill, Highlight, Note; quick button on the main page works with double tap (watchOS 11, Series 9 / Ultra 2 and newer).
- “PELI KÄY / PELI OHI” round button; rounds also saved as segments in Health.
- Sync clock page: flashes white on every full second for exact video sync.
- Map page, screen lock (water lock) against accidental taps.
- Crash-safe log; a running session is recovered after a crash; unfinished logs are closed and sent.
- Sends each session to the iPhone automatically; resend from the watch's session list.
- Starts and stops the iPhone compass recording.

**iPhone**
- iPhone compass: attitude (gyro + magnetometer) 10 Hz and GPS while playing; starts with the watch; forward direction learned from your walking.
- Sessions list, details with HR-zone-coloured route on a satellite map, heart-rate chart with rounds and markers, zones, rounds, markers.
- Import older workouts straight from Health (no full Health export needed).
- Refresh heart rate from Health for any session.
- Exports: AVM package (.zip), GPX with heart rate and facing direction, Apple Health style export.zip, raw log. Package is also made automatically when a session arrives (Files › AVM Tracker › Exports).
