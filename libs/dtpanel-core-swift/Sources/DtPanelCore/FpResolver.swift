import Foundation

/// Обединява записите от всички `.fp` файлове в едно дърво на панела.
/// Това е Swift преработка на логиката в `FrontPanelReadDatabases()` (DataBaseLoad.c):
///
/// 1. избор на PANEL (последният LOCKED, иначе първият прочетен – както в C кода);
/// 2. премахване на неизползваните записи отгоре надолу
///    (BOX -> SWITCH/CONTROL -> SUBPANEL -> CONTROL в подпанел);
/// 3. обработка на `DELETE`;
/// 4. дубликати: най-ранният LOCKED печели, иначе – последно прочетеният;
/// 5. подреждане по `POSITION_HINTS` (стабилно).
///
/// `records` трябва да са подредени в ред на четене: първо най-ниският приоритет
/// (системни файлове), накрая потребителските.
public struct FpResolver: Sendable {
    public init() {}

    public func resolve(records: [FpRecord], diagnostics: [FpDiagnostic] = []) throws -> FpConfiguration {
        var diag = diagnostics

        var panels: [PanelSpec] = []
        var boxes: [BoxSpec] = []
        var subpanels: [SubpanelSpec] = []
        var switches: [SwitchSpec] = []
        var controls: [ControlSpec] = []
        var animations: [String: Animation] = [:]

        for r in records {
            switch r.kind {
            case "PANEL": panels.append(FpTyped.panel(r, &diag))
            case "BOX": boxes.append(FpTyped.box(r, &diag))
            case "SUBPANEL": subpanels.append(FpTyped.subpanel(r, &diag))
            case "SWITCH": switches.append(FpTyped.switchRecord(r, &diag))
            case "CONTROL": if let c = FpTyped.control(r, &diag) { controls.append(c) }
            case "ANIMATION": animations[r.name] = FpTyped.animation(r)
            default: break // ACTION, DATA_ATTRIBUTES, ... не са за панела
            }
        }

        // 1. Избор на панел.
        guard !panels.isEmpty else { throw FpError.noPanelDefined }
        let panel = panels[Self.pickLockedOrFirst(panels.map(\.locked))]

        // 2. Кутии, които не са в избрания панел.
        boxes = boxes.filter { $0.containerName == panel.name }

        // 3. DELETE.
        boxes = Self.eliminateDeleted(boxes, key: { "\($0.containerName)\u{0}\($0.name)" },
                                      locked: \.locked, deleted: \.delete)
        switches = Self.eliminateDeleted(switches, key: { "\($0.containerName)\u{0}\($0.name)" },
                                         locked: \.locked, deleted: \.delete)
        subpanels = Self.eliminateDeleted(subpanels, key: { "\($0.containerName)\u{0}\($0.name)" },
                                          locked: \.locked, deleted: \.delete)
        controls = Self.eliminateDeleted(
            controls,
            key: { "\($0.containerType.rawValue)\u{0}\($0.containerName)\u{0}\($0.type.rawValue)\u{0}\($0.name)" },
            locked: \.locked, deleted: \.delete)

        // 4. Премахване на неизползваните (отгоре надолу).
        let boxNames = Set(boxes.map(\.name))
        switches = switches.filter { boxNames.contains($0.containerName) }
        controls = controls.filter { $0.containerType != .box || boxNames.contains($0.containerName) }

        // Единственият Switch (същият избор като при панела).
        var chosenSwitch: SwitchSpec?
        if !switches.isEmpty {
            chosenSwitch = switches[Self.pickLockedOrFirst(switches.map(\.locked))]
        }
        controls = controls.filter {
            $0.containerType != .switch || ($0.containerName == chosenSwitch?.name)
        }

        let boxControlNames = Set(controls.filter { $0.containerType == .box }.map(\.name))
        subpanels = subpanels.filter { boxControlNames.contains($0.containerName) }

        let subpanelNames = Set(subpanels.map(\.name))
        controls = controls.filter { $0.containerType != .subpanel || subpanelNames.contains($0.containerName) }

        // 5. Дубликати: най-ранният LOCKED печели, иначе последният прочетен.
        boxes = Self.resolveDuplicates(boxes, key: { $0.name }, locked: \.locked)
        subpanels = Self.resolveDuplicates(subpanels, key: { $0.name }, locked: \.locked)
        controls = Self.resolveDuplicates(
            controls,
            key: { "\($0.containerType.rawValue)\u{0}\($0.containerName)\u{0}\($0.name)" },
            locked: \.locked)

        // FILE контрол: етикет по подразбиране = име на файла (DtDts не е наличен без libDtSvc).
        controls = controls.map { c in
            var c = c
            if c.type == .file, c.label == nil, let f = c.fileName {
                c.label = (f as NSString).lastPathComponent
            }
            return c
        }

        // 6. Подреждане по POSITION_HINTS (стабилно).
        let sortedBoxes = Self.stableSorted(boxes, by: \.positionHints)

        func controlsIn(_ type: ContainerType, _ name: String) -> [ControlSpec] {
            Self.stableSorted(controls.filter { $0.containerType == type && $0.containerName == name },
                              by: \.positionHints)
        }

        let boxNodes: [BoxNode] = sortedBoxes.map { box in
            let nodes: [ControlNode] = controlsIn(.box, box.name).map { c in
                var sub: SubpanelNode?
                if let sp = subpanels.first(where: { $0.containerName == c.name }) {
                    sub = SubpanelNode(spec: sp, controls: controlsIn(.subpanel, sp.name))
                }
                return ControlNode(control: c, subpanel: sub)
            }
            return BoxNode(spec: box, controls: nodes)
        }

        let switchNode = chosenSwitch.map {
            SwitchNode(spec: $0, controls: controlsIn(.switch, $0.name))
        }

        return FpConfiguration(panel: panel, boxes: boxNodes, workspaceSwitch: switchNode,
                               animations: animations, diagnostics: diag)
    }

    // MARK: - Помощни функции

    /// В C: `for (i = count-1; i > 0; i--) if (locked) break;` – ако няма LOCKED, остава индекс 0.
    static func pickLockedOrFirst(_ locked: [Bool]) -> Int {
        var i = locked.count - 1
        while i > 0 {
            if locked[i] { return i }
            i -= 1
        }
        return 0
    }

    /// Ако в група със същия идентитет има запис с DELETE=True, всички незаключени членове се махат.
    /// Ако самият запис с DELETE е LOCKED, цялата група се премахва.
    static func eliminateDeleted<T>(_ items: [T], key: (T) -> String,
                                    locked: (T) -> Bool, deleted: (T) -> Bool) -> [T] {
        var groupsWithDelete = Set<String>()
        var groupsFullyDeleted = Set<String>()
        for it in items where deleted(it) {
            let k = key(it)
            groupsWithDelete.insert(k)
            if locked(it) { groupsFullyDeleted.insert(k) }
        }
        return items.filter { it in
            let k = key(it)
            if groupsFullyDeleted.contains(k) { return false }
            if groupsWithDelete.contains(k) { return locked(it) }
            return true
        }
    }

    /// Най-ранният LOCKED печели; ако няма такъв – последният прочетен.
    /// Редът на оцелелите записи се запазва.
    static func resolveDuplicates<T>(_ items: [T], key: (T) -> String, locked: (T) -> Bool) -> [T] {
        var winner: [String: Int] = [:]
        for (i, it) in items.enumerated() {
            let k = key(it)
            if let w = winner[k] {
                if locked(items[w]) { continue }
                winner[k] = i
            } else {
                winner[k] = i
            }
        }
        return items.enumerated().filter { winner[key($0.element)] == $0.offset }.map(\.element)
    }

    static func stableSorted<T>(_ items: [T], by key: (T) -> Int) -> [T] {
        items.enumerated()
            .sorted { (a, b) in
                let ka = key(a.element), kb = key(b.element)
                return ka != kb ? ka < kb : a.offset < b.offset
            }
            .map(\.element)
    }
}
