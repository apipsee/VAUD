import UIKit
import AVFoundation
import ImageIO

/// Generates and caches a poster frame for each recorded take (video frame or downsampled photo).
enum ThumbnailLoader {
    private static let cache = NSCache<NSURL, UIImage>()

    static func cached(_ url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif"]

    static func load(url: URL) async -> UIImage? {
        if let cached = cached(url) { return cached }
        if imageExtensions.contains(url.pathExtension.lowercased()) {
            let image = downsampled(url: url, maxPixel: 720)
            if let image { cache.setObject(image, forKey: url as NSURL) }
            return image
        }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 360, height: 640)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.3, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.3, preferredTimescale: 600)
        do {
            let frame = try await generator.image(at: CMTime(seconds: 0.1, preferredTimescale: 600))
            let image = UIImage(cgImage: frame.image)
            cache.setObject(image, forKey: url as NSURL)
            return image
        } catch {
            return nil
        }
    }

    /// Decodes a photo straight to thumbnail size with ImageIO (avoids a full 12 MP decode).
    static func downsampled(url: URL, maxPixel: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
