import AppKit

enum EmergencyStop {
  static func request(config: Config, key: String, confirmed: Bool, demo: Bool) -> URLRequest? {
    guard confirmed, !demo, !config.server.isEmpty else { return nil }
    var request = config.request(key)
    request.url = URL(string: config.server + "/printer/emergency_stop")
    request.httpMethod = "POST"
    request.timeoutInterval = 5
    return request
  }

  static func dialog(_ config: Config, demo: Bool) -> NSAlert {
    let dialog = NSAlert()
    dialog.alertStyle = .critical
    dialog.messageText =
      demo
      ? tr("Simulate emergency stop?", "¿Simular una parada de emergencia?")
      : tr("Emergency stop for ", "¿Parada de emergencia de ") + config.name + "?"
    dialog.informativeText =
      demo
      ? tr("Demo only. No command will be sent.", "Solo demostración. No se enviará ninguna orden.")
      : config.server + "\n\n"
        + tr(
          "Klipper will immediately stop the printer and enter shutdown. The print cannot resume. A firmware restart will be required. This network command does not cut electrical power.",
          "Klipper detendrá la impresora y entrará en estado de parada. La impresión no podrá reanudarse. Será necesario reiniciar el firmware. Esta orden de red no corta la alimentación eléctrica."
        )
    let cancel = dialog.addButton(withTitle: tr("Cancel", "Cancelar"))
    cancel.keyEquivalent = "\r"
    let stop = dialog.addButton(
      withTitle: demo ? tr("Simulate", "Simular") : tr("STOP PRINTER", "DETENER IMPRESORA"))
    stop.hasDestructiveAction = true
    stop.keyEquivalent = ""
    dialog.window.level = .modalPanel
    return dialog
  }
}

extension Controller {
  @objc func emergencyStop() {
    confirmStop { dialog in
      NSApp.activate(ignoringOtherApps: true)
      return dialog.runModal()
    }
  }
  func confirmStop(_ show: (NSAlert) -> NSApplication.ModalResponse) {
    guard !m.stopping, !m.shutdown, !confirming else { return }
    let config = m.config
    let id = generation
    let demo = m.demo
    confirming = true
    defer { confirming = false }
    let confirmed = show(EmergencyStop.dialog(config, demo: demo)) == .alertSecondButtonReturn
    guard confirmed, generation == id, demo == m.demo, !m.shutdown
    else { return }
    if demo {
      demoStopped = true
      simulate()
      return
    }
    guard
      let request = EmergencyStop.request(
        config: config, key: key, confirmed: confirmed, demo: demo)
    else { return }
    m.stopping = true
    api.dataTask(with: request) { data, response, _ in
      let json = (try? JSONSerialization.jsonObject(with: data ?? Data())) as? Dict
      let accepted =
        (response as? HTTPURLResponse)?.statusCode == 200 && json?["result"] as? String == "ok"
      DispatchQueue.main.async {
        self.m.stopping = false
        if id == self.generation {
          if accepted {
            self.m.shutdown = true
            self.m.state = tr("Stop accepted", "Parada aceptada")
          }
          self.poll()
        }
        if !accepted {
          let alert = NSAlert()
          alert.alertStyle = .critical
          alert.messageText = tr("Stop not confirmed", "Parada sin confirmar")
          alert.informativeText =
            config.name + "\n"
            + tr(
              "Check the printer immediately. Do not rely on the network command.",
              "Comprueba la impresora de inmediato. No des por hecho que se ha detenido.")
          alert.window.level = .modalPanel
          alert.runModal()
        }
      }
    }.resume()
  }
}
