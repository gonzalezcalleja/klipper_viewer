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
  private var pending: (String, String)?
  func start() {
    center.delegate = self
    guard enabled, !requesting else { return }
    requesting = true
    center.requestAuthorization(options: [.alert, .sound]) { granted, error in
      DispatchQueue.main.async {
        self.requesting = false
        if let message = self.pending, granted, self.enabled { self.post(message.0, message.1) }
        self.pending = nil
        if let error { NSLog("Notifications: %ld", (error as NSError).code) }
      }
    }
  }
  func notify(_ event: PrintEvent, printer: String, status: Dict?) {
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
    if requesting {
      pending = (event.title, detail)
      return
    }
    post(event.title, detail)
  }
  private func post(_ title: String, _ body: String) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    content.threadIdentifier = "printer-status"
    center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    { error in
      if let error { NSLog("Notification delivery: %ld", (error as NSError).code) }
    }
  }
  func test() {
    center.getNotificationSettings { settings in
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
          if self.requesting { self.pending = message } else { self.post(message.0, message.1) }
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
