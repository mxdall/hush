#if DEBUG
import SwiftUI
import UIKit

/// The avatar crop, before and after, drawn on its own.
///
/// The upload path is what decides whether a face survives the disc, and no
/// frame of a real account can show it: by the time any screen sees an avatar the
/// picture is already stored, so a good crop and a bad one look the same on a
/// row. This screen takes one tall test photo, pushes it through the old path
/// and the new one, and puts both results in a disc at the row's size and at the
/// profile's size, beside the bytes each path actually stored.
///
/// Debug builds only, by compile condition rather than by launch argument, and
/// `showing` is false on a real device: the same two locks as HarnessBadge, so a
/// shipped IPA cannot be made to show this screen.
///
/// Launched with -hushCropShot, and with -hushCropShotLight for the light theme.
struct HarnessCrop: View {
    static var showing: Bool {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("-hushCropShot")
        #else
        return false
        #endif
    }

    static var light: Bool {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.arguments.contains("-hushCropShotLight")
        #else
        return false
        #endif
    }

    private let before: UIImage?
    private let after: UIImage?

    init() {
        HushTheme.palette = Palette.named(HarnessCrop.light ? "daylight" : "void")
        let photo = HarnessCrop.testPhoto()
        /* the two paths, exactly as uploadAvatar has run them: the plain 512
           compress it used before, and MediaPrep.avatarSquare now */
        before = UIImage(data: MediaPrep.compress(photo, maxSide: 512).0)
        after = UIImage(data: MediaPrep.avatarSquare(photo).0)
    }

    /// A tall photo with a face in the upper part, which is the case the crop
    /// exists for: a bright band at the very top and one at the very bottom, so
    /// a crop is visible as a change of which bands are in the disc, and a face
    /// whose eyes and mouth tell the same story.
    private static func testPhoto() -> Data {
        let w: CGFloat = 300, h: CGFloat = 600
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { ctx in
            let cg = ctx.cgContext
            let colors = [
                UIColor(red: 0.06, green: 0.11, blue: 0.17, alpha: 1).cgColor,
                UIColor(red: 0.18, green: 0.43, blue: 0.56, alpha: 1).cgColor,
                UIColor(red: 0.91, green: 0.76, blue: 0.48, alpha: 1).cgColor
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: colors, locations: [0, 0.55, 1]) {
                cg.drawLinearGradient(gradient, start: .zero,
                                      end: CGPoint(x: 0, y: h), options: [])
            }

            /* the top edge and the bottom edge, both bright */
            UIColor.white.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: w, height: 16))
            UIColor(red: 0.2, green: 0.9, blue: 0.75, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: h - 16, width: w, height: 16))

            /* a face, centred, a fifth of the way down */
            let face = CGRect(x: w / 2 - 52, y: h * 0.22 - 52, width: 104, height: 104)
            UIColor(red: 0.96, green: 0.82, blue: 0.68, alpha: 1).setFill()
            cg.fillEllipse(in: face)
            UIColor(red: 0.08, green: 0.06, blue: 0.05, alpha: 1).setFill()
            cg.fillEllipse(in: CGRect(x: face.minX + 28, y: face.minY + 40, width: 12, height: 12))
            cg.fillEllipse(in: CGRect(x: face.maxX - 40, y: face.minY + 40, width: 12, height: 12))
            cg.fill(CGRect(x: face.midX - 16, y: face.maxY - 32, width: 32, height: 6))
        }
        return image.pngData() ?? Data()
    }

    private func sizeCaption(_ image: UIImage?) -> String {
        guard let image else { return "no image" }
        let px = image.scale
        return String(format: "%.0f × %.0f", image.size.width * px, image.size.height * px)
    }

    /// The picture as the disc draws it: scaled to fill, clipped to a circle.
    /// This is AvatarView's own picture branch, without the network.
    private func disc(_ image: UIImage?, _ size: CGFloat) -> some View {
        ZStack {
            Circle().fill(HushTheme.panel)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    /// The stored bytes, unclipped, so the shape of what went up is visible.
    private func stored(_ image: UIImage?) -> some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(height: 84)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(HushTheme.line, lineWidth: 1))
            } else {
                RoundedRectangle(cornerRadius: 6).stroke(HushTheme.line, lineWidth: 1)
                    .frame(width: 42, height: 84)
            }
        }
    }

    private func row(_ title: String, image: UIImage?, note: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(HushFont.reading(12, .medium))
                .foregroundColor(HushTheme.text)
            HStack(alignment: .center, spacing: 14) {
                stored(image)
                disc(image, 44)
                disc(image, 88)
                VStack(alignment: .leading, spacing: 4) {
                    Text(sizeCaption(image))
                        .font(HushFont.reading(11, .medium))
                        .foregroundColor(HushTheme.muted2)
                    Text(note)
                        .font(HushFont.reading(11))
                        .foregroundColor(HushTheme.muted2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("the avatar crop, before and after")
                .font(HushFont.reading(9, .medium))
                .tracking(2.16)
                .foregroundColor(HushTheme.muted2)
                .accessibilityIdentifier("cropScreen")

            Text("one 300 × 600 photo with a face a fifth of the way down, through both upload paths")
                .font(HushFont.reading(11))
                .foregroundColor(HushTheme.muted2)
                .fixedSize(horizontal: false, vertical: true)

            row("before: compress(maxSide: 512)", image: before,
                note: "stored tall, so the disc shows its middle third")
            row("after: avatarSquare()", image: after,
                note: "stored square, framed at upload")

            Spacer(minLength: 0)
        }
        .padding(HushTheme.padList)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(HushTheme.bg.ignoresSafeArea())
    }
}
#endif
