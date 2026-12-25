import Foundation

public struct PlatformMapSnapshotRequest: Equatable {
    public let latitude: Double
    public let longitude: Double
    public let span: Double
    public let size: CGSize

    public init?(latitude: Double, longitude: Double, span: Double, size: CGSize) {
        let maximumSide: CGFloat = 8192
        let maximumPixels: CGFloat = 4096 * 4096
        guard (-90...90).contains(latitude), (-180...180).contains(longitude),
              span > 0, span <= 180, size.width > 0, size.height > 0,
              size.width <= maximumSide, size.height <= maximumSide,
              size.width * size.height <= maximumPixels else { return nil }
        self.latitude = latitude
        self.longitude = longitude
        self.span = span
        self.size = size
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.latitude == rhs.latitude && lhs.longitude == rhs.longitude && lhs.span == rhs.span && NSEqualSizes(lhs.size, rhs.size)
    }
}

public protocol PlatformMapSnapshots: AnyObject {
    func jpeg(_ request: PlatformMapSnapshotRequest, completion: @escaping (Data?) -> Void) -> PlatformObservation
}

public extension PlatformServicing {
    var mapSnapshots: PlatformMapSnapshots { TileMapSnapshots.shared }
}

final class TileMapSnapshots: PlatformMapSnapshots {
    static let shared = TileMapSnapshots()

    func jpeg(_ request: PlatformMapSnapshotRequest, completion: @escaping (Data?) -> Void) -> PlatformObservation {
        guard let tiles = Platform.mapTiles(.standard, false) else {
            completion(nil)
            return PlatformBlockObservation {}
        }
        let pending = PendingLocationRequest<Data?>(onMain: { $0() }, completion: completion)
        DispatchQueue.main.async { [weak pending] in
            guard let pending, pending.isActive else { return }
            pending.keep(DesktopMapSnapshots(transport: tiles, encodeJPEG: Self.encode).jpeg(request) { [weak pending] in pending?.finish($0) })
        }
        return pending
    }

    private static func encode(_ pixels: [UInt8], width: Int, height: Int, quality: Double) -> Data? {
        PlatformPhotoJPEG.encode(width: width, height: height, quality: Float(quality), layout: .premultipliedRGBA) { rows in
            Array(pixels[rows.lowerBound * width * 4 ..< rows.upperBound * width * 4])
        }
    }
}
