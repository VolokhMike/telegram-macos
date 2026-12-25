import Foundation
import XCTest
@testable import FoundationUtils

#if !canImport(Darwin)
final class ObjectCacheTests: XCTestCase {
    private final class Box {
        var onRelease: (() -> Void)?

        deinit { onRelease?() }
    }

    private func cache(count: Int = 0, cost: Int = 0) -> ObjectCache<NSString, Box> {
        let cache = ObjectCache<NSString, Box>()
        cache.countLimit = count
        cache.totalCostLimit = cost
        return cache
    }

    private func kept(_ cache: ObjectCache<NSString, Box>, _ keys: String) -> String {
        keys.filter { cache.object(forKey: "\($0)" as NSString) != nil }
    }

    func testAFullCacheDropsWhatWasUsedLongestAgo() {
        let cache = cache(count: 3)
        for key in "abc" { cache.setObject(Box(), forKey: "\(key)" as NSString) }
        XCTAssertNotNil(cache.object(forKey: "a"))
        cache.setObject(Box(), forKey: "d")
        XCTAssertEqual(kept(cache, "abcd"), "acd")
        cache.setObject(Box(), forKey: "e")
        XCTAssertEqual(kept(cache, "abcde"), "cde")
    }

    func testObjectsLeaveUntilTheCostFits() {
        let cache = cache(cost: 10)
        for (key, cost) in [("a", 3), ("b", 3), ("c", 4)] { cache.setObject(Box(), forKey: key as NSString, cost: cost) }
        XCTAssertEqual(kept(cache, "abc"), "abc")
        cache.setObject(Box(), forKey: "d", cost: 5)
        XCTAssertEqual(kept(cache, "abcd"), "cd")
        cache.setObject(Box(), forKey: "e", cost: 11)
        XCTAssertEqual(kept(cache, "abcde"), "")
        cache.setObject(Box(), forKey: "f", cost: 10)
        XCTAssertEqual(kept(cache, "f"), "f")
    }

    func testAReplacedOrRemovedObjectNoLongerCounts() {
        let cache = cache(count: 2, cost: 10)
        for cost in [9, 8, 7] { cache.setObject(Box(), forKey: "a", cost: cost) }
        cache.setObject(Box(), forKey: "b", cost: 3)
        XCTAssertEqual(kept(cache, "ab"), "ab")
        cache.removeObject(forKey: "a")
        cache.removeObject(forKey: "a")
        cache.setObject(Box(), forKey: "c", cost: 7)
        XCTAssertEqual(kept(cache, "abc"), "bc")
        cache.removeAllObjects()
        cache.setObject(Box(), forKey: "d", cost: 10)
        XCTAssertEqual(kept(cache, "abcd"), "d")
    }

    func testAnObjectMayUseTheCacheWhenItGoes() {
        let cache = cache(count: 1)
        var releases = 0
        for key in ["a", "b", "c"] {
            let box = Box()
            box.onRelease = { [weak cache] in
                _ = cache?.object(forKey: "a")
                releases += 1
            }
            cache.setObject(box, forKey: key as NSString)
        }
        cache.removeObject(forKey: "c")
        XCTAssertEqual(releases, 3)
    }
}
#endif
