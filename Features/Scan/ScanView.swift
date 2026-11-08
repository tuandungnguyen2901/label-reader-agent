import PhotosUI
import SwiftUI

/// Camera first: scan the label (one or more photos), or choose photos, or paste the text. Add what you're
/// avoiding, and get the explanation. Photos stay on the phone; only the text read from them is sent.
struct ScanView: View {
    @Bindable var model: ScanViewModel
    @FocusState private var focused: Field?
    @State private var photoItems: [PhotosPickerItem] = []
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private enum Field: Hashable { case label, avoiding }

    /// Most photos picked at once for one label.
    static let maxPhotos = 6

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                captureSection
                statusSection
                if !model.pages.isEmpty {
                    ScanPhotoTray(pages: model.pages, isBusy: isBusy) { model.removePage($0) }
                }
                textSection
                AvoidChipsSection(model: model, focused: $focused, field: Field.avoiding)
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
            CameraScanSheet { images in
                focused = nil
                model.readCapturedImages(images)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: model.scanSuccessCount)
        .onAppear { model.reloadAvoiding() }
        .navigationDestination(isPresented: resultPresented) {
            if let analysis = model.analysis {
                ResultView(analysis: analysis, avoiding: model.avoiding, compareExplainer: model.explainer,
                           purchaseName: SavedScan.defaultName(
                               for: analysis, labelText: model.resultLabelText ?? "", frontName: model.frontPhotoName),
                           productName: model.resultTitle,
                           scannedText: model.resultLabelText,
                           frontPhoto: FrontPhotoNaming(
                               isReading: model.isReadingName,
                               notice: model.nameNotice,
                               onImage: { model.readFrontImage($0) },
                               onTypedName: { model.applyName($0) }
                           ))
            }
        }
    }

    private var isBusy: Bool { model.isReadingPhoto || model.isLoading }

    private var resultPresented: Binding<Bool> {
        Binding(
            get: { model.analysis != nil },
            set: { if !$0 { model.dismissResult() } }
        )
    }

    /// Side by side normally; stacked at accessibility text sizes.
    private var adaptiveStack: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
    }

    // MARK: - Capture

    private var captureSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            cameraButton
            if let notice = model.cameraNotice {
                cameraNoticeView(notice)
            }
            EqualRowOrStack(spacing: 12) {
                photoButton
                if !model.showsTextEditor {
                    showTextButton
                }
            }
            Label("Photos stay on your phone. Only the text is sent.", systemImage: "lock")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var cameraButton: some View {
        Button {
            focused = nil
            model.startCameraScan()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: "camera.viewfinder")
                    .font(.largeTitle)
                    .accessibilityHidden(true)
                Text("Scan with camera")
                    .font(.title3.weight(.semibold))
                if !dynamicTypeSize.isAccessibilitySize {
                    Text("Add more photos if the label wraps around")
                        .font(.footnote)
                        .opacity(0.9)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: dynamicTypeSize.isAccessibilitySize ? 64 : 120)
            .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .tint(Color("AccentFill"))
        .disabled(isBusy)
        .accessibilityLabel("Scan with camera")
        .accessibilityHint("Point the camera at the ingredients. You can take more than one photo. Photos stay on your phone.")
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
                model.readPhotos(SamplePhoto.photos().map { data in { data } })
            } label: {
                photoButtonLabel
            }
            .buttonStyle(.bordered)
            .disabled(isBusy)
            .accessibilityIdentifier("scan.photo")
        } else {
            photoPicker
        }
        #else
        photoPicker
        #endif
    }

    private var photoPicker: some View {
        PhotosPicker(
            selection: $photoItems, maxSelectionCount: Self.maxPhotos, selectionBehavior: .ordered,
            matching: .images, photoLibrary: .shared()
        ) {
            photoButtonLabel
        }
        .buttonStyle(.bordered)
        .disabled(isBusy)
        .accessibilityHint("Pick one or more photos of the label. They're read on your phone.")
        .accessibilityIdentifier("scan.photo")
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            focused = nil
            photoItems = []
            model.readPhotos(items.map { item in { try await item.loadTransferable(type: Data.self) } })
        }
    }

    private var photoButtonLabel: some View {
        Label("Choose photos", systemImage: "photo.on.rectangle")
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 48)
    }

    private var showTextButton: some View {
        Button {
            model.showsTextEditor = true
            focused = .label
        } label: {
            Label("Paste text", systemImage: "doc.on.clipboard")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.bordered)
        .disabled(isBusy)
        .accessibilityHint("Opens a box to paste or type the ingredient list.")
        .accessibilityIdentifier("scan.showText")
    }

    // MARK: - Status

    @ViewBuilder
    private var statusSection: some View {
        if model.isReadingPhoto {
            ProgressRow(text: readingText, stopID: "scan.stop") { model.cancel() }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("scan.readingPhoto")
        } else if model.isLoading {
            ProgressRow(text: "Explaining...", stopID: "scan.stop") { model.cancel() }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("scan.loading")
        }
        if let notice = model.reviewNotice, !isBusy {
            Label(notice, systemImage: "text.magnifyingglass")
                .font(.callout)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("scan.review")
        }
        if let message = model.errorMessage {
            errorBanner(message)
        }
    }

    private var readingText: String {
        if let progress = model.readingProgress, progress.total > 1 {
            return "Reading label (\(progress.current) of \(progress.total))..."
        }
        return "Reading label..."
    }

    private func errorBanner(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
            .accessibilityIdentifier("scan.error")
    }

    // MARK: - Text

    @ViewBuilder
    private var textSection: some View {
        if model.showsTextEditor {
            labelSection
            if !isBusy { analyzeButton }
        } else if !model.labelText.trimmed.isEmpty && !isBusy {
            // Text from the last photos, folded: explain again, or fix it.
            VStack(alignment: .leading, spacing: 8) {
                Text(model.labelText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .accessibilityLabel("Text read: \(model.labelText)")
                adaptiveStack {
                    analyzeButton
                    fixTextButton
                }
            }
        }
    }

    private var fixTextButton: some View {
        Button {
            model.openTextEditor()
            focused = .label
        } label: {
            Label("Fix text", systemImage: "pencil")
                .frame(minWidth: 48, minHeight: 48)
        }
        .buttonStyle(.bordered)
        .accessibilityHint("Opens the text read from the photo so you can fix it.")
        .accessibilityIdentifier("scan.fixText")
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

    private var analyzeButton: some View {
        Button {
            focused = nil
            model.analyze()
        } label: {
            Text("Explain it")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color("AccentFill"))
        .disabled(!model.canAnalyze)
        .accessibilityIdentifier("scan.analyze")
    }
}
