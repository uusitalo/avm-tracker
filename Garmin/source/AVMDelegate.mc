// AVM Tracker for Garmin – buttons.
//   START   before the game: game on.  During it: KILL
//   DOWN    HIT (you were hit)
//   UP      HIGHLIGHT
//   BACK    new round (like a lap)
//   MENU    (hold UP) pause / resume, undo, new round, save, discard
// Touch watches: a tap is the same as START.
import Toybox.Lang;
import Toybox.WatchUi;

class AVMDelegate extends WatchUi.BehaviorDelegate {
    hidden var game;

    function initialize(g as AVMGame) {
        BehaviorDelegate.initialize();
        game = g;
    }

    function onSelect() as Boolean {
        if (!game.isStarted()) { game.start(); }
        else { game.mark(AVMGame.EV_KILL); }
        return true;
    }

    function onNextPage() as Boolean {
        if (game.isStarted()) { game.mark(AVMGame.EV_HIT); }
        return true;
    }

    function onPreviousPage() as Boolean {
        if (game.isStarted()) { game.mark(AVMGame.EV_HIGHLIGHT); }
        return true;
    }

    function onBack() as Boolean {
        if (!game.isStarted()) { return false; }      // leave the app
        game.newRound();
        return true;
    }

    function onMenu() as Boolean {
        if (!game.isStarted()) { return true; }
        var m = new WatchUi.Menu2({ :title => "Game" });
        m.addItem(new WatchUi.MenuItem(game.isRecording() ? "Pause" : "Resume", null, :pause, null));
        m.addItem(new WatchUi.MenuItem("Undo last", null, :undo, null));
        m.addItem(new WatchUi.MenuItem("New round", null, :round, null));
        m.addItem(new WatchUi.MenuItem("Save & finish", null, :save, null));
        m.addItem(new WatchUi.MenuItem("Discard", null, :discard, null));
        WatchUi.pushView(m, new AVMMenuDelegate(game), WatchUi.SLIDE_UP);
        return true;
    }
}

class AVMMenuDelegate extends WatchUi.Menu2InputDelegate {
    hidden var game;

    function initialize(g as AVMGame) {
        Menu2InputDelegate.initialize();
        game = g;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        if (id == :pause) { game.pauseResume(); }
        else if (id == :undo) { game.undo(); }
        else if (id == :round) { game.newRound(); }
        else if (id == :save) { game.save(); }
        else if (id == :discard) {
            WatchUi.pushView(new WatchUi.Confirmation("Discard this game?"), new AVMDiscardDelegate(game), WatchUi.SLIDE_UP);
        }
        WatchUi.requestUpdate();
    }
}

class AVMDiscardDelegate extends WatchUi.ConfirmationDelegate {
    hidden var game;

    function initialize(g as AVMGame) {
        ConfirmationDelegate.initialize();
        game = g;
    }

    function onResponse(response as WatchUi.Confirm) as Boolean {
        if (response == WatchUi.CONFIRM_YES) { game.discard(); }
        WatchUi.requestUpdate();
        return true;
    }
}
