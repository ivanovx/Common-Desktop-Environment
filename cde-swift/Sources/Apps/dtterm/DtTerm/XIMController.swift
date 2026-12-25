import DtTermSystem
import Glibc

/// Owns the XIM input method/context using Xlib's native C ABI loaded at runtime.
/// XCreateIC is variadic, so its fixed argument list is expressed as a matching
/// C-callable function pointer rather than a C source shim.
final class XIMController {
    private typealias OpenIM = @convention(c) (
        OpaquePointer?, OpaquePointer?, UnsafeMutablePointer<CChar>?, UnsafeMutablePointer<CChar>?
    ) -> OpaquePointer?
    private typealias CloseIM = @convention(c) (OpaquePointer?) -> Int32
    private typealias CreateIC = @convention(c) (
        OpaquePointer?, UnsafePointer<CChar>?, UInt,
        UnsafePointer<CChar>?, UInt,
        UnsafePointer<CChar>?, UInt,
        UnsafePointer<CChar>?
    ) -> OpaquePointer?
    private typealias DestroyIC = @convention(c) (OpaquePointer?) -> Void
    private typealias SetICFocus = @convention(c) (OpaquePointer?) -> Void
    private typealias LookupString = @convention(c) (
        OpaquePointer?, UnsafeMutablePointer<XKeyEvent>?, UnsafeMutablePointer<CChar>?,
        Int32, UnsafeMutablePointer<KeySym>?, UnsafeMutablePointer<Int32>?
    ) -> Int32
    private typealias SetLocaleModifiers = @convention(c) (UnsafePointer<CChar>?) -> UnsafeMutablePointer<CChar>?

    private let library: UnsafeMutableRawPointer?
    private let inputMethod: OpaquePointer?
    private let inputContext: OpaquePointer?
    private let closeIM: CloseIM?
    private let destroyIC: DestroyIC?
    private let setICFocus: SetICFocus?
    private let unsetICFocus: SetICFocus?
    private let lookupString: LookupString?

    init(display: OpaquePointer, window: Window) {
        library = dlopen("libX11.so.6", RTLD_NOW | RTLD_LOCAL)
        guard let library,
              let openSymbol = dlsym(library, "XOpenIM"),
              let closeSymbol = dlsym(library, "XCloseIM"),
              let createSymbol = dlsym(library, "XCreateIC"),
              let destroySymbol = dlsym(library, "XDestroyIC"),
              let focusSymbol = dlsym(library, "XSetICFocus"),
              let unsetSymbol = dlsym(library, "XUnsetICFocus"),
              let lookupSymbol = dlsym(library, "Xutf8LookupString"),
              let modifiersSymbol = dlsym(library, "XSetLocaleModifiers") else {
            inputMethod = nil; inputContext = nil
            closeIM = nil; destroyIC = nil; setICFocus = nil; unsetICFocus = nil; lookupString = nil
            return
        }

        let open = unsafeBitCast(openSymbol, to: OpenIM.self)
        let close = unsafeBitCast(closeSymbol, to: CloseIM.self)
        let create = unsafeBitCast(createSymbol, to: CreateIC.self)
        let modifiers = unsafeBitCast(modifiersSymbol, to: SetLocaleModifiers.self)
        _ = "".withCString { modifiers($0) }
        let im = open(display, nil, nil, nil)
        inputMethod = im
        closeIM = close
        destroyIC = unsafeBitCast(destroySymbol, to: DestroyIC.self)
        setICFocus = unsafeBitCast(focusSymbol, to: SetICFocus.self)
        unsetICFocus = unsafeBitCast(unsetSymbol, to: SetICFocus.self)
        lookupString = unsafeBitCast(lookupSymbol, to: LookupString.self)

        guard let im else { inputContext = nil; return }
        // XIMPreeditNothing | XIMStatusNothing; these are the standard
        // no-inline-composition style used by terminal widgets.
        let context = "inputStyle".withCString { inputStyle in
            "clientWindow".withCString { clientWindow in
                "focusWindow".withCString { focusWindow in
                    create(im, inputStyle, 0x408, clientWindow, UInt(window),
                           focusWindow, UInt(window), nil)
                }
            }
        }
        inputContext = context
    }

    var isAvailable: Bool { inputContext != nil }

    func setFocus() { if let inputContext { setICFocus?(inputContext) } }
    func unsetFocus() { if let inputContext { unsetICFocus?(inputContext) } }

    func lookup(event: inout XKeyEvent, buffer: UnsafeMutablePointer<CChar>, capacity: Int32,
                keysym: inout KeySym, status: inout Int32) -> Int32? {
        guard let inputContext, let lookupString else { return nil }
        return lookupString(inputContext, &event, buffer, capacity, &keysym, &status)
    }

    deinit {
        if let inputContext { destroyIC?(inputContext) }
        if let inputMethod { _ = closeIM?(inputMethod) }
        if let library { _ = dlclose(library) }
    }
}
