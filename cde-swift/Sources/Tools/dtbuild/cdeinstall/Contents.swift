import CDEVersion
import DtBuildCore
import Foundation

// MARK: What is built

/// The one Swift package of the desktop (cde-swift/), and where it builds.
let swiftPackage = "cde-swift"
let swiftScratch = "cde"

/// Linux-PAM has a program that checks the password of the user who runs it,
/// the BSDs have none.
#if os(Linux)
let passwordPrograms: [String] = []
#else
let passwordPrograms = ["dtcheckpass"]
#endif

/// Packages with one program of the same name.
let desktopPrograms = ["dtstyle", "dtscreen", "dthello", "dtcalc", "dtcreate", "dtprintinfo", "dtpdm", "dtcm", "dtcontrol",
                       "dttaskman", "dtwelcome", "dtshutdown", "dtlock"] + passwordPrograms

/// (program, names it is installed as)
let binaries: [(String, [String])] = [
    ("dtfile", ["dtfile"]), ("dtfile_copy", ["dtfile_copy"]),
    ("dtpad", ["dtpad"]), ("dtpanel", ["dtpanel"]),
    ("dticon-swift", ["dticon-swift", "dticon"]),
    ("dtwm-swift", ["dtwm-swift", "dtwm"]), ("mwm-swift", ["mwm-swift", "mwm"]),
    ("dtsession-swift", ["dtsession-swift", "dtsession"]),
    ("dtlogin-swift", ["dtlogin-swift", "dtlogin"]),
    ("dtgreet-swift", ["dtgreet-swift", "dtgreet"]),
    ("dtchooser-swift", ["dtchooser-swift", "dtchooser"]),
    ("dtterm", ["dtterm"]),
    ("dtcm_insert", ["dtcm_insert"]), ("dtcm_delete", ["dtcm_delete"]),
    ("dtcm_lookup", ["dtcm_lookup"]),
]
  + ["dtaction", "dtexec", "dtdbcache", "dtdspmsg", "dterror", "dtsearchpath", "dtappgather", "dttypes"]
    .map { ($0, [$0]) }
  + desktopPrograms.map { ($0, [$0]) }

/// Programs installed setuid root. The dynamic linker ignores $ORIGIN in
/// them, so they carry the Swift runtime inside.
let setuidPrograms = ["dtappgather"] + passwordPrograms

/// Wallpapers installed unless --wallpapers=all: the whole set is ~700 MB.
let wallpaperSelection = [
    "default.jpg", "explorer_green_day.jpg", "explorer_orange_sunset.jpg", "northern-night.jpg",
    "mountain-with-snow.jpg", "lake-mcdonald.jpg", "nature.jpg", "fantasy-mountain2.jpg",
    "lofoten1.jpg", "sand-dunes.jpg", "deer_and_sunset.jpg", "stars-as-minimal.jpg",
    "blackhole.jpg", "space-city.jpg", "orange-desert.jpg", "frequency.jpg", "dunes-sun.jpg",
    "sunset_layers.png", "minimal-boxes.jpg", "tree.jpg",
]

// MARK: Data

/// session-files: (template in utils/, name)
let sessionTemplates: [(String, String)] = [
    ("dtlogin/0060.dtsysenv.src", "0060.dtsysenv"), ("dtlogin/Xaccess.src", "Xaccess"), ("dtlogin/Xconfig.src", "Xconfig"),
    ("dtlogin/Xfailsafe.src", "Xfailsafe"), ("dtlogin/Xreset.src", "Xreset"),
    ("dtlogin/Xresources.src", "Xresources"), ("dtlogin/Xservers.src", "Xservers"),
    ("dtlogin/Xsession.src", "Xsession"), ("dtlogin/Xsetup.src", "Xsetup"),
    ("dtlogin/Xstartup.src", "Xstartup"), ("dtlogin/current.session.src", "current.session"),
    ("dtlogin/display.current.session.src", "display.current.session"),
    ("dtlogin/display.home.session.src", "display.home.session"),
    ("dtlogin/home.session.src", "home.session"),
    ("dtlogin/dtprofile.src", "dtprofile"),
    ("dtsession/sys.font.src", "sys.font"),
    ("dtsession/sys.resources.src", "sys.resources"), ("dtsession/sys.session.src", "sys.session"),
    ("dtwm/Dtwm.defs.src", "Dtwm.defs"), ("dtwm/sys.dtwmrc.src", "sys.dtwmrc"),
    ("dtstyle/Palettes.src", "Palettes"),
    ("dtsearchpath/0010.dtpaths.src", "0010.dtpaths"),
    ("dtsearchpath/0030.dttmpdir.src", "0030.dttmpdir"),
]

/// The types and front panel that get the texts of localized/C.
let localizedTypes = """
    autoStart.dt user-prefs.dt uxstd.dt dt.dt develop.dt datatypes.dt dtappman.dt dtfile.dt
    dtpad.dt xclients.dt dthelp.dt print.dt dtmail.dt
    dtwm.fp dtscreen.dt dtcm.dt miscActions.dt miscImages.dt IconBrowse.dt
    DisplayImage.dt DisplayPDF.dt DisplayVideo.dt DisplayPS.dt videoTypes.dt Education.dt
    gcompris.dt geogebra.dt stellarium.dt tuxpaint.dt dreamchess.dt eboard.dt Games.dt
    ktuberling.dt lbreakout2.dt powermanga.dt pychess.dt supertux.dt xboard.dt fontforge.dt
    gimp.dt Graphics.dt inkscape.dt okular.dt xv.dt chromium.dt firefox.dt Internet.dt
    nxclient.dt skype.dt thunderbird.dt amarok.dt brasero.dt k3b.dt k9copy.dt Media_Tools.dt
    pavucontrol.dt rhythmbox.dt rosegarden.dt sound-juicer.dt vlc.dt xine.dt
    libreoffice-base.dt libreoffice-calc.dt libreoffice-draw.dt libreoffice-impress.dt
    libreoffice-main.dt libreoffice-math.dt libreoffice-writer.dt nedit.dt Office.dt
    xournal.dt caja.dt engrampa.dt file-roller.dt firestarter.dt pgadmin.dt synaptic.dt
    System.dt virtualbox.dt wicd.dt acroread.dt emacs.dt gv.dt kile.dt mgv.dt TeX.dt xdvi.dt
    xpdf.dt
    """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)

/// config files: (name, made from, message file)
let configFiles: [(String, String, String)] = [
    ("sys.resources", "sys.resources", "sys.resources"), ("sys.session", "sys.session", "sys.session"),
    ("sys.font", "sys.font", "sys.font"), ("sys.dtwmrc", "sys.dtwmrc", "sys.dtwmrc"),
    ("Xresources", "Xresources", "Xresources"),
]
/// The session files, installed as Xresources.d/NNNN.session.
let sessionResources: [(String, String)] = [
    ("0100.session", "current.session"), ("0120.session", "home.session"),
    ("0140.session", "display.current.session"), ("0160.session", "display.home.session"),
]

/// The application manager: group and the actions in it.
let appManager: [(String, [String])] = [
    ("Desktop_Apps", ["DtPrintManager", "Dtcreate", "Dtstyle",
                      "Dttrash", "Dtterm", "Dtpad", "Dticon", "Dtcm",
                      "Dtfile", "Dtcalc"]),
    ("Graphics", ["xv", "fontforge", "gimp", "inkscape", "okular"]),
    ("Internet", ["firefox", "nxclient", "thunderbird", "skype", "chromium"]),
    ("Games", ["pychess", "powermanga", "eboard", "supertux", "dreamchess", "lbreakout2", "gcompris",
               "xboard", "ktuberling"]),
    ("TeX", ["xdvi", "acroread", "xpdf", "TeX", "mgv", "emacs", "gv", "kile", "xournal"]),
    ("Office", ["nedit", "libreoffice-calc", "libreoffice-writer", "acroread", "xpdf", "libreoffice-draw",
                "libreoffice-base", "libreoffice-main", "libreoffice-math", "libreoffice-impress", "xournal"]),
    ("System", ["caja", "firestarter", "virtualbox", "engrampa", "wicd", "synaptic", "file-roller", "pgadmin"]),
    ("Desktop_Tools", ["Rm", "DttermRlogin", "Env", "Uncompress", "Xclipboard", "Xwd", "XtermRlogin", "Xload",
                       "DttermConsole", "Compress", "Tar", "DuSort", "TarList", "DttermErrorlog", "Xprop",
                       "XclockDig", "Spell", "Xterm", "Diff", "Xdpyinfo", "Xrefresh", "Grep", "ReloadApps",
                       "Xlsfonts", "RestorePanel", "Df", "Xwud", "SaveSession", "Make", "ExecuteCmd", "CodeGen",
                       "ReloadResources", "TarUnpack", "Dttypes", "Vi", "Wc", "Xfd", "File", "ReloadActions",
                       "Xwininfo", "Nm", "Bitmap", "DtwmrcEdit"]),
    ("Media_Tools", ["k3b", "rhythmbox", "xine", "vlc", "rosegarden", "pavucontrol", "sound-juicer", "amarok",
                     "brasero", "k9copy"]),
    ("Education", ["tuxpaint", "gcompris", "stellarium", "geogebra"]),
    ("Information", ["OpenDtIntro"]),
]

/// Desktop operations a program does when D-Bus starts it for a request:
/// (operation, program).
let busActivated = [("DtDtsCache", "dtdbcache")]

/// The .in templates that configure filled in; made into build/contrib for packagers.
let contribTemplates = [
    "contrib/desktopentry/cde.desktop", "contrib/rc/systemd/dtlogin.service",
    "contrib/rc/linux/dtlogin", "contrib/rc/freebsd/dtlogin", "contrib/rc/netbsd/dtlogin",
    "contrib/rc/openbsd/dtlogin", "contrib/desktop2dt/desktop2dt",
]
