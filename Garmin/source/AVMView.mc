// AVM Tracker for Garmin – the game screen: readable at a glance in the middle of a game.
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Position;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

class AVMView extends WatchUi.View {
    hidden var game;
    hidden var tick;

    function initialize(g as AVMGame) {
        View.initialize();
        game = g;
        tick = new Timer.Timer();
    }

    function onShow() as Void {
        tick.start(method(:onTick), 1000, true);
    }

    function onHide() as Void {
        tick.stop();
    }

    function onTick() as Void {
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        var center = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;

        // time of day
        var ct = System.getClockTime();
        dc.setColor(0xFF9F0A, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.13, Graphics.FONT_XTINY, ct.hour.format("%02d") + ":" + ct.min.format("%02d"), center);

        if (!game.isStarted()) {
            drawStart(dc, w, h, cx, center);
            return;
        }

        // game time
        var s = game.elapsedMs() / 1000;
        var t = s >= 3600
            ? (s / 3600).format("%d") + ":" + ((s % 3600) / 60).format("%02d") + ":" + (s % 60).format("%02d")
            : (s / 60).format("%02d") + ":" + (s % 60).format("%02d");
        dc.setColor(game.isRecording() ? Graphics.COLOR_WHITE : 0xFFAA00, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.32, Graphics.FONT_NUMBER_MEDIUM, t, center);

        // last event (3 s) or the round
        if (game.showingEvent()) {
            dc.setColor(game.lastColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.52, Graphics.FONT_MEDIUM, game.lastText, center);
        } else {
            dc.setColor(game.isRecording() ? 0x33AAFF : 0xFFAA00, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.52, Graphics.FONT_SMALL, game.isRecording() ? "ROUND " + game.round : "PAUSED", center);
        }

        // kills · hits · highlights
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.67, Graphics.FONT_SMALL,
            "K " + game.kills + "   H " + game.hits + "   HL " + game.highlights, center);

        // heart rate + GPS
        var hr = game.heartRate();
        dc.setColor(0xFF4444, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx - w * 0.14, h * 0.81, Graphics.FONT_XTINY, hr == null ? "HR --" : "HR " + hr, center);
        drawGps(dc, cx + w * 0.14, h * 0.81, center);
    }

    hidden function drawStart(dc as Graphics.Dc, w as Number, h as Number, cx as Number, center as Number) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.33, Graphics.FONT_MEDIUM, "AVM Tracker", center);
        drawGps(dc, cx, h * 0.5, center);
        dc.setColor(0x00FF55, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.66, Graphics.FONT_SMALL, "START = game on", center);
        if (game.saved) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.8, Graphics.FONT_XTINY, "Last game saved", center);
        }
    }

    hidden function drawGps(dc as Graphics.Dc, x, y, center as Number) as Void {
        var q = game.gpsQuality;
        var good = q == Position.QUALITY_GOOD || q == Position.QUALITY_USABLE;
        dc.setColor(good ? 0x00FF55 : (q == Position.QUALITY_POOR ? 0xFFAA00 : 0xFF3333), Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, Graphics.FONT_XTINY, good ? "GPS OK" : "GPS ...", center);
    }
}
