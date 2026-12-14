# AVM Tracker – Privacy

*Last updated 2 December 2026*

AVM Tracker records your airsoft games, fishing trips and walks on your Apple Watch and iPhone so that you can put
heart rate, route and markers on your own videos.

**The developer collects nothing.** There is no account, no server of our own, no analytics, no ads and no tracking.

**Team map and AVM Live (optional, off by default).** When you switch on *Share with my team*, while a game records your iPhone puts your name, team colour and position (and which way you face) in the app's iCloud database every few seconds under the team code you chose; anyone using the same code sees them, in AVM Tracker and in the AVM Live Apple TV app. With *Show me on AVM Live* also on, your heart rate, shots, hits, kills, round and the kuulaportti.fi game you are at go with it. Only the last two minutes are read, and your record is deleted when the game ends. Teammates' positions your iPhone receives are kept in your own game's file, so your video editor can draw them.

What the app uses, and where it stays:

| What | Why | Where it goes |
|---|---|---|
| Health (heart rate, workouts, distance, energy; from 1.36.0 also the Watch's other readings during a game: effort, noise level, blood oxygen, heart-rate variability, breathing rate, running readings) | Read during a recording; the workout and route are saved to Apple Health | Your watch, iPhone and Apple Health |
| Location (GPS) | Your route during a recording | Your watch and iPhone; to your DJI camera (its own GPS track) if you switch that on |
| Motion and fitness | Steps, height changes, wrist shots, casts | Your devices |
| Microphone (watch) | Listens for the crack of your own shots during a game – **nothing is recorded or saved**, only the time and loudness of each shot | Your devices |
| Bluetooth (iPhone) | Starts and stops your own DJI / GoPro action cameras | Between your phone and your cameras |
| kuulaportti.fi (optional) | Names a session after the airsoft game you played | The app downloads kuulaportti.fi's public event list (and the sign-up list of a matching game); the matching to your date, place and username happens on your phone – nothing about you is sent. Switch off in Settings |

Your sessions are files on your devices. They only leave them when **you** export or share them (for example to the
folder you choose for the AVM video editor, AirDrop, or Files). Deleting the app deletes its files; data saved to
Apple Health stays there until you remove it in the Health app.

Questions: open an issue at https://github.com/uusitalo/airsoft-video-machine/issues
