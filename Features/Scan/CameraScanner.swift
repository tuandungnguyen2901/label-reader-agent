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
struct CameraScanSheet: View {
    /// Called with the captured photo. The sheet closes itself first.
    let onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var controller = CameraScannerController()
    @State private var isCapturing = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            DataScannerRepresentable(controller: controller)
                .ignoresSafeArea()
                .accessibilityLabel("Camera view")
                .accessibilityHint("Point at the ingredient list, then tap Capture.")
                .safeAreaInset(edge: .bottom) {
                    VStack(spacing: 8) {
                        if failed {
                            Text("Couldn't take the photo. Try again.")
                                .font(.callout)
                                .padding(8)
                                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        }
                        Button {
                            Task { await capture() }
                        } label: {
                            Label("Capture", systemImage: "camera.circle.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity, minHeight: 56)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color("AccentFill"))
                        .disabled(isCapturing)
                        .accessibilityHint("Takes a photo of the label and reads it on your phone.")
                        .accessibilityIdentifier("camera.capture")
                    }
                    .padding()
                }
                .navigationTitle("Scan the ingredients")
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

    private func capture() async {
        isCapturing = true
        defer { isCapturing = false }
        do {
            let image = try await controller.capture()
            dismiss()
            onCapture(image)
        } catch {
            failed = true
        }
    }
}
