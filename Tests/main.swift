import Foundation

var monitor = PrintMonitor()
func expect(_ state: PrintState?, _ event: PrintEvent?, line: Int = #line) {
  let actual = monitor.observe(state)
  precondition(actual == event, "Unexpected event at line \(line): \(String(describing: actual))")
}
expect(.standby, nil)
expect(.printing, .started)
expect(.printing, nil)
expect(.paused, .paused)
expect(.paused, nil)
expect(.printing, .resumed)
expect(.complete, .finished)
expect(.complete, nil)
expect(.standby, .idle)
expect(.printing, .started)
expect(.cancelled, .cancelled)
expect(.error, .failed)
expect(.error, nil)
expect(nil, nil)
expect(.error, nil)
expect(nil, nil)
expect(nil, nil)
expect(nil, .offline)
expect(nil, nil)
expect(.error, .restored)
monitor = PrintMonitor()
expect(.printing, nil)
expect(nil, nil)
expect(.complete, .finished)
monitor = PrintMonitor()
let fault = PrintState.read(["webhooks": ["state": "shutdown"], "print_stats": ["state": "paused"]])
expect(fault, .shutdown)
expect(fault, nil)
expect(.startup, nil)
expect(.standby, .idle)
expect(.paused, .paused)
expect(nil, nil)
expect(nil, nil)
expect(nil, .offline)
expect(.printing, .resumed)
expect(nil, nil)
expect(nil, nil)
expect(nil, .offline)
expect(.startup, nil)
expect(.printing, .restored)
print("All notification transition tests passed")

let now = Calendar.current.date(bySettingHour: 22, minute: 30, second: 0, of: Date())!
let sameDay = PrintEstimate(progress: 0.5, elapsed: 1800, paused: false, now: now)!
precondition(sameDay.finish == now.addingTimeInterval(1800))
precondition(sameDay.remaining == "~30 min")
let overnight = PrintEstimate(progress: 0.5, elapsed: 7200, paused: false, now: now)!
precondition(overnight.finishLabel(now: now, tomorrow: "mañana")!.hasPrefix("mañana "))
let paused = PrintEstimate(progress: 0.5, elapsed: 1800, paused: true, now: now)!
precondition(paused.finish == nil && paused.remaining == sameDay.remaining)
precondition(PrintEstimate(progress: 0, elapsed: 300, paused: false) == nil)
let longPrint = PrintEstimate(progress: 0.5, elapsed: 60 * 3600, paused: false, now: now)!
precondition(!longPrint.finishLabel(now: now, tomorrow: "tomorrow")!.contains("tomorrow"))
print("Finish time tests passed")

let blended = PrintEstimate(progress: 0.25, elapsed: 900, paused: false, slicer: 4500, now: now)!
precondition(blended.finish == now.addingTimeInterval(3150))
let late = PrintEstimate(progress: 0.75, elapsed: 2700, paused: false, slicer: 4500, now: now)!
precondition(late.finish == now.addingTimeInterval(900))
print("Slicer estimate tests passed")
