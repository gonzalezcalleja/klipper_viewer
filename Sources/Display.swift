import AppKit

extension Controller {
  func updateBar() {
    let value = m.active ? " \(Int((100*m.progress).rounded()))%" : ""
    bar.button?.title = (m.demo ? " DEMO" : "") + value
    bar.button?.imagePosition = bar.button?.title.isEmpty == true ? .imageOnly : .imageLeading
    bar.button?.toolTip = (m.demo ? "DEMO" : m.config.name) + " · " + m.state
  }
  func resizePanel() {
    let screen = (panel.screen ?? NSScreen.main)!.visibleFrame
    let x = min(max(panel.frame.minX, screen.minX), screen.maxX - m.width)
    let y = max(screen.minY, min(panel.frame.maxY, screen.maxY) - m.height)
    panel.setFrame(NSRect(x: x, y: y, width: m.width, height: m.height), display: true)
    prefs.set(Double(m.width), forKey: "width")
    prefs.set(m.compact, forKey: "compact")
  }
  @objc func compactMode() {
    m.compact.toggle()
    resizePanel()
  }
  @objc func small() {
    m.width = 280
    resizePanel()
  }
  @objc func medium() {
    m.width = 336
    resizePanel()
  }
  @objc func large() {
    m.width = 448
    resizePanel()
  }
  @objc func demoMode() {
    guard !m.stopping, !confirming else { return }
    editor?.close()
    m.demo.toggle()
    demoStopped = false
    demoStart = Date()
    hidden = false
    restart()
  }

  func simulate() {
    guard m.demo else { return }
    let p = (0.42 + Date().timeIntervalSince(demoStart) / 300).truncatingRemainder(dividingBy: 1)
    let layer = Int(180 * p) + 1
    let status: Dict = [
      "webhooks": [
        "state": demoStopped ? "shutdown" : "ready",
        "state_message": tr("Simulated stop", "Parada simulada"),
      ],
      "print_stats": [
        "state": demoStopped ? "error" : "printing", "print_duration": p * 7200,
        "filename": "Helix.gcode", "info": ["total_layer": 180, "current_layer": layer],
      ] as Dict,
      "display_status": ["progress": p],
      "extruder": ["temperature": demoStopped ? 32.0 : 209.0, "target": demoStopped ? 0.0 : 210.0],
      "heater_bed": ["temperature": demoStopped ? 25.0 : 60.0, "target": demoStopped ? 0.0 : 60.0],
    ]
    m.job = JobDetails(
      name: "Helix.gcode", metadata: ["estimated_time": 7200.0],
      preview: demoImage(1, preview: true))
    m.photo = demoImage(p, preview: false)
    m.update(status)
    updateBar()
  }
}

func demoImage(_ progress: Double, preview: Bool) -> NSImage {
  let image = NSImage(size: NSSize(width: 640, height: 480))
  image.lockFocus()
  defer { image.unlockFocus() }
  func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: NSColor) {
    color.setFill()
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: 6, yRadius: 6)
      .fill()
  }
  let dark = NSColor(calibratedWhite: 0.14, alpha: 1)
  if !preview {
    NSGradient(
      starting: NSColor(calibratedRed: 0.06, green: 0.09, blue: 0.14, alpha: 1), ending: .darkGray)!
      .draw(in: NSRect(x: 0, y: 0, width: 640, height: 480), angle: 270)
    box(0, 0, 640, 110, dark)
    for x in stride(from: 0, through: 640, by: 40) { box(Double(x), 0, 1, 110, .darkGray) }
    for y in stride(from: 0, through: 110, by: 22) { box(0, Double(y), 640, 1, .darkGray) }
    for x in [45.0, 557.0] {
      box(x, 110, 38, 370, dark)
      box(x + 14, 110, 8, 370, .gray)
    }
  }
  let count = Int(progress * 100)
  for n in 0...count {
    let a = Double(n) * 0.073
    let w = 195 + sin(a) * 40
    let y = 64 + Double(n) * 3.2
    let rect = NSRect(x: 320 - w / 2, y: y, width: w, height: 52)
    let path = NSBezierPath(ovalIn: rect)
    NSGradient(colors: [
      .systemTeal, NSColor(calibratedRed: 0.35, green: 1, blue: 0.76, alpha: 1), .systemTeal,
      .systemIndigo,
    ])!.draw(in: path, angle: 0)
    NSColor.black.withAlphaComponent(0.25).setStroke()
    path.stroke()
    if n == count {
      dark.setFill()
      NSBezierPath(ovalIn: rect.insetBy(dx: 12, dy: 6)).fill()
    }
  }
  if !preview {
    let y = 90 + Double(count) * 3.2
    let x = 320 + sin(progress * 60) * 90
    box(0, y + 60, 640, 29, dark)
    box(0, y + 73, 640, 5, .gray)
    box(x - 8, y, 16, 22, .systemYellow)
    box(x - 25, y + 19, 50, 24, .systemOrange)
    box(x - 60, y + 40, 120, 98, dark)
    box(x - 44, y + 52, 88, 67, .black)
    for n in 0..<6 { box(x - 34, y + 57 + Double(n) * 10, 68, 4, .darkGray) }
  }
  return image
}
