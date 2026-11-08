#if DEBUG
import UIKit

/// A rendered photo of a label for UI tests and simulator checks (`-UITestSamplePhoto`).
/// The simulator has no camera and an empty photo library, so this stands in for a picked photo.
/// It still goes through real on-device Vision OCR.
enum SamplePhoto {
    static let launchArgument = "-UITestSamplePhoto"

    /// Two overlapping photos of one label instead of one (`-UITestSamplePhotos`), for the multi-photo path.
    static let multiLaunchArgument = "-UITestSamplePhotos"

    static var isEnabled: Bool { isMultiEnabled || ProcessInfo.processInfo.arguments.contains(launchArgument) }
    static var isMultiEnabled: Bool { ProcessInfo.processInfo.arguments.contains(multiLaunchArgument) }

    /// A label that wraps around the package: the second photo repeats the last line of the first.
    static let pages = [
        ["INGREDIENTS: WHOLE GRAIN OATS,", "SUGAR, SALT,"],
        ["SUGAR, SALT,", "NATURAL FLAVOR, PEANUTS.", "CONTAINS: PEANUTS."],
    ]

    /// The sample photo(s) for the current launch arguments.
    static func photos() -> [Data?] {
        isMultiEnabled ? pages.map { pngData(lines: $0) } : [pngData()]
    }

    static let lines = [
        "INGREDIENTS: WHOLE GRAIN OATS,",
        "SUGAR, SALT, NATURAL FLAVOR.",
        "CONTAINS: WHEAT.",
        "Nutrition Facts",
    ]

    static func pngData() -> Data? { pngData(lines: lines) }

    static func pngData(lines: [String]) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let size = CGSize(width: 900, height: 80 + 70 * lines.count)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 44, weight: .semibold), .foregroundColor: UIColor.black,
            ]
            for (i, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 30, y: 40 + 70 * i), withAttributes: attrs)
            }
        }
        return image.pngData()
    }
}
#endif
