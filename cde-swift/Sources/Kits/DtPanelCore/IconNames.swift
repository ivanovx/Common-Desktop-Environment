/// The SVG icons of CDE (assets/icons, elementary) use freedesktop names, while
/// types, the front panel and the programs ask for the old CDE names
/// (`Dtcalc`, `Fpterm`, `DtdirB`...). Each CDE name maps to freedesktop names,
/// tried in order; an application's own name (firefox, gimp) is tried first,
/// so the system's icon theme can supply it.
public enum IconNames {
    public static let freedesktop: [String: [String]] = [
        // Front panel
        "Fpapps": ["applications-other"], "Fpclock": ["preferences-system-time"],
        "Fpexit": ["system-log-out"], "Fpfphlp": ["help-contents"], "Fphelp": ["system-help"],
        "Fphome": ["user-home"], "Fplock": ["system-lock-screen"], "Fppenpd": ["accessories-text-editor"],
        "Fpprnt": ["printer"], "FpPrtmg": ["printer"], "Fpstyle": ["preferences-desktop"],
        "Fpterm": ["utilities-terminal"], "Fptrsh": ["user-trash"], "Fptrsh7": ["user-trash-full"],
        "FpCM": ["x-office-calendar"], "Fpmail": ["mail-send-receive"],
        "DthonFP": ["help-contents"], "Dthover": ["help-about"],

        // Programs and actions
        "Dtapps": ["applications-other"], "Dthome": ["user-home"], "Dthelp": ["system-help"],
        "Dtkey": ["system-lock-screen"], "Dtfolder": ["folder"], "DtBldr": ["applications-development"],
        "application-exit": ["system-log-out"], "help-browser": ["system-help"],
        "user-desktop": ["user-home"], "applications-system": ["preferences-system"],
        "applications-education": ["applications-science"],
        "Dtcalc": ["accessories-calculator"], "Dtterm": ["utilities-terminal"],
        "Dtpenpd": ["accessories-text-editor"], "Dtpad": ["accessories-text-editor"],
        "DtCM": ["x-office-calendar"], "Dtcm": ["x-office-calendar"], "DtCMapt": ["appointment-new"],
        "DtMail": ["mail-inbox"], "Dtmail": ["mail-inbox"], "DtMnew": ["mail-unread"],
        "DtbigM": ["mail-message-new"], "Dtpaint": ["applications-graphics"],
        "Dticon": ["applications-graphics"], "Dtstyle": ["preferences-desktop"],
        "Dtfile": ["system-file-manager"], "Dtload": ["utilities-system-monitor"],
        "Dtdgclk": ["preferences-system-time"], "Dtexec": ["system-run"], "Dtactn": ["system-run"],
        "Dtrunpn": ["system-run"], "Dtfpcfg": ["preferences-desktop"], "Dtshred": ["edit-delete"],
        "Dttrsh": ["user-trash"], "Dtmosaic": ["applications-internet"],
        "SDtwebbr": ["applications-internet"], "SDturlweb": ["applications-internet"],
        "DtPrtun": ["printer"], "Dtprtmg": ["printer"], "Dtmagtp": ["drive-removable-media"],

        // Style Manager (dtstyle) and its dialogs
        "DtColor": ["preferences-desktop-theme"], "DtFont": ["preferences-desktop-font"],
        "DtBkdrp": ["preferences-desktop-wallpaper"], "DtKeybd": ["preferences-desktop-keyboard", "input-keyboard"],
        "DtMouse": ["input-mouse"], "DtBeep": ["multimedia-volume-control"],
        "DtScrn": ["preferences-desktop-display", "video-display"], "DtDtwm": ["preferences-desktop-workspaces"],
        "DtStart": ["preferences-system"],

        // Calendar views (dtcm)
        "DtCMday": ["x-office-calendar"], "DtCMwk": ["x-office-calendar"], "DtCMmth": ["x-office-calendar"],
        "DtCMyr": ["x-office-calendar"], "DtCMtdo": ["x-office-calendar"],

        // Print Manager (dtprintinfo), the panel's printer and trash animations
        "DtPrtjb": ["document-print"], "Dtplus": ["list-add"], "Dtminus": ["list-remove"],
        "Fpprnt1": ["printer"], "Fpprnt2": ["printer"], "Fpprnt3": ["printer"], "Fpprnt4": ["printer"],
        "Fpprnt5": ["printer"], "Fpprnt6": ["printer"], "Fpprnt7": ["printer"], "Fpprnt8": ["printer"],
        "Fpprnt9": ["printer"], "FpprntA": ["printer"], "FpprntB": ["printer"],
        "Fptrsh1": ["user-trash-full"], "Fptrsh2": ["user-trash-full"], "Fptrsh3": ["user-trash-full"],
        "Fptrsh4": ["user-trash-full"], "Fptrsh5": ["user-trash-full"], "Fptrsh6": ["user-trash-full"],
        "Fpfpmin": ["go-down"], "Dtqinfo": ["dialog-information"],
        "mp3": ["audio-x-generic"], "xdvi": ["xdvi", "x-office-document"],

        // Help and information
        "Dthtop": ["system-help"], "Dthvol": ["help-contents"], "Dtinfo": ["help-contents"],
        "Dtinf": ["dialog-information"], "Dtinlib": ["library-places"], "Dtmanpg": ["help-contents"],
        "Dtainfo": ["help-contents"], "DtRdMe": ["text-x-readme"],

        // Application Manager groups
        "Dtadskt": ["applications-accessories"], "Dtagen": ["applications-other"],
        "Dtagup": ["go-up"], "Dtasys": ["preferences-system"], "Dtautil": ["applications-utilities"],
        "Dtapplications-multimedia": ["applications-multimedia"], "DtEducation": ["applications-science"],
        "DtGamesCards": ["applications-games"], "DtGraphics": ["applications-graphics"],
        "DtOffice": ["applications-office"], "DtSystem": ["preferences-system"],
        "TeXGroup": ["text-x-tex"],

        // Folders
        "DtdirB": ["folder"], "DtdirBO": ["folder-open"], "DtdirR": ["folder-remote"],
        "Dtdirlk": ["folder"], "Dtdirnw": ["folder-new"], "Dtdirup": ["go-up"],

        // File types
        "Dtdata": ["text-x-generic"], "Dtbin": ["application-x-executable"],
        "Dtbinml": ["application-octet-stream"], "Dtcore": ["application-octet-stream"],
        "Dtbitmp": ["image-x-generic"], "Dtpixmp": ["image-x-generic"], "Dtimage": ["image-x-generic"],
        "Dtxwd": ["image-x-generic"], "Dtaudio": ["audio-x-generic"], "video": ["video-x-generic"],
        "Dtbshll": ["text-x-script"], "Dtcshll": ["text-x-script"], "Dtkshll": ["text-x-script"],
        "Dtdtksh": ["text-x-script"], "DtdotC": ["text-x-csrc"], "DtC++": ["text-x-csrc"],
        "DtdotH": ["text-x-chdr"], "Dtimake": ["text-x-makefile"], "Dtuil": ["text-x-generic"],
        "Dtcat": ["text-x-gettext-translation"], "Dtcmprs": ["package-x-generic"],
        "Dtshar": ["package-x-generic"], "Dtuuncd": ["package-x-generic"],
        "Dtdt": ["application-x-desktop"], "Dthtml": ["text-html"], "SDthtml": ["text-html"],
        "Dtps": ["x-office-document"], "Dtpcl": ["document-print"], "Dtpodt": ["x-office-document"],

        // Applications from contrib types: their own name first (system theme).
        "acroread": ["acroread", "application-pdf"], "xpdf": ["xpdf", "application-pdf"],
        "okular": ["okular", "application-pdf"], "gv": ["gv", "application-pdf"],
        "mgv": ["mgv", "application-pdf"], "dvi": ["x-office-document"],
        "emacs": ["emacs", "accessories-text-editor"], "nedit": ["nedit", "accessories-text-editor"],
        "xournal": ["xournal", "accessories-text-editor"], "xv": ["xv", "image-x-generic"],
        "libreoffice-main": ["libreoffice-main", "applications-office"],
        "libreoffice-writer": ["libreoffice-writer", "x-office-document"],
        "libreoffice-calc": ["libreoffice-calc", "x-office-spreadsheet"],
        "libreoffice-impress": ["libreoffice-impress", "x-office-presentation"],
        "libreoffice-draw": ["libreoffice-draw", "x-office-drawing"],
        "libreoffice-base": ["libreoffice-base", "office-database"],
        "libreoffice-math": ["libreoffice-math", "x-office-document"],
        "thunderbird": ["thunderbird", "mail-send-receive"], "skype": ["skype", "internet-chat"],
        "chrome": ["google-chrome", "chromium", "applications-internet"],
        "firefox": ["firefox", "applications-internet"],
        "nxclient-desktop": ["nxclient-desktop", "computer"], "nxclient-icon": ["nxclient-icon", "computer"],
        "camera": ["camera-photo"], "date_time": ["preferences-system-time"],
        "devices_app": ["computer"], "group_app": ["system-users"], "lvm_app": ["drive-harddisk"],
        "printer_app": ["printer"], "show_sch": ["x-office-calendar"],
        "e_i_app": ["applications-utilities"], "i_a_app": ["applications-utilities"],
        "i_s_app": ["applications-utilities"], "m_i_app": ["applications-utilities"],
        "arizona": ["applications-games"], "dreamchess": ["dreamchess", "applications-games"],
        "eboard": ["eboard", "applications-games"], "pychess": ["pychess", "applications-games"],
        "xboard": ["xboard", "applications-games"], "supertux": ["supertux", "applications-games"],
        "powermanga": ["powermanga", "applications-games"], "lbreakout2": ["lbreakout2", "applications-games"],
        "ktuberling": ["ktuberling", "applications-games"],
        "vlc": ["vlc", "multimedia-player"], "xine": ["xine", "multimedia-player"],
        "amarok": ["amarok", "multimedia-player"], "rhythmbox": ["rhythmbox", "multimedia-player"],
        "sound-juicer": ["sound-juicer", "media-optical"], "brasero": ["brasero", "media-optical"],
        "k3b": ["k3b", "media-optical"], "k9copy": ["k9copy", "media-optical"],
        "synaptic": ["synaptic", "system-software-install"],
        "virtualbox": ["virtualbox", "computer"], "wicd": ["wicd", "network-wireless"],
        "firestarter": ["firestarter", "network-firewall"],
        "caja": ["caja", "system-file-manager"], "engrampa": ["engrampa", "package-x-generic"],
        "file-roller": ["file-roller", "package-x-generic"],
        "fontforge": ["fontforge", "org.gnome.font-viewer"], "gimp": ["gimp", "applications-graphics"],
        "inkscape": ["inkscape", "applications-graphics"], "tuxpaint": ["tuxpaint", "applications-graphics"],
        "gcompris": ["gcompris", "applications-science"], "geogebra": ["geogebra", "applications-science"],
        "stellarium": ["stellarium", "applications-science"], "kile": ["kile", "text-x-tex"],
        "pgadmin3": ["pgadmin3", "office-database"], "rosegarden": ["rosegarden", "applications-multimedia"],
    ]

    /// The names to look for, most specific first: the mapped freedesktop
    /// names, then `name` itself.
    public static func candidates(for name: String) -> [String] {
        var names = freedesktop[name] ?? []
        if !names.contains(name) { names.append(name) }
        return names
    }
}
