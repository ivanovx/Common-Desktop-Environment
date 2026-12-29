import CDEVersion
import DtBuildCore
import Foundation

extension Builder {
    // MARK: Templates

    func generate(_ template: String, _ d: [TemplateDefines.Define], comments: Bool = false) throws -> Data {
        Data(try Preprocessor.generate(template, defines: d, comments: comments))
    }

    var pamEnabled: Bool {
        o.pam ?? (fm.fileExists(atPath: l.pam) || fm.fileExists(atPath: "/etc/pam.d"))
    }

    func stageSessionFiles() throws {
        let dir = gen + "/session-files"
        try makeDirectory(dir)
        for (template, name) in sessionTemplates {
            try generate(src("utils/" + template), defines.session).write(to: URL(fileURLWithPath: dir + "/" + name))
        }
        func put(_ name: String, _ installed: String, _ mode: Int) throws {
            try stage.copy(dir + "/" + name, to: installed, mode: mode)
        }
        for name in ["Xaccess", "Xconfig", "Xservers"] { try put(name, l.config + "/" + name, 0o644) }
        try stage.copy(src("utils/dtterm/dtterm.ti"), to: l.config + "/dtterm.ti")
        try put("dtprofile", l.config + "/sys.dtprofile", 0o755)
        for name in ["Xfailsafe", "Xreset", "Xsetup", "Xstartup"] { try put(name, l.config + "/" + name, 0o755) }
        for name in ["0010.dtpaths", "0030.dttmpdir", "0060.dtsysenv"] {
            try put(name, l.config + "/Xsession.d/" + name, 0o755)
        }
        try put("Xsession", l.bin + "/Xsession", 0o755)
        try put("dtloadresources", l.bin + "/dtsession_res", 0o755)
        // Xresources names it as the command that lists the login languages.
        try put("dtlslocale", l.bin + "/dtlslocale", 0o755)
        for desktop in ["dtfile/dtfile.desktop", "dtpad/dtpad.desktop", "dtterm/dtterm.desktop"] {
            try stage.copy(src("utils/" + desktop),
                           to: l.share + "/applications/" + (desktop as NSString).lastPathComponent)
        }
        // The specification has /etc/xdg; the packages of FreeBSD keep theirs apart.
        try stage.write("""
            [Desktop Entry]
            Type=Application
            Name=Welcome
            Comment=What the desktop is and where to begin
            Exec=\(l.bin)/dtwelcome -login
            TryExec=\(l.bin)/dtwelcome
            Icon=help-about
            OnlyShowIn=CDE;

            """, to: (platform.isBSD ? "/usr/local/etc/xdg" : "/etc/xdg") + "/autostart/dtwelcome.desktop")
        if pamEnabled {
            let stack = fm.fileExists(atPath: l.pam + "/common-auth") ? "PAM_STACK_DEBIAN"
                : fm.fileExists(atPath: l.pam + "/system-auth") ? "PAM_STACK_REDHAT" : nil
            try stage.write(generate(src("utils/pam/dtlogin.src"), defines.pam(stack: stack)), to: l.pam + "/dtlogin")
            try stage.write(generate(src("utils/pam/dtsession.src"), defines.pam(stack: nil)), to: l.pam + "/dtsession")
        }
    }

    func stageTypes() throws {
        let dir = gen + "/types"
        try makeDirectory(dir)
        let types = src("cde/programs/types")
        for name in files(in: types) where name.hasSuffix(".src") {
            let out = String(name.dropLast(4))
            try generate(types + "/" + name, defines.types, comments: true)
                .write(to: URL(fileURLWithPath: dir + "/" + out))
        }
        for name in files(in: types) where !name.hasSuffix(".src") && !name.hasPrefix("Makefile") {
            if !fm.fileExists(atPath: dir + "/" + name) {
                try fm.copyItem(atPath: types + "/" + name, toPath: dir + "/" + name)
            }
        }
    }

    func stageScripts() throws {
        try stage.write(generate(src("cde/programs/dtopen/dtopen.src"), defines.dtopen), to: l.bin + "/dtopen", mode: 0o755)
        for kind in ["video", "image", "ps", "pdf"] { try stage.link(l.bin + "/dtopen_" + kind, to: "dtopen") }
        for name in ["dtprintegrate", "dtlp", "dtlpsetup"] {
            try stage.write(generate(src("cde/programs/dtprintegrate/\(name).src"), defines.dtprintegrate),
                            to: l.bin + "/" + name, mode: 0o755)
        }
    }
}
