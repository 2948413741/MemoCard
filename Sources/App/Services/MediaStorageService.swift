import Foundation
import UIKit
import OSLog

/// Manages on-device image files and PencilKit rendered thumbnails with safe downscaling for widgets and AI OCR.
final class MediaStorageService: @unchecked Sendable {
    static let shared = MediaStorageService()

    private let logger = Logger(subsystem: "com.memocard.app", category: "MediaStorage")
    private let fileManager = FileManager.default

    private init() {}

    var mediaDirectoryURL: URL {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let dir = support.appendingPathComponent("MemoCardMedia", isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    func fileURL(for filename: String) -> URL {
        mediaDirectoryURL.appendingPathComponent(filename)
    }

    /// Saves a UIImage at high quality (max dimension 2400px) and returns its generated filename.
    @discardableResult
    func saveImage(_ image: UIImage, preferredName: String? = nil) throws -> String {
        let resized = downscale(image: image, maxDimension: 2400)
        guard let data = resized.jpegData(compressionQuality: 0.94) else {
            throw NSError(domain: "MediaStorage", code: 1, userInfo: [NSLocalizedDescriptionKey: "图片编码失败"])
        }
        let filename = preferredName ?? "img_\(UUID().uuidString).jpg"
        let url = fileURL(for: filename)
        try data.write(to: url, options: [.atomic])
        return filename
    }

    /// Saves raw image data (e.g. from backup restore) under an explicit filename.
    func saveRawData(_ data: Data, filename: String) throws {
        let url = fileURL(for: filename)
        try data.write(to: url, options: [.atomic])
    }

    /// Saves a PencilKit rendered snapshot PNG for fast grid/widget rendering and OCR.
    @discardableResult
    func saveHandwritingThumbnail(_ image: UIImage, cardID: UUID) throws -> String {
        let filename = "handwriting_\(cardID.uuidString).png"
        let resized = downscale(image: image, maxDimension: 1800)
        guard let data = resized.pngData() else {
            throw NSError(domain: "MediaStorage", code: 2, userInfo: [NSLocalizedDescriptionKey: "手写缩略图编码失败"])
        }
        try data.write(to: fileURL(for: filename), options: [.atomic])
        return filename
    }

    func loadImage(filename: String) -> UIImage? {
        let url = fileURL(for: filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func loadData(filename: String) -> Data? {
        try? Data(contentsOf: fileURL(for: filename))
    }

    func deleteFile(filename: String) {
        let url = fileURL(for: filename)
        try? fileManager.removeItem(at: url)
    }

    /// Generates a crisp 1600px Retina lossless PNG (or high-quality JPEG fallback if huge) inside
    /// WidgetThumbnails so dense Chinese study notes render as sharply as the native Photos widget.
    func writeWidgetThumbnail(from sourceFilename: String, cardID: UUID) -> String? {
        guard let image = loadImage(filename: sourceFilename) else { return nil }
        let thumb = downscale(image: image, maxDimension: 1600)

        let data: Data
        let ext: String
        if let png = thumb.pngData(), png.count <= 2_500_000 {
            data = png
            ext = "png"
        } else if let jpeg = thumb.jpegData(compressionQuality: 0.94) {
            data = jpeg
            ext = "jpg"
        } else {
            return nil
        }

        let targetName = "wthumb_\(cardID.uuidString).\(ext)"
        let targetURL = SharedStorage.shared.widgetThumbnailURL(filename: targetName)
        do {
            try data.write(to: targetURL, options: [.atomic])
            return targetName
        } catch {
            logger.error("Failed to write widget thumbnail: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Produces JPEG data downscaled to <=1500px suitable for Vision OCR API calls.
    func ocrImageData(filename: String) -> Data? {
        guard let image = loadImage(filename: filename) else { return nil }
        let scaled = downscale(image: image, maxDimension: 1500)
        return scaled.jpegData(compressionQuality: 0.82)
    }

    func downscale(image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxDimension, longest > 0 else { return image }
        let scale = maxDimension / longest
        let newSize = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}
