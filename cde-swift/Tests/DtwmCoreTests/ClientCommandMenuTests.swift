import DtwmCore
import XCTest

final class ClientCommandMenuTests: XCTestCase {
    private func registry() -> ClientCommandRegistry {
        let registry = ClientCommandRegistry()
        for (id, parent, name) in [(1, 0, "Edit"), (2, 1, "Copy"), (3, 1, "Paste"), (4, 0, "Help"), (5, 9, "Lost")] as [(UInt32, UInt32, String)] {
            registry.define(id: id, selectionOwner: 0, parent: parent, name: name, label: name + "…", notifyWindow: 7)
            registry.include(id, client: 7)
        }
        return registry
    }

    private func item(_ label: String, _ action: MwmAction) -> MwmMenuItem {
        MwmMenuItem(label: label, mnemonic: nil, accelerator: nil, action: action)
    }

    func testCommandsGoToTheEndWithoutPlaces() {
        let menu = MwmMenu(name: "m", items: [item("Close", .kill)])
        let result = ClientCommandMenu(expanding: menu, with: registry(), for: 7)
        XCTAssertEqual(result.menu.items.map(\.label), ["Close", "Copy…", "Edit…", "Help…", "Lost…", "Paste…"])
        XCTAssertTrue(result.submenus.isEmpty)
        XCTAssertEqual(ClientCommandMenu(expanding: menu, with: registry(), for: 8).menu, menu)
        XCTAssertEqual(ClientCommandMenu(expanding: menu, with: registry(), for: nil).menu, menu)
    }

    func testPlacesCascadesAndTheMostSpecificPattern() {
        let menu = MwmMenu(name: "m", items: [
            item("DEFAULT_NAME", .cci(modifier: "delimit_cascade", entries: ["<Edit>"])),
            item("Close", .kill),
            item("Other", .cci(modifier: "none", entries: ["<*>"])),
            item("DEFAULT_NAME", .cci(modifier: "exclude", entries: ["<Edit>", "<Paste>"])),
        ])
        let result = ClientCommandMenu(expanding: menu, with: registry(), for: 7)
        XCTAssertEqual(result.menu.items.map(\.label), ["", "Edit…", "", "Close", "Other", "Other"])
        XCTAssertEqual(result.menu.items[1].action, .menu("__mwm_cci_1"))
        XCTAssertEqual(result.submenus["__mwm_cci_1"]?.items.map(\.label), ["Copy…", "Paste…"])
        XCTAssertEqual(result.invalidCommands, ["Lost"])
    }
}
