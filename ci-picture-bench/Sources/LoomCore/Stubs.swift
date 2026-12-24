import Foundation
import LoomGeometry
open class LoomAttributeValue: NSObject {}
public enum LoomRasterSpace { public static let sRGB = LoomColorSpace(name: LoomColorSpace.sRGB)! }
public enum LoomRuntimeLimits {
    public static let bitmapSide = 16384
    public static let bitmapPixels = 64_000_000
    public static func bitmap(width: CGFloat, height: CGFloat, scale: CGFloat, rounding: FloatingPointRoundingRule = .up) -> (width: Int, height: Int)? {
        let w = (width * scale).rounded(rounding), h = (height * scale).rounded(rounding)
        guard w.isFinite, h.isFinite, w >= 1, h >= 1, w <= CGFloat(bitmapSide), h <= CGFloat(bitmapSide) else { return nil }
        let pw = Int(w), ph = Int(h)
        guard pw * ph <= bitmapPixels else { return nil }
        return (pw, ph)
    }
    public static func isSane(_ r: CGRect) -> Bool {
        let bound: CGFloat = 1e9
        return abs(r.origin.x) <= bound && abs(r.origin.y) <= bound && abs(r.size.width) <= bound && abs(r.size.height) <= bound
    }
}
