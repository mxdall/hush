import Foundation
import UIKit
import UniformTypeIdentifiers

enum MediaPrep {
    /// The web squeezes photos to 1600px on the long side before upload; do the
    /// same so a camera-roll photo does not go up at four megabytes.
    static func compress(_ data: Data, maxSide: CGFloat = 1600) -> (Data, String) {
        guard let image = UIImage(data: data) else { return (data, "image/jpeg") }
        let long = max(image.size.width, image.size.height)
        var scaled = image
        if long > maxSide, long > 0 {
            let ratio = maxSide / long
            let target = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            scaled = UIGraphicsImageRenderer(size: target, format: format).image { _ in
                image.draw(in: CGRect(origin: .zero, size: target))
            }
        }
        return (scaled.jpegData(compressionQuality: 0.82) ?? data, "image/jpeg")
    }

    static func read(_ url: URL) -> (Data, String, String)? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        return (data, mime, url.lastPathComponent)
    }
}
