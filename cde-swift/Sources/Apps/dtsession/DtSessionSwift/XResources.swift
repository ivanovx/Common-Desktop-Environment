// X resources for the colour server: the database Xt would give a client
// (`XtDatabase`), and `_DtAddToResource`, which merges lines into the
// RESOURCE_MANAGER property of the root window.

import DtSvcCore
import CX11
import Foundation

func resourcePropertyAtom(_ display: OpaquePointer, _ which: ResourceProperties) -> Atom {
    XInternAtom(display, which == .resourceManager ? "RESOURCE_MANAGER" : "_DT_SM_PREFERENCES", 0)
}

/// `_DtGetResString`.
func readResourceProperty(_ display: OpaquePointer, _ which: ResourceProperties) -> String {
    WindowProperty.string(display, XRootWindow(display, 0), resourcePropertyAtom(display, which)) ?? ""
}

/// `_DtAddResString`: merges "tag: value" lines into the properties.
func addResourceString(_ display: OpaquePointer, _ text: String, _ targets: ResourceProperties) {
    guard !text.isEmpty else { return }
    let new = ResourceEntries(text)
    for which in [ResourceProperties.resourceManager, .preferences] where targets.contains(which) {
        let old = ResourceEntries(readResourceProperty(display, which))
        // The C buffer keeps its terminating NUL.
        WindowProperty.setString(display, XRootWindow(display, 0), resourcePropertyAtom(display, which),
                                 new.merged(over: old) + "\0")
        XSync(display, 0)
    }
}

/// `_DtAddToResource`.
func addToResourceManager(_ display: OpaquePointer, _ lines: String) {
    addResourceString(display, lines, [.resourceManager, .preferences])
}
