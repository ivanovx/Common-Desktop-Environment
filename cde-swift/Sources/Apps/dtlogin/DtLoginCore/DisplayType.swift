// Порт на разбора от dtlogin/file.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

public struct DisplayType: Equatable {
    public enum Location: Equatable { case local, foreign }
    public enum Lifetime: Equatable { case permanent, transient }
    public enum Origin: Equatable { case fromFile, fromXDMCP }

    public var location: Location
    public var lifetime: Lifetime
    public var origin: Origin

    public init(location: Location, lifetime: Lifetime = .permanent, origin: Origin = .fromFile) {
        self.location = location
        self.lifetime = lifetime
        self.origin = origin
    }
}
