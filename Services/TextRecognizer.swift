import Foundation
import ImageIO
import UIKit
import Vision

/// Reads text lines from an image on device. Photos never leave the phone; only the text is used.
protocol TextRecognizer: Sendable {
    /// Recognized lines in reading order.
    func recognizeLines(in image: CGImage, orientation: CGImagePropertyOrientation) async throws -> [String]
}

enum OCRError: Error, Equatable, LocalizedError {
    /// The image couldn't be read.
    case unreadableImage
    /// No usable ingredient text was found.
    case noText
    /// Only a Nutrition Facts panel was found, no ingredient list. Carries the panel's text so it can be kept.
    case nutritionOnly(nutritionText: String)
    /// Vision failed.
    case failed

    var errorDescription: String? {
        switch self {
        case .unreadableImage: "We couldn't open that photo. Try another one."
        case .noText: "We couldn't find any ingredients. Try a closer, sharper photo, or paste the text."
        case .nutritionOnly: "This looks like the Nutrition Facts panel. Take a photo of the ingredient list too."
        case .failed: "We couldn't read that photo. Try again or paste the text."
        }
    }
}

extension TextRecognizer {
    /// Reads a photo and returns cleaned label text. Throws `.nutritionOnly` if only a Nutrition Facts panel
    /// was read, and `.noText` if nothing usable came out.
    func readLabel(from image: UIImage) async throws -> CleanedLabel {
        guard let cgImage = image.cgImage else { throw OCRError.unreadableImage }
        let lines = try await recognizeLines(in: cgImage, orientation: CGImagePropertyOrientation(image.imageOrientation))
        let cleaned = OCRTextCleaner.clean(lines: lines)
        if cleaned.isNutritionOnly { throw OCRError.nutritionOnly(nutritionText: cleaned.nutritionText) }
        guard !cleaned.isEmpty else { throw OCRError.noText }
        return cleaned
    }
}

/// `VNRecognizeTextRequest` in accurate mode with language correction.
struct VisionTextRecognizer: TextRecognizer {
    var languages: [String] = ["en-US"]

    func recognizeLines(in image: CGImage, orientation: CGImagePropertyOrientation) async throws -> [String] {
        let languages = languages
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.recognitionLanguages = languages
                let handler = VNImageRequestHandler(cgImage: image, orientation: orientation)
                do {
                    try handler.perform([request])
                    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                    continuation.resume(returning: lines)
                } catch {
                    continuation.resume(throwing: OCRError.failed)
                }
            }
        }
    }
}

/// Returns fixed lines. For tests and UI tests (no Vision, no images needed).
struct StubTextRecognizer: TextRecognizer {
    var lines: [String]
    var error: OCRError?

    func recognizeLines(in image: CGImage, orientation: CGImagePropertyOrientation) async throws -> [String] {
        if let error { throw error }
        return lines
    }
}

extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
