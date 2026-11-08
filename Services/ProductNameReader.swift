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
    /// Vision's confidence in the text (0...1). 1 when unknown.
    var confidence: Double = 1
    /// Vision's other readings of the same line, best first. Used when the top one is OCR debris.
    var alternatives: [String] = []
}

/// Reads the product name from a photo of the front of the package, on device.
protocol ProductNameReader: Sendable {
    /// The product name, or nil if no name-like text was found.
    func readName(from image: UIImage) async throws -> String?
}

/// Picks the product name from the front of a package: the biggest print, top to bottom.
///
/// Lines that are OCR debris ("1 L8 25 02)5/)g", "Dorit&s"), weights, volumes or nutrition text are dropped;
/// when Vision offers another reading of a line, the first clean one is used. Trailing package words
/// ("Naturally Flavored", "New") are dropped. Nothing is spell-fixed on device.
enum ProductNamePicker {
    static let maxLength = ProductTitle.maxLength
    /// Lines Vision is less sure of than this are skipped, unless nothing better is left.
    static let minConfidence = 0.5

    static func pick(_ lines: [SizedTextLine]) -> String? {
        let readable = lines.compactMap { line -> SizedTextLine? in
            guard let text = ([line.text] + line.alternatives).lazy.map(clean).first(where: isNameLike) else { return nil }
            var copy = line
            copy.text = text
            return copy
        }
        let confident = readable.filter { $0.confidence >= minConfidence }
        let candidates = confident.isEmpty ? readable : confident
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
        if name.isEmpty, let first = big.first { name = ProductTitle.fit(first.text, maxLength: maxLength) }
        name = ProductTitle.trimTrailingNoise(name)
        guard !name.isEmpty, ProductTitle.isNameLike(name) else { return nil }
        return looksShouted(name) ? ProductTitle.titleCased(name) : name
    }

    /// Drops trademark marks, stray punctuation and trailing package words ("Naturally Flavored").
    static func clean(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "[®™©]", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        s = s.trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
        return ProductTitle.trimTrailingNoise(s)
    }

    private static let noise = try! NSRegularExpression(
        pattern: #"(\bnet\s*wt\b|\bnet\b|\bfl\.?\s*oz\b|\b\d+(\.\d+)?\s*(g|kg|mg|ml|l|lb|lbs|oz|ct|pack)\b|\bcalories\b|\bkcal\b|\bper serving\b|\bserving size\b|\bnutrition facts\b|\bingredients\b|\bnew\b\s*$|^\s*new\s*$|\bbest by\b|\bexp\b)"#,
        options: [.caseInsensitive]
    )

    static func isNameLike(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        guard letters >= 2 else { return false }
        let range = NSRange(text.startIndex..., in: text)
        guard noise.firstMatch(in: text, range: range) == nil else { return false }
        // Mixed digits and odd symbols are OCR debris or a weight ("1 L8 25 02)5/)g", "Dorit&s").
        return ProductTitle.isNameLike(text)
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
                        let candidates = obs.topCandidates(3)
                        guard let best = candidates.first else { return nil }
                        // Vision boxes are normalized with the origin at the bottom left.
                        return SizedTextLine(
                            text: best.string,
                            height: obs.boundingBox.height,
                            top: 1 - obs.boundingBox.maxY,
                            confidence: Double(best.confidence),
                            alternatives: candidates.dropFirst().map(\.string)
                        )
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
