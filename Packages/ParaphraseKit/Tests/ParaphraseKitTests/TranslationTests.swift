import NaturalLanguage
import Testing

@testable import ParaphraseKit

private let zhHans = TranslationLanguage.simplifiedChinese
private let zhHant = TranslationLanguage.traditionalChinese

private let simplified = "我们今天下午在会议室讨论了新产品的设计方案，大家都觉得这个想法很有趣。"
private let traditional = "我們今天下午在會議室討論了新產品的設計方案，大家都覺得這個想法很有趣。"
private let englishProse =
    "The quarterly report shows that revenue grew by twelve percent last year."

private func target(_ text: String, _ language: TranslationLanguage) -> TranslationTarget {
    TranslationDirection.target(for: text, pairedWith: language)
}

// MARK: The language list

@Test func languageListIsAsSpecified() {
    #expect(
        TranslationLanguage.allCases.map(\.rawValue) == [
            "zh-Hans", "zh-Hant-TW", "ja", "ko", "es", "fr", "de", "it", "pt", "ru", "ar", "hi",
            "vi", "th", "id", "tr", "nl", "pl", "uk", "he", "el", "sv",
        ])
}

@Test func languagesAreWellFormed() {
    let all = TranslationLanguage.allCases
    #expect(Set(all.map(\.rawValue)).count == all.count)
    #expect(Set(all.map(\.englishName)).count == all.count)
    for language in all {
        #expect(language.nlLanguage != .english && language.nlLanguage != .undetermined)
        #expect(TranslationLanguage(rawValue: language.rawValue) == language)
        #expect(language.id == language.rawValue)
        #expect(!language.englishName.isEmpty)
    }
}

@Test func namesOfTheChineseEntries() {
    #expect(zhHans.englishName == "Chinese (Simplified)")
    #expect(zhHant.englishName == "Chinese (Traditional, Taiwan)")
}

@Test func fallbackIsTraditionalChineseOfTaiwan() {
    #expect(TranslationLanguage.fallback == .traditionalChinese)
    #expect(TranslationLanguage.fallback.rawValue == "zh-Hant-TW")
}

private typealias PreferredCase = (tags: [String], expected: TranslationLanguage)

@Test(arguments: [
    (["en-US"], TranslationLanguage.traditionalChinese),
    (["en-US", "ja-JP"], .japanese),
    (["fr-FR", "en-US"], .french),
    (["zh-Hans-CN"], .simplifiedChinese),
    (["zh-Hant-TW"], .traditionalChinese),
    (["zh-Hant-HK"], .traditionalChinese),
    (["zh-TW"], .traditionalChinese),
    (["zh_HK"], .traditionalChinese),
    (["zh-MO"], .traditionalChinese),
    (["zh-CN"], .simplifiedChinese),
    (["zh"], .simplifiedChinese),
    (["ZH-hant"], .traditionalChinese),
    (["fi-FI", "de-DE"], .german),
    (["pt-BR"], .portuguese),
    (["pt_PT"], .portuguese),
    (["es-419"], .spanish),
    ([], .traditionalChinese),
    (["en-GB", "en-US"], .traditionalChinese),
    (["fi"], .traditionalChinese),
])
func preferredLanguageIsTheFirstListedNonEnglishTag(
    tags: [String], expected: TranslationLanguage
) {
    #expect(TranslationLanguage.preferred(from: tags) == expected, "\(tags)")
}

@Test func onlyTheListedTagsParse() {
    #expect(TranslationLanguage(rawValue: "zh-Hant") == nil)
    #expect(TranslationLanguage(rawValue: "en") == nil)
}

@Test func targetNames() {
    #expect(TranslationTarget.english.englishName == "English")
    #expect(TranslationTarget.language(zhHans).englishName == "Simplified Chinese")
    #expect(TranslationTarget.language(zhHant).englishName.contains("Traditional Chinese"))
    #expect(TranslationTarget.language(.japanese).englishName == "Japanese")
}

// MARK: Direction

@Test(arguments: [zhHans, zhHant])
func chineseProseGoesIntoEnglishInEitherScript(chosen: TranslationLanguage) {
    #expect(target(simplified, chosen) == .english)
    #expect(target(traditional, chosen) == .english)
}

@Test(arguments: [zhHans, zhHant])
func englishProseGoesIntoChinese(chosen: TranslationLanguage) {
    #expect(target(englishProse, chosen) == .language(chosen))
}

@Test(arguments: [zhHans, zhHant])
func chineseWithEnglishProductNamesStaysChinese(chosen: TranslationLanguage) {
    #expect(target("我们下周用 iPhone 15 Pro 测试新的 SwiftUI 界面", chosen) == .english)
    #expect(target("我們下週用 iPhone 15 Pro 測試新的 SwiftUI 介面", chosen) == .english)
}

@Test(arguments: [zhHans, zhHant])
func englishWithAChineseWordStaysEnglish(chosen: TranslationLanguage) {
    #expect(target("Let's meet at the 茶餐厅 tomorrow", chosen) == .language(chosen))
    #expect(target("Let's meet at the 茶餐廳 tomorrow", chosen) == .language(chosen))
}

@Test(arguments: [zhHans, zhHant])
func veryShortSelections(chosen: TranslationLanguage) {
    for text in ["好", "你好", "谢谢", "會議", "你好吗"] {
        #expect(target(text, chosen) == .english, "\(text)")
    }
    for text in ["Hello", "Thank you", "OK", "ok", "Hi there"] {
        #expect(target(text, chosen) == .language(chosen), "\(text)")
    }
}

@Test func thirdLanguageGoesIntoTheChosenOne() {
    let french = "Nous avons discuté du nouveau projet cet après-midi et tout le monde l'aime."
    #expect(target(french, zhHans) == .language(zhHans))
    #expect(target(french, zhHant) == .language(zhHant))
    #expect(target(french, .spanish) == .language(.spanish))
}

@Test func spanishWithSpanishChosenGoesIntoEnglish() {
    let spanish = "Ayer fuimos al mercado para comprar frutas y verduras frescas para la cena."
    #expect(target(spanish, .spanish) == .english)
    #expect(target("Hola amigo", .spanish) == .english)
    #expect(target("Gracias", .spanish) == .english)
}

@Test func englishWithSpanishChosenGoesIntoSpanish() {
    #expect(target(englishProse, .spanish) == .language(.spanish))
    #expect(target("Thank you", .spanish) == .language(.spanish))
}

@Test func japaneseTextByScript() {
    let japanese = "私は昨日、友達と一緒に新しいレストランへ行きました。料理はとても美味しかったです。"
    #expect(target(japanese, .japanese) == .english)
    #expect(target(japanese, zhHans) == .language(zhHans))
    #expect(target(japanese, zhHant) == .language(zhHant))
    #expect(target("ありがとう", .japanese) == .english)
    #expect(target(englishProse, .japanese) == .language(.japanese))
}

@Test func koreanTextByScript() {
    let korean = "저는 어제 친구와 함께 새로운 식당에 갔습니다. 음식이 정말 맛있었어요."
    #expect(target(korean, .korean) == .english)
    #expect(target(korean, zhHans) == .language(zhHans))
    #expect(target("안녕하세요", .korean) == .english)
}

@Test func otherScriptsGoIntoEnglishWhenChosen() {
    #expect(
        target("Я вчера ходил в магазин с другом, и нам всё очень понравилось.", .russian)
            == .english)
    #expect(target("ฉันไปตลาดกับเพื่อนเมื่อวานนี้และซื้อผลไม้สดมากมาย", .thai) == .english)
    #expect(
        target("Wir haben gestern im Park gespielt und danach Kuchen gegessen.", .german)
            == .english)
}

@Test(arguments: ["12345", "!!! ???", "", "  \n", "😀 😀", "3.14 + 2 = 5.14"])
func textWithoutLettersGoesIntoTheChosenLanguage(text: String) {
    #expect(target(text, zhHans) == .language(zhHans))
    #expect(target(text, zhHant) == .language(zhHant))
    #expect(target(text, .spanish) == .language(.spanish))
}

@Test(arguments: ["喬治・布希", "乔治・布什"], [zhHans, zhHant])
func katakanaMiddleDotInAChineseNameIsNotKana(text: String, chosen: TranslationLanguage) {
    #expect(target(text, chosen) == .english)
}

@Test func fullWidthPaddingAroundMixedTextDoesNotChangeTheTarget() {
    let padding = "\u{3000}\u{3000}\n\r\n"
    let text = "nE地M "
    #expect(target(padding + text + padding, .japanese) == target(text, .japanese))
}
