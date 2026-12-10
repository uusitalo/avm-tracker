// AVM Tracker for Garmin – the game: recording, counters and markers.
// The game is saved as a normal Garmin activity (route + heart rate in the .FIT file, synced to
// Garmin Connect). Markers go into the same file as developer fields, so the AVM video editors can
// place them on the video:
//   record field "avm_event": 1 kill, 2 hit, 3 highlight (for about 2 s, else 0)
//   session fields "kills", "hits", "highlights", "rounds"
//   a lap for every new round.
import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Attention;
import Toybox.FitContributor;
import Toybox.Lang;
import Toybox.Position;
import Toybox.Sensor;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

class AVMGame {
    enum { EV_NONE = 0, EV_KILL = 1, EV_HIT = 2, EV_HIGHLIGHT = 3 }

    var session = null;
    var kills = 0;
    var hits = 0;
    var highlights = 0;
    var round = 0;
    var gpsQuality = Position.QUALITY_NOT_AVAILABLE;
    var lastText = "";
    var lastColor = 0;
    var lastAt = 0;              // System.getTimer() ms when the last event was shown
    var saved = false;

    hidden var events;           // for Undo
    hidden var eventField = null;
    hidden var killsField = null;
    hidden var hitsField = null;
    hidden var highlightsField = null;
    hidden var roundsField = null;
    hidden var clearTimer;

    function initialize() {
        events = [];
        clearTimer = new Timer.Timer();
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
        Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE]);
    }

    function onPosition(info as Position.Info) as Void {
        gpsQuality = info.accuracy;
        WatchUi.requestUpdate();
    }

    function isStarted() as Boolean { return session != null; }
    function isRecording() as Boolean { return session != null && session.isRecording(); }

    function start() as Void {
        if (session != null) { return; }
        session = ActivityRecording.createSession({
            :name => "Airsoft",
            :sport => Activity.SPORT_GENERIC,
            :subSport => Activity.SUB_SPORT_GENERIC
        });
        eventField = session.createField("avm_event", 0, FitContributor.DATA_TYPE_UINT8,
            { :mesgType => FitContributor.MESG_TYPE_RECORD });
        killsField = session.createField("kills", 1, FitContributor.DATA_TYPE_UINT16,
            { :mesgType => FitContributor.MESG_TYPE_SESSION });
        hitsField = session.createField("hits", 2, FitContributor.DATA_TYPE_UINT16,
            { :mesgType => FitContributor.MESG_TYPE_SESSION });
        highlightsField = session.createField("highlights", 3, FitContributor.DATA_TYPE_UINT16,
            { :mesgType => FitContributor.MESG_TYPE_SESSION });
        roundsField = session.createField("rounds", 4, FitContributor.DATA_TYPE_UINT16,
            { :mesgType => FitContributor.MESG_TYPE_SESSION });
        eventField.setData(EV_NONE);
        session.start();
        round = 1;
        updateTotals();
        flash("GAME ON", 0x00FF55);
        buzz(2);
    }

    function pauseResume() as Void {
        if (session == null) { return; }
        if (session.isRecording()) {
            session.stop();
            flash("PAUSED", 0xFFAA00);
        } else {
            session.start();
            flash("GO", 0x00FF55);
        }
        buzz(1);
    }

    function mark(ev as Number) as Void {
        if (!isRecording()) { return; }
        if (ev == EV_KILL) { kills += 1; flash("KILL", 0x00FF55); }
        else if (ev == EV_HIT) { hits += 1; flash("HIT", 0xFF3333); }
        else if (ev == EV_HIGHLIGHT) { highlights += 1; flash("HIGHLIGHT", 0xFFDD00); }
        events.add(ev);
        eventField.setData(ev);
        clearTimer.stop();
        clearTimer.start(method(:clearEvent), 2000, false);   // the FIT record is written every second
        updateTotals();
        buzz(1);
    }

    function clearEvent() as Void {
        if (eventField != null) { eventField.setData(EV_NONE); }
    }

    function undo() as Void {
        if (events.size() == 0) { return; }
        var ev = events[events.size() - 1];
        events = events.slice(0, events.size() - 1);
        if (ev == EV_KILL && kills > 0) { kills -= 1; }
        else if (ev == EV_HIT && hits > 0) { hits -= 1; }
        else if (ev == EV_HIGHLIGHT && highlights > 0) { highlights -= 1; }
        updateTotals();
        flash("UNDONE", 0xAAAAAA);
    }

    function newRound() as Void {
        if (!isRecording()) { return; }
        session.addLap();
        round += 1;
        updateTotals();
        flash("ROUND " + round, 0x33AAFF);
        buzz(2);
    }

    function save() as Void {
        if (session == null) { return; }
        if (session.isRecording()) { session.stop(); }
        session.save();
        session = null;
        saved = true;
    }

    function discard() as Void {
        if (session == null) { return; }
        if (session.isRecording()) { session.stop(); }
        session.discard();
        session = null;
    }

    // Leaving the app with a game going: keep it rather than lose it.
    function shutdown() as Void {
        clearTimer.stop();
        if (session != null) { save(); }
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
    }

    function elapsedMs() as Number {
        var info = Activity.getActivityInfo();
        if (info == null || info.timerTime == null) { return 0; }
        return info.timerTime;
    }

    function heartRate() {
        var info = Activity.getActivityInfo();
        return info == null ? null : info.currentHeartRate;
    }

    function showingEvent() as Boolean {
        return lastText.length() > 0 && System.getTimer() - lastAt < 3000;
    }

    hidden function flash(text as String, color as Number) as Void {
        lastText = text;
        lastColor = color;
        lastAt = System.getTimer();
        WatchUi.requestUpdate();
    }

    hidden function updateTotals() as Void {
        if (killsField == null) { return; }
        killsField.setData(kills);
        hitsField.setData(hits);
        highlightsField.setData(highlights);
        roundsField.setData(round);
    }

    hidden function buzz(times as Number) as Void {
        if (!(Attention has :vibrate)) { return; }
        var p = [];
        for (var i = 0; i < times; i++) {
            p.add(new Attention.VibeProfile(80, 120));
            p.add(new Attention.VibeProfile(0, 80));
        }
        Attention.vibrate(p);
    }
}
