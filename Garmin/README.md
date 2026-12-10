# AVM Tracker for Garmin (first version)

A Connect IQ watch app: an airsoft game on your Garmin, saved as a normal Garmin activity.

**Screen:** time of day · game time · last event (KILL / HIT / HIGHLIGHT, 3 s) or the round · K / H / HL counts · heart rate · GPS status.

| Button | Before the game | During the game |
|---|---|---|
| START (tap on touch watches) | Game on | **Kill** |
| DOWN | – | **Hit** (you were hit) |
| UP | – | **Highlight** |
| BACK | Leave the app | **New round** (a lap) |
| MENU (hold UP) | – | Pause / Resume, Undo last, New round, Save & finish, Discard |

Every marker buzzes. Leaving the app during a game saves it.

**What gets saved:** route and heart rate as usual (synced to Garmin Connect, a .FIT file), plus AVM data fields in the same file: `avm_event` (1 kill, 2 hit, 3 highlight, for about 2 seconds), totals `kills`, `hits`, `highlights`, `rounds`, and a lap per round. The AVM video editors already read Garmin .FIT files; reading these markers needs a small update there.

Not yet: the link to the iPhone app (team map calls on the Garmin).

## Build and put it on the watch
1. Install **Visual Studio Code** and its **Monkey C** extension (by Garmin).
2. Install the **Connect IQ SDK Manager** from developer.garmin.com/connect-iq/sdk, sign in, download the latest SDK and your watch's device files.
3. In VS Code: ⌘⇧P › **Monkey C: Generate a Developer Key** (once).
4. Open this `Garmin` folder in VS Code. ⌘⇧P › **Monkey C: Edit Products** – tick your watch (e.g. fēnix 8).
5. **Try it in the simulator:** Run › Run Without Debugging, pick the watch.
6. **On the watch:** ⌘⇧P › **Monkey C: Build for Device** › your watch. Copy the `.prg` file into the watch's `GARMIN/APPS` folder over USB (on a Mac, newer watches need the *OpenMTP* app for this). Unplug – AVM Tracker is in the watch's app list.
