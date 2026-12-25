import UIKit

extension UIImage {
    /// Returns an up-oriented copy of the image (EXIF rotation baked into pixels).
    func normalizedUp() -> UIImage {
        guard imageOrientation != .up, let cgImage else { return self }
        let size = CGSize(width: cgImage.width, height: cgImage.height)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            UIImage(cgImage: cgImage, scale: 1, orientation: imageOrientation)
                .draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// Center-crops the image to `ratio` (width / height) and returns an up-oriented copy.
    func cropped(toAspect ratio: CGFloat) -> UIImage {
        let up = normalizedUp()
        guard ratio > 0, let cg = up.cgImage else { return up }
        let width = CGFloat(cg.width)
        let height = CGFloat(cg.height)
        var cropWidth = width
        var cropHeight = width / ratio
        if cropHeight > height {
            cropHeight = height
            cropWidth = height * ratio
        }
        let rect = CGRect(x: (width - cropWidth) / 2,
                          y: (height - cropHeight) / 2,
                          width: cropWidth,
                          height: cropHeight).integral
        guard let cropped = cg.cropping(to: rect) else { return up }
        return UIImage(cgImage: cropped, scale: 1, orientation: .up)
    }
}
