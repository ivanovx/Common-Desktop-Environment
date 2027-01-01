public func control(_ letter: Character) -> Character { Character(UnicodeScalar(letter.asciiValue! & 31)) }
