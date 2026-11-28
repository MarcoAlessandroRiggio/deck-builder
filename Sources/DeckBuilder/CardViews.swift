import DeckCore
import ImageIO
import SwiftUI

extension Element {
    var symbol: String {
        switch self {
        case .air: "wind"
        case .earth: "mountain.2.fill"
        case .fire: "flame.fill"
        case .water: "drop.fill"
        }
    }

    var color: Color {
        switch self {
        case .air: .indigo
        case .earth: .brown
        case .fire: .orange
        case .water: .blue
        }
    }
}

/// Soglie elementali di una carta, un simbolo per punto.
struct Thresholds: View {
    let card: Card

    var body: some View {
        HStack(spacing: 1) {
            ForEach(Element.allCases) { element in
                ForEach(0..<card.threshold(element), id: \.self) { _ in
                    Image(systemName: element.symbol).foregroundStyle(element.color)
                }
            }
        }
        .font(.caption2)
        .accessibilityElement()
        .accessibilityLabel(Element.allCases.filter { card.threshold($0) > 0 }
            .map { "\($0.label) \(card.threshold($0))" }.joined(separator: ", "))
    }
}

struct CardRow: View {
    let card: Card
    let name: String

    var body: some View {
        HStack(spacing: 6) {
            Text(card.cost.map(String.init) ?? "–")
                .font(.caption.monospacedDigit())
                .frame(width: 18, height: 18)
                .background(.quaternary, in: .circle)
                .accessibilityLabel(card.cost.map { "Costo \($0)" } ?? "Senza costo")
            Text(name).lineLimit(1)
            Thresholds(card: card)
        }
    }
}

@MainActor
enum Thumbnails {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 300
        return cache
    }()

    /// Le immagini originali sono grandi: si decodifica solo alla misura che serve.
    static func image(at url: URL, maxPixels: Int, landscape: Bool) async -> NSImage? {
        let key = "\(url.path)#\(maxPixels)#\(landscape)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let cgImage = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            ] as CFDictionary)
            // I siti sono carte orizzontali, ma il Drive le fornisce in verticale.
            if landscape, let thumbnail, thumbnail.height > thumbnail.width {
                return rotatedClockwise(thumbnail) ?? thumbnail
            }
            return thumbnail
        }.value
        guard let cgImage else { return nil }
        let image = NSImage(cgImage: cgImage, size: .zero)
        cache.setObject(image, forKey: key)
        return image
    }

    nonisolated private static func rotatedClockwise(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(
            data: nil, width: image.height, height: image.width, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(image.width))
        context.rotate(by: -.pi / 2)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()
    }
}

struct CardImage: View {
    let card: Card
    var maxPixels = 760
    @Environment(AppModel.self) private var model
    @State private var image: NSImage?

    var body: some View {
        let url = model.images.url(for: card)
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                // Senza immagine si mostra il testo della carta.
                VStack(alignment: .leading, spacing: 6) {
                    Text(card.name).font(.headline)
                    Text(card.typeline).font(.caption).foregroundStyle(.secondary)
                    Text(card.engine.rules ?? "").font(.caption)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .aspectRatio(0.716, contentMode: .fit)
                .background(.quaternary)
            }
        }
        .clipShape(.rect(cornerRadius: 10))
        .accessibilityLabel(card.name)
        .task(id: url) {
            image = nil
            if let url {
                image = await Thumbnails.image(at: url, maxPixels: maxPixels, landscape: card.engine.type == "Site")
            }
        }
        .id(card.slug)
    }
}
