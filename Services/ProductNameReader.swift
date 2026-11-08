import Foundation
import ImageIO
import UIKit
import Vision

/// One line of text read from a photo, with its size so the biggest print can be found.
struct SizedTextLine: Equatable, Sendable {
    var text: String
    /// Height of the line as a fraction of the photo height (0...1).
    var height: Double
    /// Top edge as a fraction from the top of the photo (0 = top).
    var top: Double
}

/// Reads the product name from a photo of the front of the package, on device.
protocol ProductNameReader: Sendable {
    /// The product name, or nil if no name-like text was found.
    func readName(from image: UIImage) async throws -> String?
}

/// Picks the product name from the front of a package: the biggest print, top to bottom.
enum ProductNamePicker {
    static let maxLength = 40

    static func pick(_ lines: [SizedTextLine]) -> String? {
        let candidates = lines
            .map { SizedTextLine(text: clean($0.text), height: $0.height, top: $0.top) }
            .filter { isNameLike($0.text) }
        guard let biggest = candidates.map(\.height).max(), biggest > 0 else { return nil }
        // Brand and product name are usually the largest print; keep lines close to the biggest size.
        let big = candidates
            .filter { $0.height >= biggest * 0.7 }
            .sorted { $0.top < $1.top }
        var name = ""
        for line in big.prefix(3) {
            let next = name.isEmpty ? line.text : name + " " + line.text
            if next.count > maxLength { break }
            name = next
        }
        if name.isEmpty, let first = big.first { name = String(first.text.prefix(maxLength)).trimmed }
        guard !name.isEmpty else { return nil }
        return looksShouted(name) ? name.capitalized : name
    }

    /// Drops trademark marks and stray punctuation.
    static func clean(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "[®™©]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
    }

    private static let noise = try! NSRegularExpression(
        pattern: #"(\bnet\s*wt\b|\bnet\b|\bfl\.?\s*oz\b|\b\d+(\.\d+)?\s*(g|kg|mg|ml|l|lb|lbs|oz|ct|pack)\b|\bcalories\b|\bkcal\b|\bper serving\b|\bserving size\b|\bnutrition facts\b|\bingredients\b|\bnew\b\s*$|^\s*new\s*$|\bbest by\b|\bexp\b)"#,
        options: [.caseInsensitive]
    )

    static func isNameLike(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        guard letters >= 2 else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return noise.firstMatch(in: text, range: range) == nil
    }

    /// ALL CAPS packaging text reads better as Title Case.
    private static func looksShouted(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter)
        return letters.count >= 3 && letters == letters.uppercased()
    }
}

/// Vision text recognition with line sizes, then `ProductNamePicker`.
struct VisionProductNameReader: ProductNameReader {
    func readName(from image: UIImage) async throws -> String? {
        guard let cgImage = image.cgImage else { throw OCRError.unreadableImage }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        let lines: [SizedTextLine] = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation)
                do {
                    try handler.perform([request])
                    let lines = (request.results ?? []).compactMap { obs -> SizedTextLine? in
                        guard let text = obs.topCandidates(1).first?.string else { return nil }
                        // Vision boxes are normalized with the origin at the bottom left.
                        return SizedTextLine(text: text, height: obs.boundingBox.height, top: 1 - obs.boundingBox.maxY)
                    }
                    continuation.resume(returning: lines)
                } catch {
                    continuation.resume(throwing: OCRError.failed)
                }
            }
        }
        return ProductNamePicker.pick(lines)
    }
}

/// Returns a fixed name. For tests.
struct StubProductNameReader: ProductNameReader {
    var name: String?
    func readName(from image: UIImage) async throws -> String? { name }
}
