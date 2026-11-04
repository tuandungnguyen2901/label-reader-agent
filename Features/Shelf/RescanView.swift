import PhotosUI
import SwiftUI

/// Scan a saved product again and see "What changed". Allergen and flag changes come first.
struct RescanView: View {
    @Bindable var model: RescanViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editorFocused: Bool
    @State private var photoItem: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let diff = model.diff, let analysis = model.newAnalysis {
                        changesSection(diff, analysis: analysis)
                    } else {
                        form
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Rescan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if model.diff == nil {
                        Button("Cancel") { dismiss() }
                            .frame(minWidth: 48, minHeight: 48)
                            .accessibilityIdentifier("rescan.cancel")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.diff != nil {
                        Button("Done") { dismiss() }
                            .frame(minWidth: 48, minHeight: 48)
                            .accessibilityIdentifier("rescan.done")
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editorFocused = false }
                }
            }
            .fullScreenCover(isPresented: $model.isShowingCamera) {
                CameraScanSheet { image in
                    editorFocused = false
                    model.readCapturedImage(image)
                }
            }
        }
        .sheetTextSize()
    }

    // MARK: Form

    @ViewBuilder
    private var form: some View {
        Text("Scan the label again to see what changed.")
            .font(.body)

        VStack(alignment: .leading, spacing: 12) {
            Button {
                editorFocused = false
                model.startCameraScan()
            } label: {
                Label("Scan with camera", systemImage: "camera.viewfinder")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color("AccentFill"))
            .disabled(model.isReadingPhoto || model.isLoading)
            .accessibilityIdentifier("rescan.camera")

            if let notice = model.cameraNotice {
                Label(notice, systemImage: "info.circle")
                    .font(.callout)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("rescan.cameraNotice")
            }

            PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                Label("Choose a photo", systemImage: "photo.on.rectangle")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .disabled(model.isReadingPhoto || model.isLoading)
            .accessibilityHint("Reads the ingredients from a photo. The photo stays on your phone.")
            .accessibilityIdentifier("rescan.photo")
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                editorFocused = false
                photoItem = nil
                model.readPhoto { try await item.loadTransferable(type: Data.self) }
            }
        }

        VStack(alignment: .leading, spacing: 8) {
            Text("New ingredients")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            TextEditor(text: $model.labelText)
                .focused($editorFocused)
                .frame(minHeight: 120)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topLeading) {
                    if model.labelText.isEmpty {
                        Text("Paste the new ingredient list here")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 16)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("New ingredients")
                .accessibilityHint("Paste or type the ingredient list")
                .accessibilityIdentifier("rescan.labelText")
            ViewThatFits(in: .horizontal) {
                HStack { textButtons }
                VStack(alignment: .leading) { textButtons }
            }
        }

        if let message = model.errorMessage {
            Label(message, systemImage: "exclamationmark.triangle")
                .font(.callout)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("rescan.error")
        }

        if model.isReadingPhoto || model.isLoading {
            ProgressRow(text: model.isReadingPhoto ? "Reading the photo..." : "Reading the label...",
                        stopID: "rescan.stop") { model.cancel() }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("rescan.loading")
        } else {
            Button {
                editorFocused = false
                model.rescan()
            } label: {
                Text("Check again")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color("AccentFill"))
            .disabled(!model.canRescan)
            .accessibilityIdentifier("rescan.run")
        }
    }

    @ViewBuilder
    private var textButtons: some View {
        Button {
            if let text = UIPasteboard.general.string { model.labelText = text }
        } label: {
            Label("Paste", systemImage: "doc.on.clipboard")
                .frame(minHeight: 48)
        }
        .accessibilityIdentifier("rescan.paste")
        if !model.savedLabelText.isEmpty {
            Spacer()
            Button {
                model.useSavedText()
            } label: {
                Label("Use saved text", systemImage: "text.badge.checkmark")
                    .frame(minHeight: 48)
            }
            .accessibilityHint("Checks the same ingredients again.")
            .accessibilityIdentifier("rescan.useSaved")
        }
    }

    // MARK: What changed

    @ViewBuilder
    private func changesSection(_ diff: ScanDiff, analysis: LabelAnalysis) -> some View {
        Text("What changed")
            .font(.title2.bold())
            .accessibilityAddTraits(.isHeader)

        if diff.isEmpty {
            Label("No changes. Same recipe.", systemImage: "checkmark.seal")
                .font(.body)
                .accessibilityIdentifier("rescan.noChanges")
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(diff.changes.enumerated()), id: \.offset) { index, change in
                    Label(change.text, systemImage: change.symbolName)
                        .font(change.isImportant ? .body.weight(.semibold) : .body)
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("rescan.change.\(index)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("rescan.changes")
        }

        Text("Saved to My Shelf.")
            .font(.footnote)
            .foregroundStyle(.secondary)

        NavigationLink {
            ResultView(analysis: analysis, avoiding: model.avoiding)
        } label: {
            Text("See the full result")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("rescan.fullResult")
    }
}
