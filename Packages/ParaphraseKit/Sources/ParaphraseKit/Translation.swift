import Foundation
import NaturalLanguage

/// The language that Translate mode pairs with English. English itself is never in the list.
public enum TranslationLanguage: String, CaseIterable, Sendable, Codable, Identifiable {
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant-TW"
    case japanese = "ja"
    case korean = "ko"
    case spanish = "es"
    case french = "fr"
    case german = "de"
    case italian = "it"
    case portuguese = "pt"
    case russian = "ru"
    case arabic = "ar"
    case hindi = "hi"
    case vietnamese = "vi"
    case thai = "th"
    case indonesian = "id"
    case turkish = "tr"
    case dutch = "nl"
    case polish = "pl"
    case ukrainian = "uk"
    case hebrew = "he"
    case greek = "el"
    case swedish = "sv"

    /// The language Translate mode uses when none of the Mac's preferred languages is on the
    /// list.
    public static let fallback: TranslationLanguage = .traditionalChinese

    /// The first of `preferredLanguages` (language tags in order of preference, such as
    /// `Locale.preferredLanguages`) that is on the list, or `fallback` when none is. English is
    /// skipped, and so is any tag that matches nothing. A pure function: it never reads the
    /// system.
    ///
    /// A tag matches by language code, whatever the region (`pt-BR` is Portuguese, `es-419` is
    /// Spanish); `_` works as well as `-`, and case does not matter. Chinese goes by script:
    /// `Hans` is Simplified and `Hant` is Traditional. A Chinese tag with no script goes by
    /// region: TW, HK and MO are Traditional, any other region or none is Simplified.
    public static func preferred(from preferredLanguages: [String]) -> TranslationLanguage {
        for tag in preferredLanguages {
            let parts = tag.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" })
            guard let code = parts.first.map(String.init) else { continue }
            if code == "zh" {
                let rest = parts.dropFirst().map(String.init)
                if rest.contains("hans") { return .simplifiedChinese }
                if rest.contains("hant") { return .traditionalChinese }
                let traditionalRegions: Set<String> = ["tw", "hk", "mo"]
                let isTraditional = rest.contains(where: traditionalRegions.contains)
                return isTraditional ? .traditionalChinese : .simplifiedChinese
            }
            if let match = allCases.first(where: { $0.languageCode == code }) { return match }
        }
        return fallback
    }

    /// The language code of the tag: "ja" for `.japanese`, "zh" for both Chinese entries.
    private var languageCode: String {
        rawValue.split(separator: "-")[0].lowercased()
    }

    public var id: String { rawValue }

    /// The name in English, for the Settings picker.
    public var englishName: String {
        switch self {
        case .simplifiedChinese: "Chinese (Simplified)"
        case .traditionalChinese: "Chinese (Traditional, Taiwan)"
        case .japanese: "Japanese"
        case .korean: "Korean"
        case .spanish: "Spanish"
        case .french: "French"
        case .german: "German"
        case .italian: "Italian"
        case .portuguese: "Portuguese"
        case .russian: "Russian"
        case .arabic: "Arabic"
        case .hindi: "Hindi"
        case .vietnamese: "Vietnamese"
        case .thai: "Thai"
        case .indonesian: "Indonesian"
        case .turkish: "Turkish"
        case .dutch: "Dutch"
        case .polish: "Polish"
        case .ukrainian: "Ukrainian"
        case .hebrew: "Hebrew"
        case .greek: "Greek"
        case .swedish: "Swedish"
        }
    }

    var nlLanguage: NLLanguage {
        switch self {
        case .simplifiedChinese: .simplifiedChinese
        case .traditionalChinese: .traditionalChinese
        case .japanese: .japanese
        case .korean: .korean
        case .spanish: .spanish
        case .french: .french
        case .german: .german
        case .italian: .italian
        case .portuguese: .portuguese
        case .russian: .russian
        case .arabic: .arabic
        case .hindi: .hindi
        case .vietnamese: .vietnamese
        case .thai: .thai
        case .indonesian: .indonesian
        case .turkish: .turkish
        case .dutch: .dutch
        case .polish: .polish
        case .ukrainian: .ukrainian
        case .hebrew: .hebrew
        case .greek: .greek
        case .swedish: .swedish
        }
    }

    var isChinese: Bool { self == .simplifiedChinese || self == .traditionalChinese }

    /// The name the prompt gives the language.
    var promptName: String {
        switch self {
        case .simplifiedChinese: "Simplified Chinese"
        case .traditionalChinese: "Traditional Chinese as used in Taiwan"
        default: englishName
        }
    }
}

/// The language a translation is written in.
public enum TranslationTarget: Sendable, Equatable {
    case english
    case language(TranslationLanguage)

    /// The name for prompts: "English", "Simplified Chinese", "Traditional Chinese as used in
    /// Taiwan", "Japanese" and so on.
    public var englishName: String {
        switch self {
        case .english: "English"
        case .language(let language): language.promptName
        }
    }
}

/// Which way a text goes: into English when it is in the chosen language, else into the chosen
/// language.
public enum TranslationDirection {
    /// `.english` when the dominant language of `text` is `language` (Chinese counts as one
    /// language in either script), otherwise `.language(language)`. Text with no letters, or
    /// whose language cannot be told, goes into `language`. Whitespace around the text is
    /// ignored. Detection is local.
    ///
    /// How the language is told:
    /// 1. Letters are counted by script: Han ideographs, kana and Hangul characters, and other
    ///    letters as words (runs of letters). No letters at all: into `language`.
    ///    The katakana middle dot (U+30FB) is punctuation, not kana: Chinese uses it between
    ///    the parts of a transliterated name.
    /// 2. CJK dominates when the CJK characters are at least twice the other words. A Chinese
    ///    word is about two characters, so this is "at least as many CJK words as other words".
    ///    The language is then Japanese when kana is at least a fifth of the Han count,
    ///    Korean when Hangul outnumbers Han, else Chinese. This is by script because
    ///    `NLLanguageRecognizer` is unreliable on one or two Han characters.
    /// 3. When CJK does not dominate the text is not Chinese, so with Chinese chosen it goes
    ///    into Chinese. Otherwise `NLLanguageRecognizer` runs unconstrained and its top
    ///    hypothesis counts at a confidence of 0.5 or more.
    /// 4. If that is not sure, a recognizer limited to English and `language` decides.
    ///
    /// Known limit: Japanese written only in kanji reads as Chinese.
    public static func target(
        for text: String, pairedWith language: TranslationLanguage
    ) -> TranslationTarget {
        let text = trimmingWhitespace(text)
        let tally = LetterTally(text)
        guard tally.hasLetters else { return .language(language) }
        let detected = detect(text, tally: tally, chosen: language)
        return detected == .chosen ? .english : .language(language)
    }

    /// `text` without leading and trailing whitespace (`Character.isWhitespace`).
    private static func trimmingWhitespace(_ text: String) -> String {
        guard let first = text.firstIndex(where: { !$0.isWhitespace }),
            let last = text.lastIndex(where: { !$0.isWhitespace })
        else { return "" }
        return String(text[first...last])
    }

    private enum Verdict { case chosen, other }

    private static func detect(
        _ text: String, tally: LetterTally, chosen: TranslationLanguage
    ) -> Verdict {
        if tally.cjk > 0 && tally.cjk >= 2 * tally.words {
            let script: TranslationLanguage
            if tally.kana > 0 && tally.kana * 5 >= tally.han {
                script = .japanese
            } else if tally.hangul > tally.han {
                script = .korean
            } else {
                script = .simplifiedChinese
            }
            if script == .simplifiedChinese { return chosen.isChinese ? .chosen : .other }
            return script == chosen ? .chosen : .other
        }
        // Not CJK-dominated, so not Chinese.
        if chosen.isChinese { return .other }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        if let (top, confidence) = recognizer.languageHypotheses(withMaximum: 1).first,
            confidence >= 0.5, top != .undetermined
        {
            return top == chosen.nlLanguage ? .chosen : .other
        }

        let constrained = NLLanguageRecognizer()
        constrained.languageConstraints = [.english, chosen.nlLanguage]
        constrained.processString(text)
        return constrained.dominantLanguage == chosen.nlLanguage ? .chosen : .other
    }
}

/// The letters of a text by script.
private struct LetterTally {
    var han = 0
    var kana = 0
    var hangul = 0
    /// Runs of letters that are neither Han, kana nor Hangul.
    var words = 0

    var cjk: Int { han + kana + hangul }
    var hasLetters: Bool { cjk + words > 0 }

    init(_ text: String) {
        var inWord = false
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F, 0x3005:
                han += 1
                inWord = false
            case 0x3041...0x309F, 0x30A1...0x30FA, 0x30FC...0x30FF, 0x31F0...0x31FF,
                0xFF66...0xFF9F:
                kana += 1
                inWord = false
            case 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF:
                hangul += 1
                inWord = false
            default:
                let props = scalar.properties
                if props.isAlphabetic {
                    if !inWord { words += 1 }
                    inWord = true
                } else if inWord
                    && (scalar == "'" || scalar == "\u{2019}"
                        || props.generalCategory == .nonspacingMark)
                {
                    // Stays in the word.
                } else {
                    inWord = false
                }
            }
        }
    }
}
