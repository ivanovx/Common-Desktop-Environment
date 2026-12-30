/// A menu on the screen: under a title of the menu bar or at the pointer.
struct TerminalPopup: Equatable {
    /// nil is a separator.
    let commands: [TerminalMenu.Command?]
    let x: Int, y: Int
    let width: Int, itemHeight: Int
    let disabled: Set<TerminalMenu.Command>
    /// The item under the pointer.
    var highlighted: Int?

    var height: Int { commands.count * itemHeight }

    func contains(x: Int, y: Int) -> Bool {
        (self.x..<(self.x + width)).contains(x) && (self.y..<(self.y + height)).contains(y)
    }

    /// The item there that can be chosen.
    func item(x: Int, y: Int) -> Int? {
        guard contains(x: x, y: y) else { return nil }
        let index = (y - self.y) / itemHeight
        guard let command = commands[index], !disabled.contains(command) else { return nil }
        return index
    }
}
