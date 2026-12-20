// Maximize new Ghostty windows on the next Qt event loop tick.
// Works around Ghostty's GTK4 startup race where `maximize = true` and KWin's
// initial maximize window rule are dropped before the window maps on KDE/KWin.
function maximizeGhostty(client) {
    if (!client || !client.normalWindow) return;

    var cls = (client.resourceClass || "").toString().toLowerCase();
    if (cls !== "com.mitchellh.ghostty" && cls !== "ghostty") return;

    var closed = false;
    if (client.closed) {
        client.closed.connect(function() { closed = true; });
    }

    var timer = new QTimer();
    timer.singleShot = true;
    timer.interval = 0;
    timer.timeout.connect(function() {
        if (!closed && client.maximizable) {
            client.setMaximize(true, true);
        }
    });
    timer.start();
}

if (workspace.windowAdded) {
    workspace.windowAdded.connect(maximizeGhostty);
} else if (workspace.clientAdded) {
    workspace.clientAdded.connect(maximizeGhostty);
}
