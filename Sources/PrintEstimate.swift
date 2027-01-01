import Foundation

struct PrintEstimate {
  let remaining: String
  let finish: Date?

  init?(progress: Double, elapsed: Double, paused: Bool, slicer: Double? = nil, now: Date = Date())
  {
    guard (0.01...1).contains(progress), elapsed.isFinite, elapsed > 0 else { return nil }
    var seconds = elapsed * (1 - progress) / progress
    if let slicer, slicer.isFinite, slicer > elapsed {
      let weight = max(0, 1 - progress * 2)
      seconds = seconds * (1 - weight) + (slicer - elapsed) * weight
    }
    guard seconds.isFinite, seconds <= 999999 * 60 else { return nil }
    let minutes = Int(ceil(seconds / 60))
    remaining = minutes >= 60 ? "~\(minutes / 60) h \(minutes % 60) min" : "~\(minutes) min"
    finish = paused ? nil : now.addingTimeInterval(seconds)
  }

  func finishLabel(
    now: Date = Date(), calendar: Calendar = .autoupdatingCurrent,
    tomorrow: String
  ) -> String? {
    guard let finish else { return nil }
    let time = finish.formatted(date: .omitted, time: .shortened)
    if calendar.isDate(now, inSameDayAs: finish) { return time }
    if let next = calendar.date(byAdding: .day, value: 1, to: now),
      calendar.isDate(next, inSameDayAs: finish)
    {
      return "\(tomorrow) \(time)"
    }
    return finish.formatted(.dateTime.day().month(.abbreviated).hour().minute())
  }
}
