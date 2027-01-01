import EDSBus
import DtPanelCore
import MotifControls
import MotifDesktop

// The panel settings of the user (~/.dt/panel-applets), shared with dtwm's
// panel and changed by the Control Panel.
extension PanelApp {
    func readPanelSettings() {
        launchFace = LaunchButtonFace(AppletSettings())
        let content = DesktopLogo.launchButton(launchFace, directories: locator.directories)
        launchContent = content
        launchWidth = PanelLayout.launchTextWidth
        if content.logo != nil { canvas.withCairo { launchWidth = PanelControls.launchButtonWidth($0, content) } }
        relayoutIfNeeded(force: true)
        needsRedraw = true
    }

    /// Without a session bus a change is seen at the next start.
    func observePanelSettings() {
        guard let bus = try? DesktopBus() else { return }
        let mailbox = mailbox
        try? bus.observe([DesktopOperation.panelAppletsChanged]) { [weak self] _, _ in
            mailbox.post { self?.readPanelSettings() }
        }
        settingsBus = bus
    }
}
