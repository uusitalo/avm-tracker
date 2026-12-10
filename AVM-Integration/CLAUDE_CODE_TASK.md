# Task for AVM Swift: import AVM Tracker sessions

(Give this file to Claude Code in the AVM Swift source folder. Follow that
folder's CLAUDE.md: version bump, CHANGELOG entry, Mac first, then Windows/Linux.)

AVM Swift already reads the tracker's **Apple Health style export.zip**
(auto-picked from Downloads) and its **GPX with heart rate** (Choose GPX). This
task adds the rest of what the tracker records.

## What to add

1. **Import**: accept an AVM package (`AVM_*.zip`, or its folder, or a bare
   `.avmlog`) wherever a Health export / GPX can be chosen, and in the
   Downloads watcher (`HealthWatch.findNew`: names starting with `AVM_` that
   contain `session.avmlog`). Parse `session.avmlog` with
   `../AVM Tracker source/Shared/AVMLog.swift`, `SessionAnalysis.swift`,
   `RouteSmoother.swift` and `HeadingFusion.swift` (Foundation only – copy them
   into Sources/AVMSwift unchanged, they are `public` and need no other files).
2. **Heart rate**: `session.heartRate` (sorted, de-duplicated, ms times) →
   `HRSeries`. Prefer it over a Health export for the same time span.
3. **Route**: `Exporter.exportTrack(session, smooth: true)` → `GPSTrack`.
4. **Facing direction**: `session.headingReport(hz: 5).points` → the HUD
   compass / map arrow (today it can only use the GPS course).
5. **Rounds** (`session.roundIntervals`): game-mode tags on the timeline
   (round n = from “Peli käy” to “Peli ohi”). They complement the spoken-call
   detection.
6. **Markers** (`session.markers` (`SessionMarker`), type hit / kill / highlight / note): timeline
   markers; `hit` should drive the hit flash, `highlight` should weigh into
   Auto edit.
7. **Wrist shots** (`session.recoils`): confirm BB-counter shots. An audio shot
   with a wrist spike within ±80 ms is “my gun”; audio shots without one are
   probably someone else's.
8. **kuulaportti game**: `session.event` (`KPLink`: id, name, place, url, side) is the game the iPhone matched. Use its id to pick the project's kuulaportti event directly (`Kuulaportti.allEvents()` → `KPEvent` with that id) instead of searching by day and place; `side` is the player's own side.
9. **Sync clock**: around `state` lines `sync-open`, look for frames where the
   picture turns white for ~0.12 s; the first white frame = the full second
   shown (OCR the HH:mm:ss with Vision). Use it to set the clip's clock offset.

Keep everything that exists; only add.
