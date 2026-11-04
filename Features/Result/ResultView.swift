import SwiftUI

/// Shows a `LabelAnalysis`. Minimal for now (headline + summary); task 6 adds verdict, chips, cards, and the filter.
struct ResultView: View {
    let analysis: LabelAnalysis

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(analysis.headline)
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("result.headline")
                Text(analysis.summary)
                    .font(.body)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("Result")
        .navigationBarTitleDisplayMode(.inline)
    }
}
