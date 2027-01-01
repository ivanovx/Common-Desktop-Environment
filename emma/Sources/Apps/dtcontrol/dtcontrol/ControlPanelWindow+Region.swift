import EDSText
import DesktopModel
import DtControlCore
import DtPanelCore
import Foundation
import MotifControls

/// Formats and currency of the other programs (the desktop is English): written to ~/.dt/locale, which dtsession
/// puts into the environment of the next session.
extension ControlPanelWindow {
    private static let amount = 1234567.89

    func buildRegion() {
        let chosen = app.locale, environment = ProcessInfo.processInfo.environment
        /// What programs get now for a category.
        func current(_ category: String) -> String {
            [environment["LC_ALL"], environment[category], environment["LANG"]].compactMap { $0 }.first { !$0.isEmpty } ?? "C"
        }
        let formats = chosen.formats ?? current("LC_TIME")
        let currency = chosen.currency ?? chosen.formats ?? current("LC_MONETARY")
        let now = Date().timeIntervalSince1970
        let example = LocaleFormats(locale: formats, seconds: now) ?? LocaleFormats(locale: "C", seconds: now)
        let money = LocaleFormats(locale: currency)

        setting("Formats", LocaleName.title(formats), chosen: chosen.formats != nil, category: "LC_TIME") { $0.formats = $1 }
        setting("Currency", Self.title(of: money, currency), chosen: chosen.currency != nil, category: "LC_MONETARY") { $0.currency = $1 }

        section("Examples")
        if let example {
            row("Date", example.date)
            row("Time", example.time)
            row("Number", example.number(Self.amount))
        }
        if let money { row("Money", money.money(Self.amount)) }
        y += 8
        paragraph("How programs write dates, numbers and money. The change comes with the next login. The desktop itself is in English.")
        if CommandFinder.find("dpkg-reconfigure") != nil {
            paragraph("Only the installed regions can be chosen.")
            buttons([("Install regions…", { [app] in app.runAsRoot(["dpkg-reconfigure", "locales"], what: "regions") }),
                     ("Keyboard languages…", { [unowned self] in select(.keyboard) })])
        } else {
            buttons([("Keyboard languages…", { [unowned self] in select(.keyboard) })])
        }
    }

    private static func title(of formats: LocaleFormats?, _ locale: String) -> String {
        guard let formats, !formats.currencyCode.isEmpty else { return LocaleName.title(locale) }
        return "\(formats.currencyCode)  \(formats.currencySymbol)  \(LocaleName.title(locale))"
    }

    /// Name, value and the button that opens the list of the locales.
    private func setting(_ name: String, _ value: String, chosen: Bool, category: String,
                         change: @escaping (inout SessionLocale, String?) -> Void) {
        let top = y
        y += 5
        row(name, value + (chosen ? "" : "  (from the login)"), nameWidth: 90)
        y = top
        button("Change…", x: Self.left + Self.contentWidth - 100, width: 90) { [unowned self] in
            chooseLocale(name, isCurrency: category == "LC_MONETARY") { [unowned self] locale in
                app.changeLocale { change(&$0, locale) }
                build()
            }
        }
        y = top + 34
    }

    private func chooseLocale(_ title: String, isCurrency: Bool, done: @escaping (String?) -> Void) {
        app.background({ () -> [(String, String)] in
            let locales = LocaleName.installed(ControlApp.capture(["locale", "-a"]))
            guard isCurrency else { return locales.map { ($0, LocaleName.title($0)) } }
            return locales.compactMap { locale in
                LocaleFormats(locale: locale).flatMap { $0.currencyCode.isEmpty ? nil : (locale, Self.title(of: $0, locale)) }
            }.sorted { $0.1 < $1.1 }
        }) { [weak self] locales in
            guard let self, page == .region else { return }
            dialog = ChoiceForm(app.forms, owner: self, title: title, items: ["As the login gives it"] + locales.map(\.1), selected: nil) {
                done($0 == 0 ? nil : locales[$0 - 1].0)
            }
        }
    }
}
