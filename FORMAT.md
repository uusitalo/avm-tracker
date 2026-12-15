# AVM Tracker session log (`.avmlog`) – format 1

Plain text, one JSON object per line (NDJSON), UTF-8. The Watch appends lines
while recording, so a log cut short by a crash or a flat battery is still
readable up to its last few seconds. Unknown kinds must be ignored (newer
versions may add some). A half-written last line is skipped.

Every line has `k` (kind). Most have `t` = Unix time in seconds with
millisecond precision (UTC). Times are the Apple Watch clock, which the iPhone
keeps in sync with network time.

The parser in `Shared/AVMLog.swift` (Foundation only, no Apple-only imports)
reads all of this and can be dropped into AVM Swift as is.

## Watch lines

| k | meaning | fields |
|---|---|---|
| `head` | first line | `v` format, `id`, `app`, `device` (watch name), `model` (e.g. Watch7,5), `os`, `activity` (airsoft, airsoft-indoor, fishing, walk), `name`, `team` (red/yellow/blue), `start`, `tz` (e.g. Europe/Helsinki), `tzOffset` (s), `maxHR`, `source` (watch / health), `motion` (batched800 / motion100 / off), `indoor` (true when played inside: GPS off after one rough fix) |
| `hr` | heart-rate reading from Health | `t` start, `e` end, `bpm`, `src`: `hk` (sample, as it arrived) or `series` (every value inside Health's series samples, read when the session ends), (1.24.0) `ble` – a Bluetooth sensor in an iPhone-only game (`head` `source` = phone) |
| `hrl` | live on-watch reading (fills gaps only) | `t`, `bpm` |
| `loc` | GPS fix, every one (≈1 s) | `lat`, `lon`, `alt` (m), `ha`/`va` accuracy (m, negative = invalid), `spd` (m/s), `sa`, `crs` course (°, negative = unknown), `ca` |
| `alt` | barometer | `rel` height change since start (m, ±0.1 m), `p` pressure (kPa) |
| `hdg` | watch compass, ≤2/s | `mag`, `tru` (°), `acc` (°) |
| `ped` | steps | `steps` (total), `dist` (m), `cad` (steps/s), `pace` (s/m), (1.36.0) `floors` (floors climbed, total) |
| `mot` | wrist motion intensity | `t` first window, `hz` (10), `rms` [g] – sharp kicks, 10 values = 1 s; `act` [g] (1.5.0) – body movement (steps, running, diving down), 10 values = 1 s |
| `bat` | (1.17.0) the watch's battery, every 5 minutes | `level` 0…1 |
| `cast` | (1.14.0) fishing: a cast | `g` peak body movement; `by` manual (added by hand) / undo (takes the newest cast away) |
| `reel` | (1.14.0) fishing: a reeling spell | `t` start, `d` seconds, `turns` (about) |
| `team` | (1.10.0) team changed during the recording | `team` (red / yellow / blue / none) |
| `rec` | wrist shot (recoil spike) | `g` peak (g above the slow motion level) |
| `rec` (1.19.0 additions) | a shot with the microphone on | `db` loudness at the wrist (dBFS), `src` kick / mic / both; `g` is missing for a shot only heard (an HPA that hardly kicks) |
| `bang` (1.19.0) | a loud sound that was not your shot – another player near you, a hit, a door | `db` loudness (dBFS) |
| `timer` (1.19.0) | round timer | `min` length (0 = stopped), `n` round, `by` button / siri / default; `state` time-up when it reaches zero |
| `mark` | marker | `type` hit / kill / highlight / note, `by` button / quick (double tap) / health |
| `round` | “Game on” / “Game over” (Finnish: “Peli käy” / “Peli ohi”) | `state` start / end, `n` round number |
| `round` (1.10.0 additions) | undo and results | `state` also `cancel-start` (that round never started), `cancel-end` (that round goes on), `result` with `result` won / lost / draw (empty = cleared); `start` carries `team` |
| `state` | session state | `state` paused / running / recovered / sync-open / sync-close / gps-error, (1.19.0) mic-on / mic-failed with `gun`, `mode`, `gunDB`, and kick-not-heard (a kick with no shot sound: a bump), `note`; (1.36.2) end-by with `note` hold / end-button / dialog / system (watchOS ended the workout, not the app) – what ended the game, written just before `end`; (1.36.3) sensor-clock with `note` motion / alt – that sensor's own clock was matched to the real clock: the first time with `old` (seconds the earlier, fixed-at-app-start way would have been off; for alt a huge number, as that sensor counts from 2001), later with `by` (seconds the gap was set anew, when a second or more) |
| `stat` | totals every 30 s | `kcal` active energy, `dist` Health distance (m) |
| `hx` (1.36.0) | a health reading besides heart rate, read from Apple Health when the game ends (and again by *Refresh heart rate from Health* on the iPhone, so the same reading can be there twice: keep one) | `t` start, `e` end, `m` meter, `val` value, `src`: `hk` (Health) or `workout` (the workout's own weather note). Meters and units: `spo2` blood oxygen (%), `resp` breathing rate (/min), `hrv` heart-rate variability SDNN (ms), `noise` noise level (dB, A-weighted), `effort` (MET = kcal/hr·kg), `power` running power (W), `runSpeed` (m/s), `stride` (m), `gct` ground contact time (ms), `vosc` vertical oscillation (cm), `temp` (°C), `hum` (%). `spo2` and `hrv` can be from up to an hour before the start, `resp` from 15 minutes before. Unknown meters: ignore |
| `end` | last line | `kcal`, `dist`, `workout` (Health workout UUID), `recovered` true = closed after a crash |

Heart rate: when lines for the same reading come from several places, the
priority is `series` > `hk` > live. Live values are only used where no Health
value is within 4 s.

## iPhone lines (merged into the watch session's log)

| k | meaning | fields |
|---|---|---|
| `phead` | iPhone recording started | `id`, `link` (watch session id it was started for), `device` (e.g. iPhone14,5), `os`, `frame` (CoreMotion reference frame), `app` |
| `pmo` | attitude, 10 Hz | `q` quaternion [x, y, z, w] (north-referenced), `gv` gravity [x, y, z] in phone axes (g), `macc` magnetometer calibration −1…2 |
| `phdg` | iPhone compass (top of phone) | `mag`, `tru`, `acc` |
| `ploc` | iPhone GPS fix | same fields as `loc` |
| `pend` | iPhone recording ended | |
| `pmate` | (1.22.0) a teammate's position from Team map, about every 4 s while it is on | `id` (short, stays the same for that player), `name`, `side` team colour (none/red/yellow/blue), `lat`, `lon`, `hdg` (° their iPhone faces, may be missing); `t` is when *they* were there |

Facing direction (`Shared/HeadingFusion.swift`): the quaternion's convention is
checked against gravity, the phone axis that lies most level is used, and its
angle to the walking direction (GPS course while walking ≥ 1 m/s) is measured
in 10-minute blocks. Result: `heading.csv` and `<gpxtpx:bearing>` in the GPX.

## Added later on the iPhone

| k | meaning | fields |
|---|---|---|
| `event` | the kuulaportti.fi game the session was played at | `eid` game id, `name`, `place`, `organizer`, `url`, `lat`, `lon` (field), `start`, `end` (Unix), `km` (field to your GPS), `side` and `color` (your side, when you were on the sign-up list), `signedUp` |
| `name` | new name for the session (the last one wins; the `head` name is kept as the original) | `name`, `by` = kuulaportti / place |

Matching (`Shared/Kuulaportti.swift`): the median of the session's good GPS
fixes must be within 2 km of the game's field, and the recording must overlap
the game's time (±2 h). Cancelled games ("PERUTTU") are skipped. When two
games fit, the one with your username on its sign-up list wins. No game: the
nearest field any kuulaportti game has used (within 1.5 km) names it.

## Sync clock

The watch's Sync page flashes white for the first 0.12 s of every second and
shows that second (HH:mm:ss, local time). Film it for a moment: the first
white frame = that second exactly. `state` lines `sync-open` / `sync-close`
say when the page was on screen.

## Export package

`AVM_<yyyy-MM-dd_HHmm>_<name>.zip` contains:

- `session.avmlog` – this log
- `<name>.gpx` – smoothed route, ms timestamps, Garmin TrackPointExtension v2 `hr`, `speed`, `course`, `bearing` (facing); markers and round calls as `<wpt>`
- `heartrate.csv` – every reading (`time_utc, unix, bpm, end_unix, source, zone, in_game`)
- `heartrate_1hz.csv` – once per second, linear between readings (empty over gaps > 15 s)
- `track.csv` – route with GPS + barometric height, speed, course, accuracy, heart rate, cadence
- `track_10hz.csv` – the route every 0.1 s (filled in between fixes along a smooth curve; `fix` = 1 = real GPS fix) with speed, course, facing, heart rate
- `heading.csv` – facing direction 5×/s with its source (phone, gps, watch)
- `rounds.csv` has `team`, `result`, `kills`, `hits` columns from 1.10.0
- `markers.csv`, `rounds.csv`, `wrist_shots.csv`, `motion.csv`
- `health.csv` (1.36.0): every health reading besides heart rate – `time_utc, unix, end_unix, meter, value, unit, source`. The `hx` meters, plus `floors` (source `ped` = the step sensor, `baro` = every 3 m gained on the barometer) and, when Health has none, `runSpeed` and `stride` worked out from GPS speed and step rhythm while running (source `calc`: 140+ steps/min and 6.5+ km/h)
- `actions.csv` (1.5.0): moments found without GPS – `kind` sprint (150+ steps/min for 3 s+), push (hard body movement 2 s+), shots (3+ wrist shots, gaps under 5 s), effort (heart rate up 15+ bpm in 30 s), quiet (still for 30 s+ during a round: cut it); `score` 0–1, `in_game`
- `indoor_path.csv` (1.5.0, indoor games or no GPS): `x_m`, `y_m` metres from the start along steps × facing direction, `floor` from the barometer (≈3 m a level), `heading`. Indoors the iPhone's gyro frame is used as it is, so the path's shape is right but its turn is arbitrary – the video editor rotates it onto the floor plan
- `teammate_<n>_<name>.gpx` (1.22.0, Team map on): each teammate's path, about every 4 s – the video editor adds them as friends on the map
- `teammates.csv` (1.22.0): every teammate position (`time_utc, unix, id, name, side, lat, lon, heading`)
- `summary.json`
- `apple_health_export/` – `export.xml` + `workout-routes/route_….gpx` in the same layout as iPhone's “Export All Health Data” (heart rate, steps, energy, distance, the workout with its markers and rounds as events; (1.36.0) the `health.csv` readings as Health's own record types – FlightsClimbed, OxygenSaturation, RespiratoryRate, HeartRateVariabilitySDNN, EnvironmentalAudioExposure, PhysicalEffort, RunningPower, RunningSpeed, RunningStrideLength, RunningGroundContactTime, RunningVerticalOscillation – and the weather as the workout's `HKWeatherTemperature` / `HKWeatherHumidity`)
