import DeckCore
import ImageIO
import SwiftUI

extension Element {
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
                    element.icon.foregroundStyle(element.color)
                }
            }
        }
        .font(.caption2)
        .accessibilityElement()
        .accessibilityLabel(Element.allCases.filter { card.threshold($0) > 0 }
            .map { "\($0.label) \(card.threshold($0))" }.joined(separator: ", "))
    }
}

/// Il costo di mana in un cerchio; un trattino per le carte senza costo.
struct CostBadge: View {
    let card: Card

    var body: some View {
        Text(card.cost.map(String.init) ?? "–")
            .font(.callout.monospacedDigit().weight(.semibold))
            .frame(width: 22, height: 22)
            .background(Color.primary.opacity(0.16), in: .circle)
            .accessibilityLabel(card.cost.map { "Costo \($0)" } ?? "Senza costo")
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

private struct PreviewOnHover: ViewModifier {
    let slug: String
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            // Tutta la riga reagisce, non solo il testo.
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .onHover { inside in
                // All'uscita resta l'ultima carta, così si può scorrere il testo nell'anteprima.
                if inside { model.hoverSlug = slug }
            }
    }
}

extension View {
    func previewOnHover(_ slug: String) -> some View { modifier(PreviewOnHover(slug: slug)) }
}

struct CardImage: View {
    let card: Card
    var maxPixels = 760
    @Environment(AppModel.self) private var model
    @AppStorage("remoteImages") private var downloads = true
    @State private var image: NSImage?

    /// Cosa serve a caricare l'immagine: se cambia, si ricarica.
    private struct Request: Hashable {
        var local: URL?
        var downloads: Bool
        var slug: String
        var maxPixels: Int
    }

    /// Fino a questa misura basta la miniatura (300 px); oltre serve l'immagine intera.
    private static let thumbnailLimit = 450

    var body: some View {
        let local = model.images.url(for: card)
        let request = Request(local: local, downloads: downloads, slug: card.slug, maxPixels: maxPixels)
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
                .aspectRatio(card.engine.type == "Site" ? 1 / 0.716 : 0.716, contentMode: .fit)
                .background(.quaternary)
            }
        }
        .clipShape(.rect(cornerRadius: 10))
        .accessibilityLabel(card.name)
        .task(id: request) {
            // La cartella locale ha la precedenza; altrimenti si scarica (e si tiene su disco).
            var found = local
            if found == nil, downloads {
                let small = RemoteImages().urls(for: card, size: .thumbnail)
                let full = RemoteImages().urls(for: card, size: .full)
                found = await model.remoteImages.file(
                    for: maxPixels <= Self.thumbnailLimit ? small + full : full + small)
            }
            guard let url = found else {
                image = nil
                return
            }
            let loaded = await Thumbnails.image(at: url, maxPixels: maxPixels, landscape: card.engine.type == "Site")
            // Passando veloci col mouse, un caricamento superato non deve sovrascrivere quello nuovo.
            if !Task.isCancelled { image = loaded }
        }
    }
}
