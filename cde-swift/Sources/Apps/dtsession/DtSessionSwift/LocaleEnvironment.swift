import CDEText
import DesktopModel
import Foundation

/// Puts the formats and the currency of the Control Panel into the environment,
/// before the session reads its resources, which depend on LANG.
enum LocaleEnvironment {
    static func apply() {
        let chosen = SessionLocale.load(from: SessionLocale.defaultPath(home: userHomeDirectory().path))
        let changes = chosen.changes(to: ProcessInfo.processInfo.environment, isInstalled: LocaleFormats.isInstalled)
        for (name, value) in changes.sorted(by: { $0.key < $1.key }) {
            if let value { setenv(name, value, 1) } else { unsetenv(name) }
            print("dtsession-swift: \(name)=\(value ?? "")")
        }
    }
}
