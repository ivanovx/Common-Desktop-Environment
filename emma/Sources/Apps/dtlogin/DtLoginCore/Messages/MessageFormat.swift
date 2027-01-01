/// Замества printf-форматите на каталожните съобщения. Swift не може да подава
/// String на vsnprintf без Foundation, затова всяка конверсия (%s, %d, %ld,
/// %5.2s, позиционни %1$s...) се заменя с текста на съответния аргумент;
/// ширина и точност се игнорират. "%%" дава "%".
public enum MessageFormat {
    public static func format(_ template: String, _ args: [String]) -> String {
        let chars = Array(template)
        var out = ""
        var nextArg = 0
        var i = 0

        while i < chars.count {
            let c = chars[i]
            guard c == "%" else { out.append(c); i += 1; continue }

            i += 1
            guard i < chars.count else { out.append("%"); break }
            if chars[i] == "%" { out.append("%"); i += 1; continue }

            // По избор: позиция "N$"
            var position: Int? = nil
            var j = i
            var digits = ""
            while j < chars.count, chars[j].isASCII, chars[j].isNumber {
                digits.append(chars[j]); j += 1
            }
            if !digits.isEmpty, j < chars.count, chars[j] == "$" {
                position = Int(digits)
                i = j + 1
            }

            // флагове, ширина, точност, модификатори на дължина
            while i < chars.count, "-+ #0123456789.lhzjtLq".contains(chars[i]) { i += 1 }
            guard i < chars.count else { break }
            i += 1 // самата конверсия (s, d, x...)

            let index: Int
            if let p = position { index = p - 1 } else { index = nextArg; nextArg += 1 }
            if index >= 0, index < args.count { out += args[index] }
        }
        return out
    }
}
