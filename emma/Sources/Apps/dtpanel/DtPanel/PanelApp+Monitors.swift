import EDSWork
import DtPanelCore
import Foundation

/// The clock and the files behind MONITOR_TYPE, on timers of the X loop: a
/// panel without monitors wakes up once a minute.
extension PanelApp {
    private static let monitorInterval = 5.0

    /// The clock has no seconds, so it is drawn when the minute changes.
    func startClock() {
        state.now = Date()
        needsRedraw = true
        let elapsed = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        scheduler.schedule("clock", after: max(1, 60 - elapsed)) { [unowned self] in startClock() }
    }

    func startMonitors() {
        let paths = monitoredPaths()
        if !paths.isEmpty { readMonitors(paths) }
    }

    func monitorKey(_ c: ControlSpec) -> String { "\(c.containerName)/\(c.name)" }

    /// Off the X thread, since a mailbox can be on a server that hangs. The
    /// next reading waits for this one.
    private func readMonitors(_ paths: [String: String]) {
        let mailbox = mailbox
        BackgroundWork.run { [weak self] in
            let monitors = paths.mapValues(FileStatus.init(path:))
            mailbox.post { self?.show(monitors, of: paths) }
        }
    }

    private func show(_ monitors: [String: FileStatus], of paths: [String: String]) {
        if monitors.contains(where: { state.monitors[$0.key]?.hasContent != $0.value.hasContent }) { needsRedraw = true }
        state.monitors = monitors
        scheduler.schedule("monitors", after: Self.monitorInterval) { [unowned self] in readMonitors(paths) }
    }

    private func monitoredPaths() -> [String: String] {
        var paths: [String: String] = [:]
        for control in allControls() {
            switch control.monitorType {
            case .mail: paths[monitorKey(control)] = control.fileName ?? MailboxLocator.defaultPath()
            case .file: paths[monitorKey(control)] = control.fileName
            case .none: break
            }
        }
        return paths
    }

    private func allControls() -> [ControlSpec] {
        config.boxes.flatMap(\.controls).flatMap { [$0.control] + ($0.subpanel?.controls ?? []) }
            + (config.workspaceSwitch?.controls ?? [])
    }
}
