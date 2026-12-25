import Foundation

#if canImport(Darwin)
public typealias ObjectCache = NSCache
#else
public final class ObjectCache<Key: Hashable, Value: AnyObject> {
    private struct Entry {
        let value: Value
        let cost: Int
        var use: Int
    }

    public var countLimit = 0
    public var totalCostLimit = 0
    private let lock = NSLock()
    private var entries: [Key: Entry] = [:]
    private var totalCost = 0
    private var uses = 0

    public init() {}

    public func object(forKey key: Key) -> Value? {
        lock.withLock {
            uses += 1
            entries[key]?.use = uses
            return entries[key]?.value
        }
    }

    public func setObject(_ value: Value, forKey key: Key, cost: Int = 0) {
        let dropped = lock.withLock { () -> [Entry] in
            uses += 1
            var dropped = [remove(key)]
            entries[key] = Entry(value: value, cost: max(0, cost), use: uses)
            totalCost += max(0, cost)
            while countLimit > 0 && entries.count > countLimit || totalCostLimit > 0 && totalCost > totalCostLimit {
                guard let oldest = entries.min(by: { $0.value.use < $1.value.use })?.key else { break }
                dropped.append(remove(oldest))
            }
            return dropped.compactMap { $0 }
        }
        withExtendedLifetime(dropped) {}
    }

    public func removeObject(forKey key: Key) {
        let dropped = lock.withLock { remove(key) }
        withExtendedLifetime(dropped) {}
    }

    public func removeAllObjects() {
        let dropped = lock.withLock { () -> [Key: Entry] in
            defer { (entries, totalCost) = ([:], 0) }
            return entries
        }
        withExtendedLifetime(dropped) {}
    }

    private func remove(_ key: Key) -> Entry? {
        let entry = entries.removeValue(forKey: key)
        totalCost -= entry?.cost ?? 0
        return entry
    }
}
#endif
