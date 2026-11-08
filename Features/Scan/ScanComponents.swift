import SwiftUI

// MARK: - Photo thumbnails

/// A small photo thumbnail with a remove button. Used in the camera sheet and on the Scan screen.
struct PageThumbnail: View {
    let image: UIImage
    let number: Int
    let total: Int
    var badge: String? = nil
    var onRemove: (() -> Void)?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 64, height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.15)))
                .overlay(alignment: .bottomLeading) {
                    if let badge {
                        Text(badge)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.regularMaterial, in: Capsule())
                            .padding(4)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel(badge.map { "Photo \(number) of \(total), \($0)" } ?? "Photo \(number) of \(total)")
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.black.opacity(0.7))
                        .frame(width: 48, height: 48, alignment: .topTrailing)
                        .contentShape(Rectangle())
                }
                .offset(x: 10, y: -10)
                .accessibilityLabel("Remove photo \(number)")
                .accessibilityIdentifier("scan.page.remove.\(number)")
            }
        }
        .padding(.top, 10)
        .padding(.trailing, 10)
    }
}

/// The photos behind the current text, removable before explaining again.
struct ScanPhotoTray: View {
    let pages: [ScanPage]
    let isBusy: Bool
    let onRemove: (ScanPage.ID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(pages.count == 1 ? "Your photo" : "Your \(pages.count) photos")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                        PageThumbnail(
                            image: page.thumbnail, number: index + 1, total: pages.count,
                            badge: page.isFront ? "Name" : nil,
                            onRemove: isBusy ? nil : { onRemove(page.id) }
                        )
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("scan.pages")
    }
}

// MARK: - Avoid chips

/// "I'm avoiding..." as removable chips, one-tap common choices, and a field to add anything else.
struct AvoidChipsSection<Field: Hashable>: View {
    @Bindable var model: ScanViewModel
    var focused: FocusState<Field?>.Binding
    let field: Field
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("I'm avoiding...")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            if !model.avoiding.isEmpty {
                ScanChipFlow(spacing: 8) {
                    ForEach(model.avoiding, id: \.self) { item in
                        Button {
                            model.removeAvoid(item)
                        } label: {
                            HStack(spacing: 6) {
                                Text(item.capitalizedFirst)
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.bold))
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 48)
                            .foregroundStyle(.white)
                            .background(Color("AccentFill"), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(item), avoiding")
                        .accessibilityHint("Removes it from your avoid list.")
                        .accessibilityIdentifier("scan.avoid.chip.\(item.lowercased())")
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("scan.avoid.current")
            }

            let suggestions = ScanViewModel.commonAvoids.filter { !model.isAvoiding($0) }
            if !suggestions.isEmpty {
                ScanChipFlow(spacing: 8) {
                    ForEach(suggestions, id: \.self) { item in
                        Button {
                            model.addAvoid(item)
                        } label: {
                            Label(item.capitalizedFirst, systemImage: "plus")
                                .padding(.horizontal, 14)
                                .frame(minHeight: 48)
                                .background(Color(.secondarySystemBackground), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add \(item)")
                        .accessibilityIdentifier("scan.avoid.add.\(item.lowercased())")
                    }
                }
            }

            TextField("Something else? e.g. sesame", text: $draft)
                .focused(focused, equals: field)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit(commitDraft)
                .padding(12)
                .frame(minHeight: 48)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .onChange(of: focused.wrappedValue) { _, now in
                    if now != field { commitDraft() }
                }
                .accessibilityLabel("Add something to avoid")
                .accessibilityHint("Type it and press Done. Separate several with commas.")
                .accessibilityIdentifier("scan.avoiding")
        }
    }

    private func commitDraft() {
        guard !draft.trimmed.isEmpty else { return }
        model.addAvoid(draft)
        draft = ""
    }
}

private extension String {
    /// "tree nuts" → "Tree nuts".
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// Wraps chips onto new lines so they never clip at large text sizes.
struct ScanChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = arrange(subviews, maxWidth: maxWidth)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for (index, size) in row.items {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [(Int, CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            size.width = min(size.width, maxWidth)
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if needed > maxWidth, !row.items.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append((index, size))
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

/// Buttons side by side in equal widths when every title fits on one line; otherwise stacked full width.
/// So "Choose photos" never wraps to "Choose / photos" next to a "Paste text" that fits.
struct EqualRowOrStack: Layout {
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let width = proposal.width ?? (ideals.map(\.width).reduce(0, +) + gaps(subviews))
        if let column = rowWidth(ideals: ideals, width: width, subviews: subviews) {
            let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
            return CGSize(width: width, height: height)
        }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + gaps(subviews))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        if let column = rowWidth(ideals: ideals, width: bounds.width, subviews: subviews) {
            let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
            for (index, subview) in subviews.enumerated() {
                let x = bounds.minX + CGFloat(index) * (column + spacing)
                subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: column, height: height))
            }
        } else {
            var y = bounds.minY
            for subview in subviews {
                let height = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
                subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
                y += height + spacing
            }
        }
    }

    private func gaps(_ subviews: Subviews) -> CGFloat { spacing * CGFloat(max(subviews.count - 1, 0)) }

    /// The equal column width when every subview fits in it at its natural width, else nil (stack).
    private func rowWidth(ideals: [CGSize], width: CGFloat, subviews: Subviews) -> CGFloat? {
        let column = (width - gaps(subviews)) / CGFloat(max(subviews.count, 1))
        return ideals.allSatisfy({ $0.width <= column + 0.5 }) ? column : nil
    }
}
