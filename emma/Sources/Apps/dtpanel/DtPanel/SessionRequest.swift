/// What the panel asks of dtsession, exactly as dtwm does.
enum SessionRequest: String {
    case lock = "_DT_WM_LOCK_DISPLAY"
    case exit = "_DT_WM_EXIT_SESSION"
}
