import Foundation
import New
import Old

var drawingOld: Any = 0, drawingNew: Any = 0, output: [UInt8] = []
@_cdecl("bench_old") @inline(never) public func benchOld() { output = Old.Shim.render(drawingOld) }
@_cdecl("bench_new") @inline(never) public func benchNew() { output = New.Shim.render(drawingNew) }

let arguments = CommandLine.arguments
if arguments.count == 4, arguments[1] == "fuzz" {
    let from = Int(arguments[2])!, count = Int(arguments[3])!
    var bytes = 0, drawn = 0, different: [Int] = []
    for seed in from ..< from + count {
        let old = Old.Shim.rendered(seed), new = New.Shim.rendered(seed)
        bytes += old.count
        drawn += old.contains { $0 != 0 && $0 != 255 } ? 1 : 0
        if old != new { different.append(seed) }
    }
    print("\(count) random drawings from \(from), \(drawn) not blank, \(bytes / 1_000_000) MB, different: \(different.count) \(different.prefix(8))")
    exit(different.isEmpty ? 0 : 1)
}
if arguments.count > 2 {
    let index = Int(arguments[2])!
    if arguments[1] == "old" { drawingOld = Old.Shim.cases[index].make(); benchOld(); benchOld() } else { drawingNew = New.Shim.cases[index].make(); benchNew(); benchNew() }
    exit(0)
}
func best(_ body: () -> Void) -> Double {
    var best = Double.infinity
    for _ in 0..<7 {
        let start = ContinuousClock.now
        body()
        best = min(best, (.now - start) / .microseconds(1))
    }
    return best
}
var same = true
for index in Old.Shim.cases.indices {
    drawingOld = Old.Shim.cases[index].make(); drawingNew = New.Shim.cases[index].make()
    benchOld(); let old = output
    benchNew(); let equal = old == output
    same = same && equal
    let a = best(benchOld), b = best(benchNew)
    print(String(format: "%2d %-34@ %9.0f us -> %9.0f us  %5.1fx  %@", index, Old.Shim.cases[index].name as NSString, a, b, a / b, (equal ? "same pixels" : "DIFFERENT PIXELS") as NSString))
}
print(same ? "ALL SAME" : "PIXELS DIFFER")
