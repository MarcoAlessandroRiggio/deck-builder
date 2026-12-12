import DeckCore
import ImageIO
import SwiftUI
import UIKit

extension Element {
    var color: Color {
        switch self {
        case .air: .indigo
        case .earth: .brown
        case .fire: .orange
        case .water: .blue
        }
    }

    var symbol: String {
        switch self {
        case .air: "wind"
        case .earth: "mountain.2.fill"
        case .fire: "flame.fill"
        case .water: "drop.fill"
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

/// Il costo di mana in un cerchio; un trattino per le carte senza costo.
struct CostBadge: View {
    let card: Card

    var body: some View {
        Text(card.cost.map(String.init) ?? "–")
            .font(.caption.monospacedDigit())
            .frame(width: 22, height: 22)
            .background(.quaternary, in: .circle)
            .accessibilityLabel(card.cost.map { "Costo \($0)" } ?? "Senza costo")
    }
}

/// Tocchi grandi per aggiungere e togliere copie.
struct CopiesControl: View {
    let name: String
    let count: Int
    var canAdd = true
    var canRemove = true
    let add: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: remove) { symbol("minus.circle.fill") }
                .disabled(!canRemove)
                .accessibilityLabel("Una copia in meno di \(name)")
            Text("\(count)")
                .font(.body.monospacedDigit())
                .frame(minWidth: 22)
                .accessibilityHidden(true)
            Button(action: add) { symbol("plus.circle.fill") }
                .disabled(!canAdd)
                .accessibilityLabel("Una copia in più di \(name)")
        }
        .buttonStyle(.borderless)
        .font(.title2)
        .foregroundStyle(.tint)
        .accessibilityElement(children: .contain)
        .accessibilityValue("\(count) copie")
    }

    /// L'area toccabile minima delle linee guida (44 punti).
    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
    }
}

@MainActor
enum PhoneImages {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 200
        return cache
    }()

    /// Miniatura (300 px) o immagine intera, scaricata al primo uso e tenuta su disco.
    static func image(for card: Card, size: RemoteImages.Size, model: PhoneModel) async -> UIImage? {
        let small = RemoteImages().urls(for: card, size: .thumbnail)
        let full = RemoteImages().urls(for: card, size: .full)
        guard let file = await model.remoteImages.file(for: size == .thumbnail ? small + full : full + small)
        else { return nil }
        let landscape = card.engine.type == "Site"
        let maxPixels = size == .thumbnail ? 420 : 1400
        let key = "\(file.path)#\(maxPixels)#\(landscape)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let cgImage = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
            let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            ] as CFDictionary)
            // I siti sono carte orizzontali, ma le immagini sono in verticale.
            if landscape, let thumbnail, thumbnail.height > thumbnail.width {
                return rotatedClockwise(thumbnail) ?? thumbnail
            }
            return thumbnail
        }.value
        guard let cgImage else { return nil }
        let image = UIImage(cgImage: cgImage)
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

/// L'immagine di una carta; finché non arriva (o senza rete) si vede il testo.
struct CardImageView: View {
    let card: Card
    var size: RemoteImages.Size = .thumbnail
    @Environment(PhoneModel.self) private var model
    @AppStorage("remoteImages") private var downloads = true
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.name).font(.caption.bold())
                    Text(card.typeline).font(.caption2).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
                .aspectRatio(card.engine.type == "Site" ? 1.4 : 0.716, contentMode: .fit)
                .background(.quaternary)
            }
        }
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityLabel(card.name)
        .task(id: "\(card.slug)#\(size.rawValue)#\(downloads)") {
            guard downloads else {
                image = nil
                return
            }
            let loaded = await PhoneImages.image(for: card, size: size, model: model)
            if !Task.isCancelled { image = loaded }
        }
    }
}
