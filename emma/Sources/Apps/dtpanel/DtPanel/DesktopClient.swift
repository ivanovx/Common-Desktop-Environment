import CX11

struct DesktopClient: Equatable {
    var window: Window
    var title: String
    var isActive: Bool
    var isMinimized: Bool
}
