import SwiftUI
import UIKit
import VisionKit

/// Whether live camera scanning can be used on this device right now.
enum CameraScanStatus: Equatable, Sendable {
    /// DataScanner is supported and the camera is allowed.
    case available
    /// No supported camera (simulator, older devices). Photo pick + Vision OCR still works.
    case unsupported
    /// Supported, but the camera is off for this app (permission denied or restricted).
    case notAllowed

    /// Short notice for when the camera can't be used. Nil when it can.
    var notice: String? {
        switch self {
        case .available: nil
        case .unsupported: "Camera scan isn't available on this device. Choose a photo or paste the text."
        case .notAllowed: "Camera is off for Label Reader. Turn it on in Settings, or choose a photo."
        }
    }

    /// Checks `DataScannerViewController.isSupported && .isAvailable`.
    @MainActor
    static var current: CameraScanStatus {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITestCameraUnsupported") { return .unsupported }
        #endif
        guard DataScannerViewController.isSupported else { return .unsupported }
        return DataScannerViewController.isAvailable ? .available : .notAllowed
    }
}

/// Holds the live scanner so the Capture button can take a still photo from it.
@MainActor
final class CameraScannerController {
    fileprivate weak var scanner: DataScannerViewController?

    /// Takes a still photo from the live camera. The photo stays on the phone.
    func capture() async throws -> UIImage {
        guard let scanner else { throw OCRError.failed }
        return try await scanner.capturePhoto()
    }
}

/// Live camera with text highlighting (VisionKit DataScanner). Only shown when `CameraScanStatus.current == .available`.
struct DataScannerRepresentable: UIViewControllerRepresentable {
    let controller: CameraScannerController

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.text()],
            qualityLevel: .accurate,
            recognizesMultipleItems: true,
            isHighFrameRateTrackingEnabled: false,
            isPinchToZoomEnabled: true,
            isGuidanceEnabled: true,
            isHighlightingEnabled: true
        )
        controller.scanner = scanner
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: ()) {
        scanner.stopScanning()
    }
}

/// Full-screen camera: point at the ingredients, tap Capture. The still photo is read on device with Vision.
///
/// Single mode (Compare, Rescan): Capture closes the sheet and hands back the photo.
/// Multi mode (Scan): each Capture adds a shot to a strip of removable thumbnails; "Read" hands back all of them,
/// for a label that wraps around a package or has ingredients and Nutrition Facts on different sides.
struct CameraScanSheet: View {
    var title: String
    var hint: String
    private let onCapture: ((UIImage) -> Void)?
    private let onFinish: (([UIImage]) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var controller = CameraScannerController()
    @State private var isCapturing = false
    @State private var failed = false
    @State private var shots: [Shot] = []

    /// Most shots in one go. Enough for any package side; keeps memory small.
    static let maxShots = 6

    private struct Shot: Identifiable {
        let id = UUID()
        let image: UIImage
        let thumbnail: UIImage
    }

    /// One photo. Called with the captured photo; the sheet closes itself first.
    init(
        title: String = "Scan the ingredients",
        hint: String = "Point at the ingredient list, then tap Capture.",
        onCapture: @escaping (UIImage) -> Void
    ) {
        self.title = title
        self.hint = hint
        self.onCapture = onCapture
        self.onFinish = nil
    }

    /// Several photos in a row. Called with every kept shot, in order, when the user taps Read.
    init(
        title: String = "Scan the label",
        hint: String = "Point at the ingredient list, then tap Capture. Add more photos if the label wraps around.",
        onFinish: @escaping ([UIImage]) -> Void
    ) {
        self.title = title
        self.hint = hint
        self.onCapture = nil
        self.onFinish = onFinish
    }

    private var isMulti: Bool { onFinish != nil }

    var body: some View {
        NavigationStack {
            DataScannerRepresentable(controller: controller)
                .ignoresSafeArea()
                .accessibilityLabel("Camera view")
                .accessibilityHint(hint)
                .overlay { CaptureFrameOverlay() }
                .safeAreaInset(edge: .top) { glareTip }
                .safeAreaInset(edge: .bottom) { controls }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                            .frame(minHeight: 48)
                            .accessibilityIdentifier("camera.cancel")
                    }
                }
        }
        .sheetTextSize()
    }

    private var glareTip: some View {
        Label("Fill the frame with the label. Tilt to avoid glare.", systemImage: "sun.max")
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
            .padding(.top, 8)
            .accessibilityIdentifier("camera.tip")
    }

    private var controls: some View {
        VStack(spacing: 8) {
            if failed {
                Text("Couldn't take the photo. Try again.")
                    .font(.callout)
                    .padding(8)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
            if isMulti && !shots.isEmpty {
                shotStrip
            }
            if isMulti && !shots.isEmpty {
                let stack = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                stack {
                    captureButton(prominent: false)
                    finishButton
                }
            } else {
                captureButton(prominent: true)
            }
        }
        .padding()
    }

    private var shotStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                    PageThumbnail(image: shot.thumbnail, number: index + 1, total: shots.count) {
                        shots.removeAll { $0.id == shot.id }
                    }
                }
            }
            .padding(4)
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier("camera.shots")
    }

    @ViewBuilder
    private func captureButton(prominent: Bool) -> some View {
        let button = Button {
            Task { await capture() }
        } label: {
            Label(shots.isEmpty ? "Capture" : "Add photo",
                  systemImage: shots.isEmpty ? "camera.circle.fill" : "plus.viewfinder")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 56)
        }
        .disabled(isCapturing || shots.count >= Self.maxShots)
        .accessibilityHint(shots.isEmpty
            ? "Takes a photo of the label and reads it on your phone."
            : "Takes another photo, for a label that wraps around the package.")
        .accessibilityIdentifier("camera.capture")
        if prominent {
            button.buttonStyle(.borderedProminent).tint(Color("AccentFill"))
        } else {
            button.buttonStyle(.bordered).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var finishButton: some View {
        Button {
            let images = shots.map(\.image)
            dismiss()
            onFinish?(images)
        } label: {
            Label(shots.count == 1 ? "Read photo" : "Read \(shots.count) photos", systemImage: "text.viewfinder")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color("AccentFill"))
        .disabled(isCapturing || shots.isEmpty)
        .accessibilityHint("Reads the photos on your phone and explains the label.")
        .accessibilityIdentifier("camera.done")
    }

    private func capture() async {
        isCapturing = true
        defer { isCapturing = false }
        do {
            let image = try await controller.capture()
            failed = false
            if isMulti {
                shots.append(Shot(image: image, thumbnail: ScanPage.thumbnail(of: image)))
            } else {
                dismiss()
                onCapture?(image)
            }
        } catch {
            failed = true
        }
    }
}

/// A framing guide over the camera: soft dim outside a rounded frame with corner marks. Decorative only.
struct CaptureFrameOverlay: View {
    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width * 0.86
            let height = min(geo.size.height * 0.5, width * 1.1)
            let frame = CGRect(x: (geo.size.width - width) / 2, y: (geo.size.height - height) / 2 - 20,
                               width: width, height: height)
            ZStack {
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: geo.size))
                    path.addRoundedRect(in: frame, cornerSize: CGSize(width: 18, height: 18))
                }
                .fill(Color.black.opacity(0.28), style: FillStyle(eoFill: true))
                CornerMarks()
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .shadow(color: .black.opacity(0.4), radius: 2)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Four corner brackets.
private struct CornerMarks: Shape {
    func path(in rect: CGRect) -> Path {
        let arm = min(rect.width, rect.height) * 0.12
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + arm)); p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + arm, y: rect.minY))
        p.move(to: CGPoint(x: rect.maxX - arm, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + arm))
        p.move(to: CGPoint(x: rect.maxX, y: rect.maxY - arm)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - arm, y: rect.maxY))
        p.move(to: CGPoint(x: rect.minX + arm, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - arm))
        return p
    }
}
