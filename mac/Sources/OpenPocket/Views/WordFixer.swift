import SwiftUI

/// Corrects a word or name everywhere, and says beforehand how much changes.
struct WordFixer: View {
    @ObservedObject var store: RecordingsStore
    var close: () -> Void
    var fix: (RecordingsPage.Correction) -> Void
    @StateObject private var wrong = Box("")
    @StateObject private var right = Box("")
    @FocusState private var focus: Field?
    private enum Field { case wrong, right }

    private var correction: RecordingsPage.Correction {
        .init(wrong: wrong.value.trimmingCharacters(in: .whitespaces), right: right.value.trimmingCharacters(in: .whitespaces))
    }
    private var isValid: Bool { !correction.right.isEmpty && WordCorrections.isValid(correction.wrong, correction.right) }

    private var found: String? {
        guard !correction.wrong.isEmpty else { return nil }
        // Without the right word yet, every place counts.
        let uses = store.uses(of: correction.wrong, isValid ? correction.right : "\u{0}")
        guard uses.times > 0 else { return "“\(correction.wrong)” isn’t in any recording yet." }
        return "“\(correction.wrong)” is there \(uses.times == 1 ? "once" : "\(uses.times) times") in \(count(uses.recordings, "recording", "recordings"))."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Fix a word").font(Typeface.serif(28)).foregroundStyle(Palette.ink)
            HStack(alignment: .bottom, spacing: 10) {
                field("Wrong", "Jon", $wrong.value, .wrong) { focus = .right }
                Image(systemName: "arrow.right").foregroundStyle(Palette.muted).frame(height: 36).accessibilityHidden(true)
                field("Right", "John", $right.value, .right, submit: save)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(found ?? " ").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.ink).monospacedDigit()
                Text("Changes whole words in transcripts, titles and summaries, and in every new transcript.")
                    .font(.system(size: 13)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", action: close).buttonStyle(SecondaryButtonStyle(compact: true)).keyboardShortcut(.cancelAction)
                Button("Fix", action: save).buttonStyle(SmallPrimaryButtonStyle(height: 34)).disabled(!isValid)
            }
        }
        .padding(24).frame(width: 460).background(Palette.background)
        .onAppear { focus = .wrong }
    }

    private func save() {
        guard isValid else { return }
        fix(correction)
        close()
    }

    private func field(_ label: String, _ example: String, _ text: Binding<String>, _ field: Field, submit: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.body)
            Editable(text: text, placeholder: example).font(.system(size: 14)).autocorrectionDisabled()
                .focused($focus, equals: field).onSubmit(submit)
                .padding(.horizontal, 10).frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.field))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(focus == field ? Palette.link : Palette.controlBorder))
        }
    }
}

/// Words and names the person corrected, which every new transcript gets right.
struct CorrectedWords: View {
    @ObservedObject var store: RecordingsStore
    @StateObject private var isAdding = Box(false)

    var body: some View {
        let words = store.records.corrections.compactMap { item in item.right.map { (wrong: item.wrong, right: $0) } }
        VStack(alignment: .leading, spacing: 0) {
            Row(title: "Corrected words", detail: "Names and terms that are often heard wrong. Every new transcript gets them right.", showDivider: !words.isEmpty) {
                Button("Add a word…") { isAdding.value = true }.buttonStyle(SecondaryButtonStyle(compact: true))
            }
            ForEach(words, id: \.wrong) { word in
                HStack(spacing: 6) {
                    Text(word.right.isEmpty ? "Removed" : word.right).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text("instead of “\(word.wrong)”").font(.system(size: 13)).foregroundStyle(Palette.muted)
                    Spacer(minLength: 8)
                    IconButton(icon: "xmark", label: "Stop correcting “\(word.wrong)”", size: 11) { store.forgetWord(word.wrong, undo: nil) }
                }
                .padding(.horizontal, 16).padding(.vertical, 5)
            }
            if !words.isEmpty { Color.clear.frame(height: 6) }
        }
        .sheet(isPresented: $isAdding.value) {
            WordFixer(store: store) { isAdding.value = false } fix: { store.fixWord($0.wrong, $0.right, undo: nil) }
        }
    }
}
