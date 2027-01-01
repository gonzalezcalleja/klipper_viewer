import Foundation

enum PrintState: String {
  case printing, paused, complete, cancelled, error, standby, shutdown, startup
  static func read(_ status: [String: Any]?) -> PrintState? {
    let host = (status?["webhooks"] as? [String: Any])?["state"] as? String
    if host == "shutdown" || host == "error" { return .shutdown }
    if host == "startup" { return .startup }
    guard let state = (status?["print_stats"] as? [String: Any])?["state"] as? String else {
      return nil
    }
    return PrintState(rawValue: state)
  }
}

enum PrintEvent: Equatable {
  case started, paused, resumed, finished, cancelled, failed, shutdown, idle, offline, restored
}

struct PrintMonitor {
  private var previous: PrintState?
  private var failures = 0

  mutating func observe(_ state: PrintState?) -> PrintEvent? {
    guard let state else {
      failures += 1
      return failures == 3 ? .offline : nil
    }
    guard state != .startup else { return nil }
    let recovered = failures >= 3
    failures = 0
    let old = previous
    previous = state
    guard old != state else { return recovered ? .restored : nil }
    // Report existing faults immediately, but never announce an artificial start at launch.
    if state == .shutdown { return .shutdown }
    if state == .error { return old == .shutdown ? nil : .failed }
    guard let old else { return recovered ? .restored : nil }
    switch state {
    case .printing: return old == .paused ? .resumed : .started
    case .paused: return .paused
    case .complete: return .finished
    case .cancelled: return .cancelled
    case .standby: return .idle
    default: return nil
    }
  }
}
