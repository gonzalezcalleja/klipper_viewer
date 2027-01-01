import AppKit
import UserNotifications

extension PrintEvent {
  var title: String {
    switch self {
    case .started: return tr("Print started", "Impresión iniciada")
    case .paused: return tr("Print paused", "Impresión en pausa")
    case .resumed: return tr("Print resumed", "Impresión reanudada")
    case .finished: return tr("Print complete", "Impresión finalizada")
    case .cancelled: return tr("Print canceled", "Impresión cancelada")
    case .failed: return tr("Print failed", "Error de impresión")
    case .shutdown: return tr("Klipper stopped the printer", "Klipper ha detenido la impresora")
    case .idle: return tr("Printer idle", "Impresora en espera")
    case .offline: return tr("Printer status unavailable", "Estado de la impresora no disponible")
    case .restored: return tr("Connection restored", "Conexión restablecida")
    }
  }
}

final class PrintAlerts: NSObject, UNUserNotificationCenterDelegate {
  private let center = UNUserNotificationCenter.current()
  var enabled: Bool { prefs.object(forKey: "alerts") as? Bool ?? true }
  private var requesting = false
  private var pending: (() -> Void)?
  func start() {
    center.delegate = self
    guard enabled, !requesting else { return }
    requesting = true
    center.requestAuthorization(options: [.alert, .sound]) { granted, error in
      DispatchQueue.main.async {
        self.requesting = false
        if let message = self.pending, granted, self.enabled { message() }
        self.pending = nil
        if let error { NSLog("Notifications: %ld", (error as NSError).code) }
      }
    }
  }
  func notify(
    _ event: PrintEvent, printer: String, status: Dict?, photo: NSImage?, stream: String, angle: Int
  ) {
    guard enabled else { return }
    var detail = printer
    if event == .shutdown || event == .failed {
      let object = event == .shutdown ? "webhooks" : "print_stats"
      let field = event == .shutdown ? "state_message" : "message"
      if let reason = (status?[object] as? Dict)?[field] as? String,
        let line = reason.split(whereSeparator: { $0.isNewline }).first
      {
        detail += "\n" + String(line.prefix(160))
      }
    }
    let send = { [weak self] in
      Task { @MainActor in
        guard let self, self.enabled else { return }
        let attach =
          [.finished, .failed, .shutdown].contains(event)
          && (prefs.object(forKey: "alertPhotos") as? Bool ?? true)
        let url = attach ? await alertPhoto(photo, stream: stream, angle: angle) : nil
        self.post(event.title, detail, photoURL: url)
      }
    }
    if requesting { pending = { _ = send() } } else { _ = send() }
  }
  private func post(_ title: String, _ body: String, photoURL: URL? = nil) {
    let content = UNMutableNotificationContent()
    if let url = photoURL,
      let attachment = try? UNNotificationAttachment(identifier: "camera", url: url, options: nil)
    {
      content.attachments = [attachment]
    }
    content.title = title
    content.body = body
    content.sound = .default
    content.threadIdentifier = "printer-status"
    center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    { error in
      if let url = photoURL { try? FileManager.default.removeItem(at: url) }
      if let error {
        if photoURL != nil {
          DispatchQueue.main.async { self.post(title, body) }
        } else {
          NSLog("Notification delivery: %ld", (error as NSError).code)
        }
      }
    }
  }
  func test() {
    center.getNotificationSettings { [self] settings in
      DispatchQueue.main.async {
        if settings.authorizationStatus == .denied {
          NSWorkspace.shared.open(
            URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
        } else {
          if settings.authorizationStatus == .notDetermined { self.start() }
          let message = (
            tr("Test notification", "Notificación de prueba"),
            tr("Printer alerts are enabled.", "Los avisos de la impresora están activados.")
          )
          if self.requesting {
            self.pending = { [weak self] in self?.post(message.0, message.1) }
          } else {
            self.post(message.0, message.1)
          }
        }
      }
    }
  }
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list, .sound])
  }
}

@MainActor
func alertPhoto(_ photo: NSImage?, stream: String, angle: Int) async -> URL? {
  var frame = photo
  if frame == nil {
    let feed = Feed()
    feed.deliver = { _, image in frame = image }
    let task = feed.begin(stream)
    defer {
      task.cancel()
      feed.client.invalidateAndCancel()
    }
    for _ in 0..<20 {
      try? await Task.sleep(nanoseconds: 100_000_000)
      if frame != nil || task.state == .completed { break }
    }
  }
  guard let frame, frame.size.width > 0, frame.size.height > 0 else { return nil }
  let scale = min(1, 960 / max(frame.size.width, frame.size.height))
  let w = frame.size.width * scale
  let h = frame.size.height * scale
  let size = NSSize(width: angle % 180 == 0 ? w : h, height: angle % 180 == 0 ? h : w)
  let output = NSImage(size: size)
  output.lockFocus()
  let transform = NSAffineTransform()
  transform.translateX(by: size.width / 2, yBy: size.height / 2)
  transform.rotate(byDegrees: -CGFloat(angle))
  transform.concat()
  frame.draw(in: NSRect(x: -w / 2, y: -h / 2, width: w, height: h))
  output.unlockFocus()
  guard let tiff = output.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
    let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.75])
  else { return nil }
  let url = FileManager.default.temporaryDirectory.appendingPathComponent(
    UUID().uuidString + ".jpg")
  do {
    try jpeg.write(to: url, options: .atomic)
    return url
  } catch { return nil }
}
