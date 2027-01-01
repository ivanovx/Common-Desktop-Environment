import EDSGeometry
import MotifControls

/// One of many: a list with a field that finds in it (time zones, locales).
final class ChoiceForm: FormWindow {
    private static let margin = 14, contentWidth = 380
    private let items: [String]
    /// The items in the list, as numbers of `items`.
    private var shown: [Int]
    private let list: FormList
    private let choose: (Int) -> Void

    /// `choose` gets the number of the item. The owner keeps the form.
    init(_ context: FormContext, owner: FormWindow, title: String, items: [String], selected: Int?, choose: @escaping (Int) -> Void) {
        self.items = items
        self.choose = choose
        shown = Array(items.indices)
        list = FormList(PixelRect(x: Self.margin, y: 52, width: Self.contentWidth, height: 300), items)
        super.init(context, title: title, width: Self.contentWidth + 2 * Self.margin, height: 404, owner: owner, modal: true)
        add(FormLabel(PixelRect(x: Self.margin, y: 19, width: 50, height: 17), "Find:"))
        let search = add(FormField(PixelRect(x: Self.margin + 50, y: 14, width: Self.contentWidth - 50, height: 26)))
        add(list)
        search.onChange = { [unowned self, unowned search] in filter(search.text) }
        list.onActivate = { [unowned self] _ in accept() }
        if let selected { list.selected = [selected] }
        let right = Self.margin + Self.contentWidth
        add(FormButton(PixelRect(x: right - 194, y: 364, width: 92, height: 26), "OK") { [unowned self] in accept() })
        add(FormButton(PixelRect(x: right - 92, y: 364, width: 92, height: 26), "Cancel") { [unowned self] in close() })
        defaultAction = { [unowned self] in accept() }
        cancelAction = { [unowned self] in close() }
        let place = owner.position
        self.place(x: place.x + (owner.surface.width - surface.width) / 2, y: place.y + (owner.surface.height - surface.height) / 2)
        show()
        focus(on: search)
    }

    private func filter(_ text: String) {
        let needle = text.lowercased()
        shown = items.indices.filter { needle.isEmpty || items[$0].lowercased().contains(needle) }
        list.replace(shown.map { items[$0] }, selected: shown.count == 1 ? [0] : [])
    }

    private func accept() {
        guard let row = list.selected.first, shown.indices.contains(row) else { return }
        let index = shown[row]
        close()
        choose(index)
    }

    private func close() {
        guard isShown else { return }
        hide()
        surface.destroy()
    }
}
