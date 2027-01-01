import EDSText
import CX11
import MotifGraphics
import MotifX11
import DtwmCore
import Foundation
#if canImport(Glibc)
import Glibc
#endif

// MWM f.* function execution.
extension WindowManager {
    func execute(_ action: MwmAction, for managed: ManagedWindow?, timestamp: Time) {
        switch action {
        case .nextKey(let group):
            cycleFocus(backward: false, timestamp: timestamp, group: group)
        case .previousKey(let group):
            cycleFocus(backward: true, timestamp: timestamp, group: group)
        case .nextWorkspace:
            selectWorkspace((workspaces.current + 1) % workspaces.count)
        case .previousWorkspace:
            selectWorkspace((workspaces.current + workspaces.count - 1) % workspaces.count)
        case .goToWorkspace(let name):
            if let index = workspaces.index(named: name) ?? edsBridge?.workspaceIndex(named: name) {
                selectWorkspace(index)
            } else {
                report("unknown workspace in f.goto_workspace: \(name)")
            }
        case .createWorkspace(let name):
            createWorkspace(named: name)
        case .deleteWorkspace(let name):
            deleteWorkspace(named: name)
        case .changeWorkspaceTitle(let specification):
            changeWorkspaceTitle(specification)
        case .workspacePresence:
            guard let managed else {
                report("f.workspace_presence requires a client window")
                return
            }
            showWorkspacePresence(for: managed)
        case .rename:
            guard let managed else {
                report("f.rename requires a client window")
                return
            }
            showInstantTitleDialog(for: transientLeader(of: managed))
        case .version:
            showVersionDialog()
        case .occupyAllWorkspaces:
            if let managed {
                applyWorkspacePresence(nil, to: managed)
            }
        case .removeFromWorkspace:
            if let managed { removeFromCurrentWorkspace(managed) }
        case .lower(let argument):
            if let target = functionWindowTarget(argument, fallback: managed) {
                lowerTransientFamily(target)
            }
        case .raise(let argument):
            if let target = functionWindowTarget(argument, fallback: managed) {
                raiseTransientFamily(target)
            }
        case .raiseLower:
            if let managed { toggleStacking(managed) }
        case .kill:
            if let managed { requestClose(managed) }
        case .restore:
            if let managed { restore(managed) }
        case .minimize:
            if let managed { minimize(managed) }
        case .maximize:
            if let managed { maximize(managed) }
        case .normalize:
            if let managed { restore(managed) }
        case .normalizeAndRaise(let argument):
            if let target = functionWindowTarget(argument, fallback: managed) {
                restoreAndRaise(target, timestamp: timestamp)
            }
        case .restoreAndRaise:
            if let managed { restoreAndRaise(managed, timestamp: timestamp) }
        case .circleDown(let group):
            circleWindows(down: true, group: group)
        case .circleUp(let group):
            circleWindows(down: false, group: group)
        case .beep:
            XBell(display, 0)
        case .refresh:
            if resources.refreshByClearing { refreshWindowTree(root) }
            refreshWorkspaceWindows()
        case .refreshWindow:
            if let managed {
                XClearArea(display, managed.client, 0, 0, 0, 0, 1)
                draw(managed)
            }
        case .exec(let command):
            launch(command)
        case .focusKey:
            if let managed { activate(managed, timestamp: timestamp) }
        case .postWindowMenu:
            openMenu(
                named: managed?.clientResources.clientWindowMenu ?? resources.windowMenu,
                for: managed,
                at: nil
            )
        case .postRootMenu:
            openMenu(named: resources.rootMenu, for: nil, at: nil)
        case .menu(let name):
            openMenu(named: name, for: managed, at: nil)
        case .quit:
            closePopupMenu()
            requestQuit()
        case .exitSession:
            closePopupMenu()
            if !sendSessionManagerRequest(known.dtWmExitSession) {
                requestQuit()
            }
        case .lockDisplay:
            closePopupMenu()
            if !sendSessionManagerRequest(known.dtWmLockDisplay) {
                report("no EDS session manager is available to lock the display")
            }
        case .restart:
            closePopupMenu()
            if let onRestartRequested { onRestartRequested() }
            else { shouldQuit = true }
        case .nextColormap:
            if let target = managed ?? colormapFocusClient.flatMap({ windows[$0] }) {
                cycleColormap(for: target, backward: false)
            }
        case .previousColormap:
            if let target = managed ?? colormapFocusClient.flatMap({ windows[$0] }) {
                cycleColormap(for: target, backward: true)
            }
        case .focusColor:
            installActiveColormap()
        case .move:
            if let managed { beginInteractiveConfiguration(managed, resize: false) }
        case .resize:
            if let managed { beginInteractiveConfiguration(managed, resize: true) }
        case .nop:
            break
        case .separator, .title:
            report("configuration action is not yet executed: \(action)")
        case .unknown(let name, _):
            report("unsupported .mwmrc function \(name)")
        case .clientCommand(let id):
            invokeClientCommand(
                id,
                target: UInt64(truncatingIfNeeded: managed?.client ?? 0),
                timestamp: timestamp
            )
        case .packIcons:
            break // Minimized windows are in the task list, not on the desktop.
        case .passKeys:
            passKeyboardEventTo(timestamp: timestamp)
        case .screen(let name):
            warpToScreen(name)
        case .sendMessage(let number):
            if let managed {
                sendMotifMessage(number, to: managed.client)
            } else {
                report("f.send_msg requires a client context")
            }
        case .setBehavior:
            focusConfiguration.keyboard =
                focusConfiguration.keyboard == .explicit ? .pointer : .explicit
            report("keyboard focus policy switched to \(focusConfiguration.keyboard.rawValue)")
        case .invokeCommand(let name):
            invokeCommand(named: name, for: managed, timestamp: timestamp)
        case .toggleFrontPanel:
            frontPanel?.toggleVisibility()
        case .desktopAction(let specification):
            runDesktopAction(specification)
        case .cci:
            break
        }
    }

    /// f.version
    func showVersionDialog() {
        if versionDialog == nil {
            versionDialog = VersionDialog(blitter: blitter, root: root, router: router)
        }
        versionDialog?.show(
            screenWidth: DisplayScale.screenWidth(display, screen),
            screenHeight: DisplayScale.screenHeight(display, screen)
        )
    }

    /// f.raise_lower: lowers the topmost window, raises any other.
    func toggleStacking(_ managed: ManagedWindow) {
        var rootReturn: Window = 0
        var parentReturn: Window = 0
        var children: UnsafeMutablePointer<Window>?
        var count: UInt32 = 0
        if XQueryTree(display, root, &rootReturn, &parentReturn, &children, &count) != 0,
           let children {
            defer { XFree(children) }
            let top = (0..<Int(count)).reversed().first {
                clientForFrame[children[$0]] != nil
            }
            if top.map({ children[$0] }) == managed.frame {
                lowerTransientFamily(managed)
            } else {
                raiseTransientFamily(managed)
            }
        }
    }

    /// f.restore_and_raise and f.normalize_and_raise
    func restoreAndRaise(_ managed: ManagedWindow, timestamp: Time) {
        if managed.minimized {
            _ = deiconify(managed)
            if resources.deiconifyKeyFocus { activate(managed, timestamp: timestamp) }
        } else {
            restoreGeometry(managed)
            raiseTransientFamily(managed)
            if resources.raiseKeyFocus { activate(managed, timestamp: timestamp) }
        }
    }

    func requestQuit() {
        if let onQuitRequested { onQuitRequested() }
        else { shouldQuit = true }
    }

    /// f.invoke_command
    func invokeCommand(named name: String, for managed: ManagedWindow?, timestamp: Time) {
        guard let command = clientCommandRegistry.commands.values.first(where: {
            $0.name == name || $0.label == name
        }) else {
            report("f.invoke_command: unknown command \(name)")
            return
        }
        invokeClientCommand(
            command.id,
            target: UInt64(truncatingIfNeeded: managed?.client ?? 0),
            timestamp: timestamp
        )
    }

    /// f.action
    func runDesktopAction(_ specification: String) {
        guard let command = desktopActionController.command(
            forDesktopAction: specification
        ) else {
            report("f.action requires an EDS action name")
            return
        }
        launch(command)
    }

    func sendMotifMessage(_ number: UInt32, to client: Window) {
        props.sendClientMessage(to: client, window: client, type: known.motifWmMessages, data: (Int(number), 0, 0, 0, 0))
    }

    func launch(_ command: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        do {
            try process.run()
        } catch {
            report("cannot execute \(command): \(error)")
        }
    }

    func functionWindowTarget(
        _ specification: String?,
        fallback: ManagedWindow?
    ) -> ManagedWindow? {
        guard let specification else { return fallback }
        let value = specification.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty || value == "within" || value == "freeFamily" { return fallback }
        guard value.hasPrefix("-client") else {
            report("unsupported f.raise/f.lower client selector: \(value)")
            return nil
        }
        let query = value.dropFirst("-client".count)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        guard !query.isEmpty,
              let match = windows.values.first(where: {
                  $0.title.containsIgnoringCase(query)
              }) else {
            report("f.raise/f.lower could not find client '\(query)'")
            return nil
        }
        return match
    }
}
