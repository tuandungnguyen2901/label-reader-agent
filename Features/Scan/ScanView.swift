import PhotosUI
import SwiftUI

/// Pick a photo of a label or paste its text, add what you're avoiding, and get the explanation.
struct ScanView: View {
    @Bindable var model: ScanViewModel
    @FocusState private var focused: Field?
    @State private var photoItem: PhotosPickerItem?

    private enum Field { case label, avoiding }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    cameraButton
                    if let notice = model.cameraNotice {
                        cameraNoticeView(notice)
                    }
                    photoButton
                }
                labelSection
                avoidingSection
                if let message = model.errorMessage {
                    errorBanner(message)
                }
                analyzeButton
            }
            .padding()
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Label Reader")
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = nil }
            }
        }
        .fullScreenCover(isPresented: $model.isShowingCamera) {
            CameraScanSheet { image in
                focused = nil
                model.readCapturedImage(image)
            }
        }
        .navigationDestination(isPresented: resultPresented) {
            if let analysis = model.analysis {
                ResultView(analysis: analysis, avoiding: model.avoiding, compareExplainer: model.explainer,
                           purchaseName: SavedScan.defaultName(for: analysis))
            }
        }
    }

    private var resultPresented: Binding<Bool> {
        Binding(
            get: { model.analysis != nil },
            set: { if !$0 { model.dismissResult() } }
        )
    }

    private var cameraButton: some View {
        Button {
            focused = nil
            model.startCameraScan()
        } label: {
            Label("Scan with camera", systemImage: "camera.viewfinder")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
        .disabled(model.isReadingPhoto || model.isLoading)
        .accessibilityHint("Point the camera at the ingredients. The photo stays on your phone.")
        .accessibilityIdentifier("scan.camera")
    }

    private func cameraNoticeView(_ notice: String) -> some View {
        Label(notice, systemImage: "info.circle")
            .font(.callout)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("scan.cameraNotice")
    }

    @ViewBuilder
    private var photoButton: some View {
        #if DEBUG
        if SamplePhoto.isEnabled {
            Button {
                focused = nil
                model.readPhoto { SamplePhoto.pngData() }
            } label: {
                photoButtonLabel
            }
            .buttonStyle(.bordered)
            .disabled(model.isReadingPhoto || model.isLoading)
            .accessibilityIdentifier("scan.photo")
        } else {
            photoPicker
        }
        #else
        photoPicker
        #endif
    }

    private var photoPicker: some View {
        PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
            photoButtonLabel
        }
        .buttonStyle(.bordered)
        .disabled(model.isReadingPhoto || model.isLoading)
        .accessibilityHint("Reads the ingredients from a photo. The photo stays on your phone.")
        .accessibilityIdentifier("scan.photo")
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            focused = nil
            photoItem = nil
            model.readPhoto { try await item.loadTransferable(type: Data.self) }
        }
    }

    private var photoButtonLabel: some View {
        Label("Choose a photo", systemImage: "photo.on.rectangle")
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 48)
    }

    private var labelSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ingredients")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            TextEditor(text: $model.labelText)
                .focused($focused, equals: .label)
                .frame(minHeight: 140)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topLeading) {
                    if model.labelText.isEmpty {
                        Text("Paste the ingredient list here")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 16)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Ingredients")
                .accessibilityHint("Paste or type the ingredient list")
                .accessibilityIdentifier("scan.labelText")
            HStack {
                Button {
                    if let text = UIPasteboard.general.string { model.labelText = text }
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                        .frame(minHeight: 48)
                }
                .accessibilityIdentifier("scan.paste")
                Spacer()
                if !model.labelText.isEmpty {
                    Button(role: .destructive) {
                        model.labelText = ""
                    } label: {
                        Label("Clear", systemImage: "xmark.circle")
                            .frame(minHeight: 48)
                    }
                    .accessibilityIdentifier("scan.clear")
                }
            }
        }
    }

    private var avoidingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("I'm avoiding...")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            TextField("vegan, peanuts, low sugar", text: $model.avoidingText, axis: .vertical)
                .focused($focused, equals: .avoiding)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(12)
                .frame(minHeight: 48)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("I'm avoiding")
                .accessibilityHint("Optional. Separate with commas.")
                .accessibilityIdentifier("scan.avoiding")
            Text("Optional. Separate with commas.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    private func errorBanner(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("scan.error")
    }

    @ViewBuilder
    private var analyzeButton: some View {
        if model.isReadingPhoto {
            HStack(spacing: 12) {
                ProgressView()
                Text("Reading the photo...")
                Spacer()
                Button("Stop") { model.cancel() }
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("scan.stop")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("scan.readingPhoto")
        } else if model.isLoading {
            HStack(spacing: 12) {
                ProgressView()
                Text("Reading the label...")
                Spacer()
                Button("Stop") { model.cancel() }
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("scan.stop")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("scan.loading")
        } else {
            Button {
                focused = nil
                model.analyze()
            } label: {
                Text("Explain it")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canAnalyze)
            .accessibilityIdentifier("scan.analyze")
        }
    }
}
