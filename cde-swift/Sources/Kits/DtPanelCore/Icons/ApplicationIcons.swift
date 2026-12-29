/// The icons of installed applications, by the `Icon=` of their .desktop files.
///
/// An application that does what one of the icons of assets/icons shows
/// (LibreOffice Calc: a spreadsheet, Nautilus: a file manager) gets that
/// icon. One known by its own mark (Firefox, GIMP) keeps it, and gets the
/// icon of its kind only where its own is not installed.
enum ApplicationIcons {
    /// The names to look for, in order; nil for an unknown application.
    static func names(for icon: String) -> [String]? {
        let key = key(of: icon)
        if let office = office(icon.lowercased()) { return [office, icon] }
        if let name = kinds[key] { return [name, icon] }
        if let name = marks[key] { return [icon, name] }
        return nil
    }

    /// "org.gnome.Calculator" -> "calculator", "firefox-esr" as it is.
    static func key(of icon: String) -> String {
        let parts = icon.lowercased().split(separator: ".")
        return parts.count >= 3 ? String(parts[parts.count - 1]) : icon.lowercased()
    }

    /// "libreoffice-writer", "libreoffice24.2-calc", "libreofficedev-math",
    /// "org.libreoffice.LibreOffice.impress", "openoffice4-draw".
    private static func office(_ icon: String) -> String? {
        guard icon.contains("libreoffice") || icon.contains("openoffice") else { return nil }
        let part = icon.split(whereSeparator: { $0 == "-" || $0 == "." }).last.map(String.init) ?? ""
        return offices[part] ?? "applications-office"
    }

    private static let offices = [
        "writer": "x-office-document", "calc": "x-office-spreadsheet", "impress": "x-office-presentation",
        "draw": "x-office-drawing", "base": "office-database", "math": "x-office-document",
    ]

    private static func table(_ groups: [(String, String)]) -> [String: String] {
        var result: [String: String] = [:]
        for (icon, names) in groups {
            for name in names.split(separator: " ") { result[String(name)] = icon }
        }
        return result
    }

    static let kinds = table([
        ("accessories-calculator", "calculator gnome-calculator kcalc mate-calc galculator qalculate xcalc deepin-calculator"),
        ("accessories-character-map", "characters gucharmap kcharselect gnome-characters"),
        ("accessories-screenshot-tool",
         "screenshot spectacle flameshot applets-screenshooter xfce4-screenshooter gnome-screenshot lximage-qt-screenshot"),
        ("accessories-text-editor",
         "texteditor gedit kate kwrite mousepad pluma leafpad l3afpad featherpad xed gnome-text-editor notepadqq"),
        ("system-file-manager",
         "nautilus thunar org.xfce.thunar dolphin nemo pcmanfm pcmanfm-qt files caja konqueror spacefm"),
        ("utilities-terminal",
         "terminal gnome-terminal konsole xfce4-terminal mate-terminal lxterminal qterminal terminator tilix console"
             + " xterm-color xterm-color_48x48 mini.xterm xterm uxterm rxvt urxvt rxvt-unicode ptyxis org.xfce.terminal"),
        ("utilities-system-monitor",
         "systemmonitor gnome-system-monitor ksysguard plasma-systemmonitor mate-system-monitor htop btop xfce4-taskmanager"
             + " org.xfce.taskmanager lxtask qps"),
        ("multimedia-photo-viewer", "eog loupe gwenview ristretto org.xfce.ristretto gthumb eom gpicview lximage-qt feh nomacs qimgv"),
        ("application-pdf", "evince papers atril zathura mupdf qpdfview xreader"),
        ("package-x-generic", "ark xarchiver lxqt-archiver"),
        ("x-office-calendar", "gnome-calendar org.gnome.calendar korganizer orage xfce4-calendar"),
        ("system-software-install",
         "discover plasmadiscover gnome-software org.gnome.software pamac system-software-package-manager octopi gdebi"),
        ("system-software-update", "software-properties-gtk software-properties update-manager mintupdate"),
        ("system-users", "config-users users-admin user-manager"),
        ("org.gnome.font-viewer", "font-viewer gnome-font-viewer font-manager kfontview"),
        ("printer", "system-config-printer cups printers"),
        ("drive-harddisk",
         "gparted diskutility gnome-disks org.gnome.diskutility baobab partitionmanager filelight org.gnome.baobab"),
        ("network-firewall", "gufw firewall-config"),
        ("network-wireless", "nm-connection-editor networkmgr wpa_gui"),
        ("bluetooth", "blueman bluedevil bluetoothctl"),
        ("multimedia-volume-control", "pavucontrol pavucontrol-qt kmix qasmixer mixer"),
        ("preferences-desktop-display", "arandr lxrandr"),
        ("preferences-desktop-locale", "fcitx fcitx5 im-config org.fcitx.fcitx5"),
        ("ibus-setup", "ibus-setup ibus"),
        ("camera-web", "cheese kamoso guvcview"),
        ("system-help", "yelp khelpcenter"),
    ])

    static let marks = table([
        ("applications-internet",
         "firefox firefox-esr chromium chromium-browser google-chrome brave-browser brave-desktop opera vivaldi epiphany falkon"
             + " qutebrowser midori netsurf seamonkey librewolf waterfox microsoft-edge torbrowser filezilla transmission"
             + " qbittorrent deluge ktorrent"),
        ("mail-send-receive", "thunderbird thunderbird-esr evolution geary kmail claws-mail sylpheed betterbird"),
        ("internet-chat", "pidgin hexchat telegram telegram-desktop desktop signal-desktop discord slack skypeforlinux element"
            + " element-desktop konversation polari quassel zoom teams"),
        ("applications-graphics", "gimp inkscape krita blender darktable rawtherapee mypaint pinta kolourpaint tuxpaint scribus dia xpaint"),
        ("applications-multimedia",
         "vlc mpv smplayer totem celluloid parole dragonplayer kodi audacity audacious rhythmbox clementine strawberry"
             + " obs kdenlive openshot shotcut handbrake elisa lollypop org.xfce.parole deadbeef"),
        ("media-optical", "brasero k3b xfburn"),
        ("applications-development",
         "code vscode visual-studio-code vscodium codium geany kdevelop qtcreator eclipse idea pycharm netbeans emacs vim gvim"
             + " nvim neovim sublime-text sublime_text codeblocks anjuta builder glade gitg git-cola meld git-gui"),
        ("applications-games", "steam lutris minecraft supertuxkart gnome-mines gnome-chess wesnoth 0ad heroic"),
        ("applications-science", "stellarium geogebra octave rstudio kalzium marble step maxima wxmaxima"),
        ("computer", "virtualbox virt-manager vmware-workstation vmware-player remmina gnome-boxes boxes qemu"),
        ("applications-office", "wps-office2019-kprometheus onlyoffice-desktopeditors abiword gnumeric calligra okular focuswriter"),
    ])
}
