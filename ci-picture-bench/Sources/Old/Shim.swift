import Foundation
import LoomCore
import LoomGeometry

public enum Shim {
    static func source(_ width: Int, _ height: Int, opaque: Bool = true) -> LoomPixelImage {
        var state: UInt32 = 7
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for at in stride(from: 0, to: bytes.count, by: 4) {
            state = state &* 1_664_525 &+ 1_013_904_223
            let alpha = opaque ? 255 : UInt8(truncatingIfNeeded: state >> 24)
            func part(_ shift: UInt32) -> UInt8 { UInt8(Int(UInt8(truncatingIfNeeded: state >> shift)) * Int(alpha) / 255) }
            (bytes[at], bytes[at + 1], bytes[at + 2], bytes[at + 3]) = (part(0), part(8), part(16), alpha)
        }
        return LoomPixelImage(width: width, height: height, bytesPerRow: width * 4, pixels: bytes)!
    }

    static func scaled(_ image: LoomPixelImage, _ width: CGFloat, _ height: CGFloat, _ quality: LoomPictureDrawing.Quality, _ blend: LoomPictureDrawing.Blend = .copy) -> LoomPictureDrawing {
        var drawing = LoomPictureDrawing(size: CGSize(width: width, height: height))
        drawing.draw(image, in: drawing.bounds, quality: quality, blend: blend)
        return drawing
    }

    public static let cases: [(name: String, make: () -> LoomPictureDrawing)] = [
        ("avatar 160 to 80", { scaled(source(160, 160), 80, 80, .medium) }),
        ("photo 800x600 to 640x480", { scaled(source(800, 600), 640, 480, .medium) }),
        ("photo 1280x960 to 320x240", { scaled(source(1280, 960), 320, 240, .medium) }),
        ("preview 40x40 to 320x320", { scaled(source(40, 40), 320, 320, .medium) }),
        ("sticker 512 to 128, high", { scaled(source(512, 512, opaque: false), 128, 128, .high, .normal) }),
        ("picture at its own size", { scaled(source(320, 240), 320, 240, .medium) }),
        ("tinted icon 48", {
            var drawing = LoomPictureDrawing(size: CGSize(width: 48, height: 48))
            drawing.clip(to: drawing.bounds, mask: source(48, 48, opaque: false))
            drawing.fill(drawing.bounds, LoomColor(red: 0.2, green: 0.5, blue: 0.9))
            return drawing
        }),
        ("circle 96", {
            var drawing = LoomPictureDrawing(size: CGSize(width: 96, height: 96))
            drawing.fillEllipse(drawing.bounds, LoomColor(red: 0.2, green: 0.5, blue: 0.9))
            return drawing
        }),
        ("gradient 96", {
            var drawing = LoomPictureDrawing(size: CGSize(width: 96, height: 96))
            drawing.fillGradient([LoomColor(red: 0.2, green: 0.5, blue: 0.9), LoomColor(red: 0.9, green: 0.1, blue: 0.4)], from: .zero, to: CGPoint(x: 0, y: 96))
            return drawing
        }),
        ("picture over a color, half clear", {
            var drawing = LoomPictureDrawing(size: CGSize(width: 160, height: 120))
            drawing.fill(drawing.bounds, LoomColor(red: 0.2, green: 0.5, blue: 0.9))
            drawing.draw(source(160, 120, opaque: false), in: drawing.bounds, opacity: 0.5)
            return drawing
        }),
        ("thin strip, turned", {
            var drawing = LoomPictureDrawing(size: CGSize(width: 160, height: 160))
            drawing.transform = CGAffineTransform(a: 0.7, b: 0.7, c: -0.7, d: 0.7, tx: 10, ty: 0)
            drawing.draw(source(200, 6), in: CGRect(x: 0, y: 0, width: 200, height: 6), quality: .high)
            return drawing
        }),
        ("turned picture 64", {
            var drawing = LoomPictureDrawing(size: CGSize(width: 64, height: 64))
            drawing.transform = CGAffineTransform(a: 0.9, b: 0.3, c: -0.3, d: 0.9, tx: 6, ty: -4)
            drawing.draw(source(64, 64, opaque: false), in: drawing.bounds, quality: .high)
            return drawing
        }),
    ]

    @inline(never) public static func render(_ drawing: Any) -> [UInt8] {
        LoomSoftwarePicture(drawing as! LoomPictureDrawing, grid: { LoomPixelGrid($0) })!.pixels
    }
}

public struct Dice {
    var state: UInt64
    public init(_ seed: Int) {
        state = UInt64(truncatingIfNeeded: seed) &* 0x9E37_79B9_7F4A_7C15 | 1
        for _ in 0 ..< 5 { _ = next() }
    }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
    mutating func below(_ count: Int) -> Int { Int(next() % UInt64(count)) }
    mutating func pick<T>(_ items: [T]) -> T { items[below(items.count)] }
    mutating func part() -> CGFloat { CGFloat(below(10_001)) / 10_000 }
}

public extension Shim {
    static func picture(_ dice: inout Dice) -> LoomPixelImage {
        let width = 1 + dice.below(dice.pick([4, 24, 90])), height = 1 + dice.below(dice.pick([4, 24, 90])), padding = dice.below(3) * 4
        let kind = dice.below(4), row = width * 4 + padding
        var bytes = [UInt8](repeating: 0, count: row * height)
        for at in bytes.indices { bytes[at] = UInt8(truncatingIfNeeded: dice.next() >> 11) }
        if kind != 3 {
            for y in 0 ..< height {
                for x in 0 ..< width {
                    let at = y * row + x * 4, alpha = kind == 0 ? 255 : kind == 1 ? Int(bytes[at + 3]) : dice.pick([0, 255])
                    for channel in 0 ..< 3 { bytes[at + channel] = UInt8(Int(bytes[at + channel]) * alpha / 255) }
                    bytes[at + 3] = UInt8(alpha)
                }
            }
        }
        return LoomPixelImage(width: width, height: height, bytesPerRow: row, pixels: bytes)!
    }

    static func color(_ dice: inout Dice) -> LoomColor {
        LoomColor(red: dice.part(), green: dice.part(), blue: dice.part(), alpha: dice.pick([1, 1, dice.part(), 0]))
    }

    static func place(_ dice: inout Dice, _ size: CGSize, _ image: LoomPixelImage?) -> CGRect {
        switch dice.below(6) {
        case 0: return CGRect(origin: .zero, size: size)
        case 1:
            let x = dice.below(9) - 4, y = dice.below(9) - 4, width = 1 + dice.below(60), height = 1 + dice.below(60)
            return CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
        case 2:
            let x = dice.part() * 9 - 4, y = dice.part() * 9 - 4, width = dice.part() * 70 + 0.01, height = dice.part() * 70 + 0.01
            return CGRect(x: x, y: y, width: width, height: height)
        case 3:
            guard let image else { return CGRect(x: 0.5, y: 0.25, width: 11, height: 7.5) }
            let scales: [CGFloat] = [1, 0.5, 2, 0.8, 1.25, 0.3333333333333333, 0.25, 3]
            let scale = dice.pick(scales), x = dice.below(3), y = dice.below(3)
            return CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        case 4: return image.map { CGRect(x: 0, y: 0, width: CGFloat($0.width), height: CGFloat($0.height)) } ?? CGRect(x: 1, y: 1, width: 5, height: 5)
        default: return CGRect(x: -3, y: -2, width: size.width + 7, height: size.height + 5)
        }
    }

    static func random(_ seed: Int) -> LoomPictureDrawing {
        var dice = Dice(seed)
        let size = CGSize(width: CGFloat(1 + dice.below(50)), height: CGFloat(1 + dice.below(50)))
        var drawing = LoomPictureDrawing(size: size, scale: dice.pick([1, 1, 2, 1.5]), isOpaque: dice.below(4) == 0)
        let blends: [LoomPictureDrawing.Blend] = [.normal, .normal, .copy, .softLight, .sourceIn, .destinationIn]
        let qualities: [LoomPictureDrawing.Quality] = [.automatic, .none, .low, .medium, .high]
        for _ in 0 ..< 1 + dice.below(4) {
            switch dice.below(6) {
            case 0: drawing.transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height)
            case 1: drawing.transform = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: size.width, ty: 0)
            case 2:
                let a = 0.5 + dice.part(), d = 0.5 + dice.part(), x = dice.part() * 5, y = dice.part() * 5
                drawing.transform = CGAffineTransform(a: a, b: 0, c: 0, d: d, tx: x, ty: y)
            case 3:
                let a = dice.part() * 2 - 1, b = dice.part(), c = dice.part(), d = dice.part() * 2 - 1, x = dice.part() * 20, y = dice.part() * 20
                drawing.transform = CGAffineTransform(a: a, b: b, c: c, d: d, tx: x, ty: y)
            default: drawing.transform = .identity
            }
            if dice.below(4) == 0 {
                let mask = picture(&dice)
                drawing.clip(to: place(&dice, size, mask), mask: mask, quality: dice.pick(qualities))
            }
            let blend = dice.pick(blends)
            switch dice.below(7) {
            case 0: drawing.fill(place(&dice, size, nil), color(&dice), blend: blend)
            case 1: drawing.fillEllipse(place(&dice, size, nil), color(&dice), blend: blend)
            case 2: drawing.clear(place(&dice, size, nil))
            case 3:
                let colors = (0 ..< 1 + dice.below(4)).map { _ in color(&dice) }
                let left = dice.below(2) == 0 ? 0 : dice.part() * 40, right = dice.below(2) == 0 ? left : dice.part() * 40
                drawing.fillGradient(colors, from: CGPoint(x: left, y: 0), to: CGPoint(x: right, y: size.height))
            default:
                let image = picture(&dice)
                drawing.draw(image, in: place(&dice, size, image), quality: dice.pick(qualities), blend: blend, opacity: dice.pick([1, 1, 1, dice.part()]))
            }
        }
        return drawing
    }

    static func rendered(_ seed: Int) -> [UInt8] { LoomSoftwarePicture(random(seed), grid: { LoomPixelGrid($0) })?.pixels ?? [] }
}
