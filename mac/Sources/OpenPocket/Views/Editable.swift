import AppKit
import SwiftUI

/// A text field that grows with its text; plain text in offscreen snapshot renders, which can't draw text fields.
struct Editable: View {
    @Binding var text: String
    var placeholder: String
    @Environment(\.isSnapshot) private var isSnapshot
    var body: some View {
        if isSnapshot {
            Text(text.isEmpty ? placeholder : text).foregroundStyle(text.isEmpty ? Palette.faint : Palette.ink)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        } else { TextField(placeholder, text: $text, axis: .vertical).textFieldStyle(.plain).foregroundStyle(Palette.ink) }
    }
}

/// As the background of a text field or editor: puts the cursor there, behind the text, as soon as it is on the screen.
/// `@FocusState` selects the whole text, so the next key would replace it, and does nothing in a popover that is opening.
struct CursorHere: NSViewRepresentable {
    final class Placer: NSView {
        private var tries = 0

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            place()
        }

        private func place() {
            guard let window, tries < 25 else { return }
            tries += 1
            if let input = input(in: window.contentView) {
                if (input as? NSTextField)?.currentEditor() == nil { window.makeFirstResponder(input) }
                if let editor = (input as? NSTextField)?.currentEditor() ?? input as? NSTextView {
                    editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0)
                    return editor.scrollRangeToVisible(editor.selectedRange)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in self?.place() }
        }

        /// The field or editor this view lies behind.
        private func input(in view: NSView?) -> NSView? {
            guard let view else { return nil }
            let isInput = (view as? NSTextField)?.isEditable ?? (view as? NSTextView).map { $0.isEditable && !$0.isFieldEditor } ?? false
            if isInput, view.convert(view.bounds, to: nil).intersects(convert(bounds, to: nil)) { return view }
            for child in view.subviews { if let found = input(in: child) { return found } }
            return nil
        }
    }

    func makeNSView(context: Context) -> Placer { Placer() }
    func updateNSView(_ view: Placer, context: Context) {}
}

/// Small buttons side by side, going on in the next row when one is full.
struct Flow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(subviews, proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in rows(subviews, bounds.width) {
            var x = bounds.minX
            for index in row.items {
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: .unspecified)
                x += subviews[index].sizeThatFits(.unspecified).width + spacing
            }
        }
    }

    private func rows(_ subviews: Subviews, _ width: CGFloat) -> [(items: [Int], width: CGFloat, y: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, y: CGFloat, height: CGFloat)] = []
        for (index, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if var last = rows.last, last.width + spacing + size.width <= width {
                last.items.append(index)
                last.width += spacing + size.width
                last.height = max(last.height, size.height)
                rows[rows.count - 1] = last
            } else { rows.append(([index], size.width, rows.last.map { $0.y + $0.height + spacing } ?? 0, size.height)) }
        }
        return rows
    }
}
