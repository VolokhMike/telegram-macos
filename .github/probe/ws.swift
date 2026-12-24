import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
let task = URLSession(configuration: .ephemeral).webSocketTask(with: URL(string: "ws://127.0.0.1:\(CommandLine.arguments[1])/room")!)
task.maximumMessageSize = 1024
task.resume()
var done = 0
func next() { task.receive { r in print("got", r); done += 1; if case .success = r, done < 6 { next() } else { print("close", task.closeCode.rawValue); exit(0) } } }
next()
task.send(.string("hello")) { print("sent", $0 as Any) }
DispatchQueue.main.asyncAfter(deadline: .now() + 8) { print("timeout"); exit(1) }
dispatchMain()
