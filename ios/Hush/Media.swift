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

    /// The web's avatarSquare(), rule for rule: the picture is stored already
    /// square and framed the way the disc will show it, taken from the upper
    /// part of a tall photo where a face usually is, so the disc has nothing
    /// left to crop. Side is the shorter edge, the top offset is 12% of the
    /// slack, the width is centred, and the result is 512 square at the web's
    /// 0.9 quality. Without this a 288 by 512 portrait reaches the disc as a
    /// tall picture and the disc shows its middle third.
    static func avatarSquare(_ data: Data, size: CGFloat = 512, bias: CGFloat = 0.12) -> (Data, String) {
        guard let image = UIImage(data: data) else { return (data, "image/jpeg") }
        let px = image.scale
        let width = image.size.width * px
        let height = image.size.height * px
        guard width > 0, height > 0 else { return (data, "image/jpeg") }
        let side = min(width, height)
        let top = max(0, ((height - side) * bias).rounded())
        let left = ((width - side) / 2).rounded()
        let scale = size / side
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let square = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { _ in
            image.draw(in: CGRect(x: -left * scale, y: -top * scale,
                                  width: width * scale, height: height * scale))
        }
        return (square.jpegData(compressionQuality: 0.9) ?? data, "image/jpeg")
    }

    static func read(_ url: URL) -> (Data, String, String)? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        return (data, mime, url.lastPathComponent)
    }
}
