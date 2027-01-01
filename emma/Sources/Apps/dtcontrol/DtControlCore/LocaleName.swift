/// The names of locales for people: "bg_BG.UTF-8" is "Bulgarian (Bulgaria)".
/// The tables of ICU would cost 20 MB of memory for it.
public enum LocaleName {
    public static func title(_ locale: String) -> String {
        let base = locale.prefix { $0 != "." && $0 != "@" }, parts = base.split(separator: "_", maxSplits: 1).map(String.init)
        if base == "C" || base == "POSIX" { return "English, plain (C)" }
        let language = languages[parts[0]] ?? String(parts[0])
        var details = parts.count > 1 ? [territories[parts[1]] ?? parts[1]] : []
        if let at = locale.firstIndex(of: "@") { details.append(String(locale[locale.index(after: at)...])) }
        return details.isEmpty ? language : "\(language) (\(details.joined(separator: ", ")))"
    }

    /// The UTF-8 ones of `locale -a`, each once, as LANG should name them.
    public static func installed(_ output: String) -> [String] {
        var seen = Set<String>(), result: [String] = []
        for line in output.split(whereSeparator: \.isNewline) {
            let name = line.split(separator: "@", maxSplits: 1), parts = name[0].split(separator: ".", maxSplits: 1)
            guard parts.count == 2, ["utf8", "utf-8"].contains(parts[1].lowercased()) else { continue }
            let locale = String(parts[0]) + ".UTF-8" + (name.count > 1 ? "@" + name[1] : "")
            if seen.insert(locale).inserted { result.append(locale) }
        }
        return result.sorted { (title($0), $0) < (title($1), $1) }
    }

    private static func table(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for entry in text.split(separator: "|") {
            let parts = entry.split(separator: " ", maxSplits: 1)
            result[String(parts[0])] = String(parts[1])
        }
        return result
    }

    private static let languages = table(
        "aa Afar|af Afrikaans|am Amharic|ar Arabic|as Assamese|ast Asturian|az Azerbaijani|be Belarusian|"
        + "bg Bulgarian|bn Bengali|br Breton|bs Bosnian|ca Catalan|cs Czech|cy Welsh|da Danish|de German|"
        + "dz Dzongkha|el Greek|en English|eo Esperanto|es Spanish|et Estonian|eu Basque|fa Persian|fi Finnish|"
        + "fil Filipino|fo Faroese|fr French|fur Friulian|fy Frisian|ga Irish|gd Scottish Gaelic|gl Galician|"
        + "gu Gujarati|gv Manx|ha Hausa|he Hebrew|hi Hindi|hr Croatian|hsb Upper Sorbian|hu Hungarian|"
        + "hy Armenian|id Indonesian|ig Igbo|is Icelandic|it Italian|ja Japanese|ka Georgian|kk Kazakh|"
        + "kl Greenlandic|km Khmer|kn Kannada|ko Korean|ku Kurdish|kw Cornish|ky Kyrgyz|lb Luxembourgish|lo Lao|"
        + "lt Lithuanian|lv Latvian|mg Malagasy|mi Maori|mk Macedonian|ml Malayalam|mn Mongolian|mr Marathi|"
        + "ms Malay|mt Maltese|my Burmese|nb Norwegian Bokmål|ne Nepali|nl Dutch|nn Norwegian Nynorsk|"
        + "oc Occitan|om Oromo|or Odia|pa Punjabi|pl Polish|ps Pashto|pt Portuguese|ro Romanian|ru Russian|"
        + "rw Kinyarwanda|sa Sanskrit|sc Sardinian|se Northern Sami|si Sinhala|sk Slovak|sl Slovenian|so Somali|"
        + "sq Albanian|sr Serbian|sv Swedish|sw Swahili|ta Tamil|te Telugu|tg Tajik|th Thai|ti Tigrinya|"
        + "tk Turkmen|tl Tagalog|tr Turkish|tt Tatar|ug Uyghur|uk Ukrainian|ur Urdu|uz Uzbek|vi Vietnamese|"
        + "wa Walloon|xh Xhosa|yi Yiddish|yo Yoruba|zh Chinese|zu Zulu")
    private static let territories = table(
        "AE United Arab Emirates|AL Albania|AM Armenia|AO Angola|AR Argentina|AT Austria|AU Australia|"
        + "AZ Azerbaijan|BA Bosnia and Herzegovina|BD Bangladesh|BE Belgium|BG Bulgaria|BH Bahrain|BO Bolivia|"
        + "BR Brazil|BT Bhutan|BW Botswana|BY Belarus|CA Canada|CH Switzerland|CL Chile|CN China|CO Colombia|"
        + "CR Costa Rica|CU Cuba|CY Cyprus|CZ Czechia|DE Germany|DK Denmark|DO Dominican Republic|DZ Algeria|"
        + "EC Ecuador|EE Estonia|EG Egypt|ES Spain|ET Ethiopia|FI Finland|FO Faroe Islands|FR France|"
        + "GB United Kingdom|GE Georgia|GL Greenland|GR Greece|GT Guatemala|HK Hong Kong|HN Honduras|HR Croatia|"
        + "HU Hungary|ID Indonesia|IE Ireland|IL Israel|IN India|IQ Iraq|IR Iran|IS Iceland|IT Italy|JO Jordan|"
        + "JP Japan|KE Kenya|KG Kyrgyzstan|KH Cambodia|KR South Korea|KW Kuwait|KZ Kazakhstan|LA Laos|"
        + "LB Lebanon|LK Sri Lanka|LT Lithuania|LU Luxembourg|LV Latvia|LY Libya|MA Morocco|ME Montenegro|"
        + "MG Madagascar|MK North Macedonia|MM Myanmar|MN Mongolia|MT Malta|MX Mexico|MY Malaysia|NG Nigeria|"
        + "NI Nicaragua|NL Netherlands|NO Norway|NP Nepal|NZ New Zealand|OM Oman|PA Panama|PE Peru|"
        + "PH Philippines|PK Pakistan|PL Poland|PR Puerto Rico|PT Portugal|PY Paraguay|QA Qatar|RO Romania|"
        + "RS Serbia|RU Russia|RW Rwanda|SA Saudi Arabia|SD Sudan|SE Sweden|SG Singapore|SI Slovenia|"
        + "SK Slovakia|SN Senegal|SV El Salvador|SY Syria|TH Thailand|TJ Tajikistan|TM Turkmenistan|TN Tunisia|"
        + "TR Türkiye|TW Taiwan|TZ Tanzania|UA Ukraine|UG Uganda|US United States|UY Uruguay|UZ Uzbekistan|"
        + "VE Venezuela|VN Vietnam|YE Yemen|ZA South Africa|ZM Zambia|ZW Zimbabwe")
}
