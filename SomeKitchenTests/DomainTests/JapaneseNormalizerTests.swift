import Foundation
import Testing
@testable import SomeKitchen

@Suite("JapaneseNormalizer")
struct JapaneseNormalizerTests {
    @Test("Normalizes full-width/half-width Latin, digits, katakana, and hiragana", arguments: [
        ("ニンジン", "にんじん"),
        ("ﾆﾝｼﾞﾝ", "にんじん"),
        ("にんじん", "にんじん"),
        ("ＡＢＣ１２３", "abc123"),
        ("ｶﾞﾗｽ", "がらす"),
        ("ガラス", "がらす"),
        ("  ひじき　煮\t\nセット  ", "ひじき 煮 せっと")
    ])
    func normalizeEquivalence(input: String, expected: String) {
        #expect(JapaneseNormalizer.normalizeForSearch(input) == expected)
    }

    @Test("Prolonged sound marks and katakana/hiragana normalize consistently")
    func prolongedSoundAndCaseFolding() {
        let katakana = JapaneseNormalizer.normalizeForSearch("カレー粉")
        let halfwidth = JapaneseNormalizer.normalizeForSearch("ｶﾚｰ粉")
        let hiragana = JapaneseNormalizer.normalizeForSearch("かれー粉")

        #expect(katakana == halfwidth)
        #expect(katakana == hiragana)

        let upper = JapaneseNormalizer.normalizeForSearch("ＳＡＬＴ")
        let lower = JapaneseNormalizer.normalizeForSearch("salt")
        #expect(upper == lower)
    }

    @Test("Multi-token AND search matches across candidate fields")
    func multiTokenMatching() {
        let candidates = ["鶏もも肉", "とりもも", "肉類・精肉"]

        #expect(JapaneseNormalizer.matches(query: "トリモモ", candidates: candidates))
        #expect(JapaneseNormalizer.matches(query: "ﾄﾘﾓﾓ 精肉", candidates: candidates))
        #expect(JapaneseNormalizer.matches(query: "鶏　肉類", candidates: candidates))
        #expect(!JapaneseNormalizer.matches(query: "とりもも 魚", candidates: candidates))
    }

    @Test("Empty or whitespace queries match everything; empty candidates fail non-empty queries")
    func boundaryQueries() {
        #expect(JapaneseNormalizer.matches(query: "", candidates: ["塩"]))
        #expect(JapaneseNormalizer.matches(query: "   \u{3000}\t ", candidates: []))
        #expect(!JapaneseNormalizer.matches(query: "塩", candidates: []))
    }
}
