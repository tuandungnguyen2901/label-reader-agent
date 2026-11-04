import PhotosUI
import SwiftUI

/// Scan, pick, or paste the second product. Same steps as the Scan tab, uses the same avoid list.
struct CompareSecondInput: View {
    @Bindable var scan: ScanViewModel
    let first: LabelAnalysis
    /// When set, the other product can also be picked from My Shelf. The id is left out of the list.
    var shelfPick: ShelfPick? = nil
    @FocusState private var editorFocused: Bool
    @State private var photoItem: PhotosPickerItem?
    @State private var isPickingFromShelf = false

    /// Picking the other product from My Shelf.
    struct ShelfPick {
        var excludingID: UUID?
        var avoiding: [String]
        var onPick: (SavedScan) -> Void
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Compare with another product")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("First: \(first.headline)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            cameraButton
            if let notice = scan.cameraNotice {
                Label(notice, systemImage: "info.circle")
                    .font(.callout)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("compare.second.cameraNotice")
            }
            photoButton
            shelfButton
            editor
            if let message = scan.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityIdentifier("compare.second.error")
            }
            analyzeButton
        }
        .sheet(isPresented: $isPickingFromShelf) {
            if let shelfPick {
                CompareShelfPicker(excludingID: shelfPick.excludingID, avoiding: shelfPick.avoiding, onPick: shelfPick.onPick)
            }
        }
        .fullScreenCover(isPresented: $scan.isShowingCamera) {
            CameraScanSheet { image in
                editorFocused = false
                scan.readCapturedImage(image)
            }
        }
    }

    private var busy: Bool { scan.isReadingPhoto || scan.isLoading }

    private var cameraButton: some View {
        Button {
            editorFocused = false
            scan.startCameraScan()
        } label: {
            Label("Scan with camera", systemImage: "camera.viewfinder")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
        .disabled(busy)
        .accessibilityHint("Point the camera at the second product's ingredients.")
        .accessibilityIdentifier("compare.second.camera")
    }

    @ViewBuilder
    private var photoButton: some View {
        #if DEBUG
        if SamplePhoto.isEnabled {
            Button {
                editorFocused = false
                scan.readPhoto { SamplePhoto.pngData() }
            } label: {
                photoLabel
            }
            .buttonStyle(.bordered)
            .disabled(busy)
            .accessibilityIdentifier("compare.second.photo")
        } else {
            photoPicker
        }
        #else
        photoPicker
        #endif
    }

    private var photoPicker: some View {
        PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
            photoLabel
        }
        .buttonStyle(.bordered)
        .disabled(busy)
        .accessibilityHint("Reads the ingredients from a photo. The photo stays on your phone.")
        .accessibilityIdentifier("compare.second.photo")
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            editorFocused = false
            photoItem = nil
            scan.readPhoto { try await item.loadTransferable(type: Data.self) }
        }
    }

    @ViewBuilder
    private var shelfButton: some View {
        if shelfPick != nil {
            Button {
                editorFocused = false
                isPickingFromShelf = true
            } label: {
                Label("Pick from My Shelf", systemImage: "books.vertical")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.bordered)
            .disabled(busy)
            .accessibilityHint("Uses a product you saved before. No new scan needed.")
            .accessibilityIdentifier("compare.second.shelf")
        }
    }

    private var photoLabel: some View {
        Label("Choose a photo", systemImage: "photo.on.rectangle")
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 48)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Second product's ingredients")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            TextEditor(text: $scan.labelText)
                .focused($editorFocused)
                .frame(minHeight: 120)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topLeading) {
                    if scan.labelText.isEmpty {
                        Text("Paste the ingredient list here")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 16)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Second product's ingredients")
                .accessibilityHint("Paste or type the ingredient list")
                .accessibilityIdentifier("compare.second.labelText")
            Button {
                if let text = UIPasteboard.general.string { scan.labelText = text }
            } label: {
                Label("Paste", systemImage: "doc.on.clipboard")
                    .frame(minHeight: 48)
            }
            .accessibilityIdentifier("compare.second.paste")
        }
    }

    @ViewBuilder
    private var analyzeButton: some View {
        if busy {
            HStack(spacing: 12) {
                ProgressView()
                Text(scan.isReadingPhoto ? "Reading the photo..." : "Reading the label...")
                Spacer()
                Button("Stop") { scan.cancel() }
                    .frame(minHeight: 48)
                    .accessibilityIdentifier("compare.second.stop")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("compare.second.loading")
        } else {
            Button {
                editorFocused = false
                scan.analyze()
            } label: {
                Text("Compare")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!scan.canAnalyze)
            .accessibilityIdentifier("compare.second.analyze")
        }
    }
}
