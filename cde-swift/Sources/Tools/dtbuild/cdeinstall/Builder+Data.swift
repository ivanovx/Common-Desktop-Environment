import CDEVersion
import DtBuildCore
import Foundation

extension Builder {
    // MARK: Plain data

    /// The SVG icons of assets/icons (elementary, arranged as
    /// `<context>/<size>/<name>.svg`): for each name the largest size, and the
    /// `-symbolic` icons, as `appconfig/icons/C/<context>/<name>.svg`.
    /// IconLocator finds them by the freedesktop names of IconNames.
    func stageSVGIcons() throws {
        let assets = src("assets/icons")
        for context in files(in: assets) {
            let dir = assets + "/" + context
            let sizes = files(in: dir).compactMap(Int.init).sorted(by: >)
            guard !sizes.isEmpty else { continue }
            var chosen: [String: String] = [:]
            for size in sizes {
                // Links are followed; one that leads nowhere is skipped.
                for name in files(in: dir + "/\(size)")
                where name.hasSuffix(".svg") && chosen[name] == nil && fm.fileExists(atPath: dir + "/\(size)/\(name)") {
                    chosen[name] = dir + "/\(size)/\(name)"
                }
            }
            for name in files(in: dir + "/symbolic")
            where name.hasSuffix("-symbolic.svg") && chosen[name] == nil && fm.fileExists(atPath: dir + "/symbolic/" + name) {
                chosen[name] = dir + "/symbolic/" + name
            }
            for (name, source) in chosen.sorted(by: { $0.key < $1.key }) {
                try stage.copy(source, to: l.data + "/appconfig/icons/C/\(context)/\(name)")
            }
        }
    }

    func stageData() throws {
        let icons = src("cde/programs/icons")
        for name in files(in: icons) where !name.hasPrefix("Makefile") {
            try stage.copy(icons + "/" + name, to: l.data + "/appconfig/icons/C/" + name)
        }
        try stageSVGIcons()
        // The logos the panel and its menu draw (DesktopLogo).
        for name in ["emma-emblem-white.svg", "emma-logo-line-white.svg"] {
            try stage.copy(src("assets/logos/" + name), to: l.data + "/appconfig/icons/C/" + name)
        }
        let palettes = src("cde/programs/palettes")
        for name in files(in: palettes) where name.hasSuffix(".dp") {
            try stage.copy(palettes + "/" + name, to: l.data + "/palettes/" + name)
        }
        let walls = src("assets/wallpapers")
        for name in o.allWallpapers ? files(in: walls) : wallpaperSelection where fm.fileExists(atPath: walls + "/" + name) {
            try stage.copy(walls + "/" + name, to: l.prefix + "/wallpapers/" + name)
        }
        let fonts = src("cde/programs/fontaliases")
        for name in ["fixed.alias", "mixed.alias"] {
            try stage.copy(fonts + "/" + name, to: l.fontAliasesData + "/" + name)
        }
        try stage.copy(fonts + "/" + (o.miscFixed ? "fixed.alias" : "mixed.alias"),
                       to: l.fontAliasesConf + "/fonts.alias")
        // The documents of the release, those that are there: cde/ first,
        // else the ones at the top of the repository.
        for name in ["CONTRIBUTORS", "COPYING", "HISTORY", "README.md", "LICENSE"] {
            guard let file = [src("cde/" + name), src(name)].first(where: { fm.fileExists(atPath: $0) }) else { continue }
            try stage.copy(file, to: l.prefix + "/" + name)
        }
        let copyright = src("cde/copyright.in")
        try stage.write(fm.fileExists(atPath: copyright) ? defines.substitute(text(copyright)) : """

                    \(CDEVersion.title)
                    \(CDEVersion.author)

            Based on CDE: (c) Copyright 1993-2012 The Open Group,
            (c) Copyright 2012-2022 CDE Project contributors.

            See LICENSE for the terms of use.

            """, to: l.prefix + "/copyright")
        for template in contribTemplates {
            let out = build + "/" + template
            try makeDirectory((out as NSString).deletingLastPathComponent)
            try defines.substitute(text(src("cde/" + template + ".in"))).write(toFile: out, atomically: true, encoding: .utf8)
            if !template.hasSuffix(".desktop") && !template.hasSuffix(".service") { try setMode(out, 0o755) }
        }
    }
}
