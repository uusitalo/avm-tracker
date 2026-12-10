// AVM Tracker for Garmin – app entry.
import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class AVMApp extends Application.AppBase {
    hidden var game = null;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state as Dictionary?) as Void {
        game = new AVMGame();
    }

    function onStop(state as Dictionary?) as Void {
        if (game != null) { game.shutdown(); }
    }

    function getInitialView() {
        return [new AVMView(game), new AVMDelegate(game)];
    }
}
