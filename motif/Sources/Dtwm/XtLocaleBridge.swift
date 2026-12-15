import CXT

/// Runs Xt's standard locale/language setup while keeping Xt's Xlib types
/// isolated from the application's CX11 imports.
func configureXtLanguage() {
    _ = XtSetLanguageProc(nil, nil, nil)
}
