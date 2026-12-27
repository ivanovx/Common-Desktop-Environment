import CX11

/// The screen saver and lock resources (C smSaverRes); -1 when not set.
struct SaverResources {
    var cycleTimeout = -1
    var lockTimeout = -1
    var saverTimeout = -1
    var random = false
    var saverList = ""
}
