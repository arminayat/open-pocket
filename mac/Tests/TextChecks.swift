import Foundation

/// What is done to words: the lines of a transcript, corrections, search, transcripts from other apps, Markdown and links.
@MainActor
enum TextChecks {
    static func run() {
        lines()
        corrections()
        search()
        imports()
        speech()
        markdown()
        links()
    }

    static func lines() {
        let talk = TranscriptText(lines: [
            .init(text: "Shall we begin?", start: 0.4, end: 1.6, speaker: 0), .init(text: " Yes,\n please. ", start: 2, end: 2.9, speaker: 1),
            .init(text: "  ", start: 3, end: 4, speaker: 2), .init(text: "Good.", start: 5, end: 5.5, speaker: 0),
        ])
        check(talk.text == "Shall we begin?\nYes, please.\nGood." && talk.speakers == ["", ""], "nobody who said nothing")
        check(talk.lines[1] == TranscriptLine(text: "Yes, please.", start: 2, end: 2.9, speaker: 1))
        check(talk.firstUnnamed == [0, 1])
        let named = talk.naming(1, "Anna")
        check(named.readable() == "Speaker 1: Shall we begin?\nAnna: Yes, please.\nSpeaker 1: Good.")
        check(named.readable(times: true).hasPrefix("[0:00] Speaker 1: Shall we begin?\n[0:02] Anna: "))
        check(named.naming(0, "Anna").speakers == ["Anna"], "the same name is the same person")
        check(talk.editing(2, text: "").text == "Shall we begin?\nYes, please.", "an emptied line disappears")
        let someone = talk.editing(2, text: "Good.", voice: .named("Ben"))
        check(someone.speakers == ["", "", "Ben"] && someone.lines[2].speaker == 2, "someone new, for one line")
        check(TranscriptText.line(at: 2.1, in: talk.lines) == 1 && TranscriptText.line(at: 0.1, in: talk.lines) == nil)
        check(!TranscriptText.validMarks([0, 0, 0], text: "a\nb", speakers: 1), "marks for other lines")
        let long = TranscriptText.split(String(repeating: "Somebody said this whole sentence. ", count: 40))
        check(long.count == 10 && long.allSatisfy { $0.text.hasSuffix(".") }, "a long paragraph is cut after sentences")
    }

    static func corrections() {
        func fix(_ text: String, _ wrong: String, _ right: String) -> String { WordCorrections.replace(text, wrong, right).text }
        check(fix("Katrin’s car in Katrineholm, KATRIN.", "Katrin", "Catrin") == "Catrin’s car in Katrineholm, Catrin.", "whole words only")
        check(fix("Recieve it. We recieve it.", "recieve", "receive") == "Receive it. We receive it.", "a capital stays one")
        check(fix("李明说李明好", "李明", "黎明") == "黎明说黎明好", "scripts without spaces")
        check(fix("Anna Berg met Anna and anna berg.", "Anna", "Anna Berg") == "Anna Berg met Anna Berg and Anna Berg.", "nothing twice")
        check(fix("Jon Smith, Jon and JON SMITHSON", "Jon", "John Smith") == "John Smith, John Smith and John Smith SMITHSON")
        check(fix("Jonn said", "Jonn", "Jon S") == "Jon S said" && fix("Anna Bergh Olsen", "Bergh", "Anna Berg Olsen") == "Anna Berg Olsen")
        check(fix("一 X 一", "X", "一 一") == "一 一 一" && fix("東京都と東京", "東京", "東京都") == "東京都と東京都")
        check(fix("Straus spielt, Strauss, STRAUSS, Strauß.", "Strauß", "Kraus") == "Straus spielt, Strauss, STRAUSS, Kraus.", "“ß” is neither “s” nor “ss”")
        check(fix("Herr Weiss, Weiß", "Weiss", "Weiß") == "Herr Weiß, Weiß" && fix("ﬁne, fine", "fine", "good") == "ﬁne, good")
        check(fix("İstanbul’da Jon ile, jon!", "Jon", "Can") == "İstanbul’da Can ile, Can!", "letters that get longer in lower case")
        check(fix("Νίκος; ΝΊΚΟΣ.Ναι· Νίκοσα", "Νίκος", "Πέτρος") == "Πέτρος; Πέτρος.Ναι· Νίκοσα", "both small sigmas")
        check(fix("👍 Jon 👩‍💻 Jon", "Jon", "John") == "👍 John 👩‍💻 John", "after characters of several units")
        // Marks belong to their letter. This is typed letter by letter, so parts of words are searched as well.
        for (text, part) in [("कि", "क"), ("தமிழ்", "தம"), ("বাংলা", "ব"), ("กิน", "ก"), ("น้ำ", "น"), ("שָׁלוֹם", "ש"), ("مُحَمَّد", "م"), ("👍🏽", "👍"), ("❤️", "❤"), ("か\u{3099}", "か")] {
            check(fix(text, part, "x") == text, text)
            check(fix("a \(text), \(text)", text, "x") == "a x, x", text)
        }
        check(WordCorrections.changedWord(from: "I met Jon, yesterday.", to: "I met John, yesterday.").map { [$0.wrong, $0.right] } == ["Jon", "John"])
        check(WordCorrections.changedWord(from: "It is a test", to: "It was a test") == nil, "“is” is right elsewhere")
        check(WordCorrections.changedWord(from: "one two three four five", to: "something else was said here") == nil)
        let old = WordCorrection(wrong: "Jon", right: "John", updatedAt: "2026-12-23T10:00:00.000Z")
        let removed = WordCorrection(wrong: "jon", right: nil, updatedAt: "2026-12-24T10:00:00.000Z")
        check(WordCorrections.merge([old], [removed]) == [removed] && WordCorrections.merge([removed], [old]) == [removed], "the newest decision")
        check(WordCorrections.apply([old], to: "Jon!") == "John!" && WordCorrections.apply([removed], to: "Jon!") == "Jon!")
    }

    static func search() {
        let items = [
            LibrarySearch.Item(id: "a", texts: [.transcript: "Nothing new.\nThe kuche is ready."]),
            LibrarySearch.Item(id: "b", texts: [.title: "Küche", .transcript: "The tiles are too small.\nWe order 300 boxes."]),
        ]
        let engine = LibrarySearch()
        check(engine.hits("KUCHE", in: items).map(\.id) == ["b", "a"], "a title says more than a transcript")
        check(engine.hits("boxes küche", in: items).map(\.id) == ["b"], "every word, wherever it is")
        check(engine.hits("  ", in: items).isEmpty)
        let found = LibrarySearch.excerpt("First.\nWe order 300 small boxes today.", "boxes")
        check(found == .init(before: "We order 300 small ", match: "boxes", after: " today.", line: 1))
        for text in ["हिन्दी में", "தமிழ்", "น้ำกิน", "שָׁלוֹם", "👍🏽 👨‍👩‍👧 ❤️", "か\u{3099}"] {
            for part in text.unicodeScalars.map(String.init) + text.map(String.init) {
                let excerpt = LibrarySearch.excerpt(text, part)
                check(excerpt.map { $0.before + $0.match + $0.after == text } ?? true, "\(text): \(part)")
                check(engine.hits(part, in: [.init(id: "a", texts: [.transcript: text])]).isEmpty || excerpt != nil, "a hit shows where: \(text): \(part)")
            }
        }
    }

    static func imports() {
        let subtitles = TranscriptImport.read("""
            1\r\n00:00:01,000 --> 00:00:03,500\r\nAnna: Hello there,\r\n\r\n2\r\n00:00:03,600 --> 00:00:05,000\r\nAnna: how are you?\r\n\r
            3\r\n00:00:06,000 --> 00:00:07,000\r\nBen: Fine.\r\n
            """)
        check(subtitles.text == "Hello there, how are you?\nFine." && subtitles.speakers == ["Anna", "Ben"], "SRT with names")
        check(subtitles.lines[0].start == 1 && subtitles.lines[0].end == 5)
        let web = TranscriptImport.read("WEBVTT\n\n00:01.000 --> 00:02.000\n<v Anna Berg>Hello</v>\n\n00:03.500 --> 00:05.000\n<v Ben>Hi</v>")
        check(web.speakers == ["Anna Berg", "Ben"] && web.lines[1].start == 3.5, "WebVTT")
        let heads = TranscriptImport.read("Anna Berg  0:12\nHello there.\n\nBen  1:15\nHi.")
        check(heads.text == "Hello there.\nHi." && heads.speakers == ["Anna Berg", "Ben"] && heads.lines[1].start == 75, "names and times above the words")
        let stamped = TranscriptImport.read("[0:12] Hello there.\n[1:00:15] Bye.")
        check(stamped.lines.map(\.start) == [12, 3615] && stamped.speakers.isEmpty, "times in front")
        let plain = TranscriptImport.read("One thing: this is only text.\nAnd more.")
        check(plain.text == "One thing: this is only text.\nAnd more." && plain.marks.isEmpty, "a colon is no name")
    }

    static func speech() {
        // Four seconds of speech, one of silence, five of speech.
        let frames = SpeechFrames(secondsPerFrame: 0.036, speech: (0..<278).map { !(111..<139).contains($0) })
        let pieces = frames.pieces(longest: 6)
        check(pieces.count == 2 && (111..<139).contains(pieces[0].last) && pieces[1].last == 278, "cut in the pause")
        let times = frames.times(of: ["Something that takes four seconds.", "And something that takes a little longer."], in: .init(first: 0, last: 278))
        check(times[0].start == 0 && abs(times[1].start - 5) < 0.1 && times[0].end == times[1].start, "the second sentence begins after it")
        // 32 kbps, 16 kHz, mono: 144 bytes a frame, with the loudness in the side information.
        func frame(_ gain: UInt8) -> Data { Data([0xff, 0xf3, 0x48, 0xc0, 0, 0, 0, gain >> 6, gain << 2]) + Data(count: 135) }
        let audio = (0..<100).reduce(into: Data()) { $0 += frame((40..<60).contains($1) ? 90 : 180) }
        check(SpeechFrames(audio)?.speech.filter { !$0 }.count == 18, "loud and quiet, and soft edges belong to the words")
        check(SpeechFrames(audio + Data("ID3".utf8) + Data(count: 141)) == nil, "another format gets no guesses")
    }

    static func markdown() {
        check(MarkdownText.blocks("# Plan ##\nFirst line\ngoes on\n\n- One\n  still one\n    1. Deeper\n- [x] Done\n---\nEnd") == [
            .heading(1, "Plan"), .paragraph("First line\ngoes on"), .item(0, "•", "One still one"), .item(2, "1.", "Deeper"), .check(true, "Done"),
            .rule, .paragraph("End"),
        ])
        check(MarkdownText.blocks("2026 was good.\n#hashtag") == [.paragraph("2026 was good.\n#hashtag")], "no list and no heading")
    }

    static func links() {
        let id = "2026-12-24/20261224081212"
        check(RecordingNote.link(id) == "openpocket://recordings/2026-12-24%2F20261224081212" && RecordingNote.id(in: RecordingNote.link(id)) == id)
        check(["openpocket://oauth/callback?code=1", "openpocket://recordings/", "https://recordings/x"].allSatisfy { RecordingNote.id(in: $0) == nil })
    }
}
