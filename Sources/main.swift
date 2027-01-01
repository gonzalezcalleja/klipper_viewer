import AppKit
import ServiceManagement
import SwiftUI

let prefs = UserDefaults.standard
let mint = Color(red: 0.36, green: 0.92, blue: 0.74)
typealias Dict = [String: Any]

final class Feed: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  var buffer = Data(), last = Date.distantPast
  var deliver: (URLSessionDataTask, NSImage) -> Void = { _, _ in }
  lazy var client = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
  func begin(_ stream: String) -> URLSessionDataTask {
    let request = URLRequest(url: URL(string: stream)!, timeoutInterval: 8)
    let t = client.dataTask(with: request)
    t.resume()
    return t
  }
  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    buffer.append(data)
    if buffer.count > 3_000_000 {
      buffer.removeAll()
      return
    }
    while let end = buffer.range(of: Data([255, 217])) {
      let frame = buffer[..<end.upperBound]
      buffer.removeSubrange(..<end.upperBound)
      guard Date().timeIntervalSince(last) > 0.115, let start = frame.range(of: Data([255, 216])),
        let src = CGImageSourceCreateWithData(Data(frame[start.lowerBound...]) as CFData, nil),
        let cg = CGImageSourceCreateImageAtIndex(src, 0, nil)
      else { continue }
      last = Date()
      DispatchQueue.main.async { self.deliver(dataTask, NSImage(cgImage: cg, size: .zero)) }
    }
  }
}
final class Model: ObservableObject {
  @Published var config = Config.load()
  @Published var photo: NSImage?
  @Published var state = tr("Connecting…", "Conectando…")
  @Published var file = tr("Main", "Principal")
  @Published var nozzle = "—"
  @Published var bed = "—"
  @Published var estimate: PrintEstimate?
  @Published var progress = 0.0
  @Published var pinned = prefs.bool(forKey: "pin")
  @Published var width: CGFloat =
    [280.0, 336.0, 448.0].contains(prefs.double(forKey: "width"))
    ? prefs.double(forKey: "width") : 336
  @Published var compact = prefs.bool(forKey: "compact")
  @Published var demo = false
  @Published var stopping = false
  @Published var shutdown = false
  @Published var job = JobDetails()
  @Published var layers = "—"
  var videoHeight: CGFloat { width * 0.75 }
  var height: CGFloat { 40 + videoHeight + (compact ? 0 : 158) }
  var active = false, known = false, fault = false
  func update(_ s: Dict?) {
    let stats = s?["print_stats"] as? Dict
    let code = PrintState.read(s)?.rawValue ?? ""
    shutdown = code == "shutdown"
    layers = job.layers(s)
    fault = code == "error" || code == "shutdown"
    known = !code.isEmpty
    active = ["printing", "paused"].contains(code)
    state =
      [
        "printing": tr("Printing", "Imprimiendo"), "standby": tr("Idle", "En espera"),
        "complete": tr("Complete", "Finalizada"),
        "paused": tr("Paused", "En pausa"), "cancelled": tr("Canceled", "Cancelada"),
        "error": "Error", "shutdown": tr("Shutdown", "Detenida"),
        "startup": tr("Starting", "Iniciando"),
      ][code] ?? (s == nil ? tr("Offline", "Sin conexión") : tr("No data", "Sin datos"))
    file = (stats?["filename"] as? String ?? "").replacingOccurrences(of: ".gcode", with: "")
    if file.isEmpty { file = tr("Main camera", "Cámara principal") }
    if code == "shutdown" {
      let reason = (s?["webhooks"] as? Dict)?["state_message"] as? String
      file =
        reason?.components(separatedBy: .newlines).first
        ?? tr("Printer stopped", "Impresora detenida")
    }
    func temp(_ name: String) -> String {
      guard let t = (s?[name] as? Dict)?["temperature"] as? Double else { return "—" }
      let target = (s?[name] as? Dict)?["target"] as? Double
      return String(format: "%.0f°", t) + (target.map { String(format: " / %.0f°", $0) } ?? "")
    }
    nozzle = temp("extruder")
    bed = temp("heater_bed")
    let p = (s?["display_status"] as? Dict)?["progress"] as? Double ?? 0
    progress = code == "complete" ? 1 : (active ? min(1, max(0, p)) : 0)
    estimate =
      active
      ? PrintEstimate(
        progress: p, elapsed: stats?["print_duration"] as? Double ?? 0, paused: code == "paused",
        slicer: job.duration
      ) : nil
  }
}
struct Card: View {
  @AppStorage("language") var language = "system"
  @ObservedObject var m: Model
  let menu: () -> Void
  var percent: String { "\(Int((100*m.progress).rounded()))%" }
  var progress: some View {
    GeometryReader { g in
      Capsule().fill(.white.opacity(0.20)).overlay(alignment: .leading) {
        Capsule().fill(mint).frame(width: g.size.width * m.progress)
      }
    }.frame(height: 5)
  }
  var stop: some View {
    Button(action: { controller.emergencyStop() }) {
      HStack(spacing: 5) {
        Image(systemName: "exclamationmark.octagon.fill")
        Text(m.stopping ? "…" : tr("STOP", "DETENER"))
      }.font(.system(size: 12, weight: .heavy)).foregroundStyle(.white)
        .frame(width: 102, height: 32)
        .background(
          m.shutdown ? Color(white: 0.33) : Color(red: 0.84, green: 0.10, blue: 0.14), in: Capsule()
        )
    }.buttonStyle(.plain).disabled(m.shutdown || m.stopping)
      .help(
        m.shutdown
          ? tr("Printer stopped", "Impresora detenida")
          : tr("Emergency stop with confirmation", "Parada de emergencia con confirmación"))
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 6) {
        Image(systemName: "cube.transparent").foregroundStyle(mint)
        Text(m.demo ? "DEMO" : m.config.name).lineLimit(1).font(
          .system(size: 14, weight: .semibold))
        Spacer(minLength: 2)
        Circle().fill(m.fault ? .red : (m.active ? mint : .orange)).frame(width: 6, height: 6)
        Text(m.state).fixedSize().font(.system(size: 12, weight: .medium))
        Button(action: menu) {
          Image(systemName: m.pinned ? "pin.fill" : "ellipsis.circle").frame(width: 24, height: 28)
        }
        .buttonStyle(.plain).help(tr("Klipper Vista options", "Opciones de Klipper Vista"))
      }.padding(.horizontal, 12).frame(height: 40)
      ZStack(alignment: .bottom) {
        Color.black
        if let photo = m.photo {
          let angle = m.demo ? 0 : m.config.angle
          Image(nsImage: photo).resizable().scaledToFit()
            .frame(
              width: angle % 180 == 0 ? m.width : m.videoHeight,
              height: angle % 180 == 0 ? m.videoHeight : m.width
            )
            .rotationEffect(.degrees(Double(angle))).frame(width: m.width, height: m.videoHeight)
        } else {
          Label(tr("Connecting to camera…", "Conectando con la cámara…"), systemImage: "video")
            .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        if m.compact {
          HStack(spacing: 10) {
            Text(percent).font(.headline).foregroundStyle(mint)
            progress
            stop
          }.padding(.horizontal, 12).frame(height: 50).background(.black.opacity(0.68))
        }
      }.frame(width: m.width, height: m.videoHeight).clipped()
      if !m.compact {
        VStack(spacing: 9) {
          HStack(spacing: 9) {
            if let preview = m.job.preview {
              Image(nsImage: preview).resizable().scaledToFit().frame(width: 39, height: 39)
                .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
            }
            VStack(alignment: .leading, spacing: 4) {
              Text(m.file).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(
                .middle
              ).help(m.file)
              Text(
                m.fault
                  ? tr("Check printer", "Revisa la impresora") : tr("Layer ", "Capa ") + m.layers
              )
              .font(.system(size: 12)).foregroundStyle(.secondary)
              .help(
                tr(
                  "≈ indicates a layer estimated from Z height",
                  "≈ indica una capa estimada según la altura Z"))
            }
            Spacer(minLength: 2)
            Text(percent).font(.system(size: 17, weight: .bold)).foregroundStyle(mint)
          }.frame(height: 40)
          progress
          HStack(spacing: 8) {
            Label(m.nozzle, systemImage: "thermometer.medium").help(
              tr("Nozzle · actual / target", "Boquilla · actual / objetivo"))
            Spacer()
            Label(m.bed, systemImage: "square.stack.3d.up").help(
              tr("Bed · actual / target", "Cama · actual / objetivo"))
          }.font(.system(size: 13, weight: .medium)).monospacedDigit()
          Divider()
          HStack(spacing: 5) {
            Image(systemName: "clock").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
              Text(m.estimate?.remaining ?? "—")
              if let finish = m.estimate?.finishLabel(tomorrow: tr("tomorrow", "mañana")) {
                Text(tr("Ends ", "Fin ") + finish).foregroundStyle(mint)
              }
            }.font(.system(size: 12, weight: .semibold)).monospacedDigit().lineLimit(1)
              .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            stop
          }.frame(height: 34)
        }.padding(.horizontal, 14).frame(height: 158)
      }
    }.frame(width: m.width, height: m.height).background(
      Color(red: 0.075, green: 0.095, blue: 0.12)
    )
    .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(.white.opacity(0.15))
    )
    .environment(\.colorScheme, .dark)
  }
}
final class Panel: NSPanel {
  override func sendEvent(_ e: NSEvent) {
    if e.type == .rightMouseDown {
      controller.popup()
      return
    }
    if e.type == .leftMouseDown {
      let p = e.locationInWindow
      if p.y < 60 && p.x > frame.width - 126 {
        super.sendEvent(e)
        return
      }
      if p.y > frame.height - 40 && p.x > frame.width - 42 {
        controller.popup()
        return
      }
      if e.clickCount == 2 {
        controller.openWeb()
        return
      }
      performDrag(with: e)
      return
    }
    super.sendEvent(e)
  }
}
final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let m = Model(), feed = Feed(), menu = NSMenu()
  lazy var alerts = PrintAlerts()
  var monitor = PrintMonitor()
  var jobTask: Task<Void, Never>?, retryJob = Date.distantPast, lastStatus: Dict?
  var demoStopped = false, confirming = false, demoStart = Date()
  var editor: NSWindow?
  var timer: Timer?, query: URLSessionDataTask?, generation = 0
  var key = ""
  var hasKey: Bool { prefs.string(forKey: "keyServer") == m.config.server }
  var bar: NSStatusItem!, panel: Panel!
  var task: URLSessionDataTask?, last = Date.distantPast, busy = false, hidden = false
  var autoHide = prefs.bool(forKey: "autoHide")
  func installEditMenu() {
    let main = NSMenu()
    let edit = NSMenu(title: tr("Edit", "Edición"))
    main.addItem(withTitle: tr("Edit", "Edición"), action: nil, keyEquivalent: "").submenu = edit
    for (name, action, shortcut) in [
      (tr("Cut", "Cortar"), "cut:", "x"), (tr("Copy", "Copiar"), "copy:", "c"),
      (tr("Paste", "Pegar"), "paste:", "v"),
      (tr("Select All", "Seleccionar todo"), "selectAll:", "a"),
      (tr("Undo", "Deshacer"), "undo:", "z"),
    ] {
      edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: shortcut)
    }
    NSApp.mainMenu = main
  }
  func refreshLanguage() {
    installEditMenu()
    editor?.title = tr("Klipper Vista Settings", "Ajustes de Klipper Vista")
    if !m.config.server.isEmpty { poll() }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    installEditMenu()
    bar = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
      let icon = NSImage(contentsOf: url)
    {
      icon.size = NSSize(width: 21, height: 21)
      icon.accessibilityDescription = "Klipper Vista"
      bar.button?.image = icon
    } else {
      bar.button?.image = NSImage(
        systemSymbolName: "cube.transparent", accessibilityDescription: "Klipper Vista")
    }
    menu.delegate = self
    bar.menu = menu
    panel = Panel(
      contentRect: NSMakeRect(0, 0, m.width, m.height),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.isFloatingPanel = false
    panel.collectionBehavior = [
      .canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle,
    ]
    panel.contentView = NSHostingView(rootView: Card(m: m, menu: { self.popup() }))
    if !panel.setFrameUsingName("VistaPosition")
      || !NSScreen.screens.contains(where: { $0.visibleFrame.contains(panel.frame) })
    {
      let r = NSScreen.main!.visibleFrame
      panel.setFrameOrigin(NSPoint(x: r.maxX - m.width - 20, y: r.maxY - m.height - 20))
    }
    resizePanel()
    panel.setFrameAutosaveName("VistaPosition")
    feed.deliver = { [weak self] source, photo in
      guard let self, self.task === source else { return }
      self.last = Date()
      self.m.photo = photo
    }
    if hasKey {
      do { key = try Vault.read(m.config.server) } catch { NSAlert(error: error).runModal() }
    }
    restart()
    if CommandLine.arguments.contains("--test-alert") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.alerts.test() }
    }

    Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in self.camera() }
  }
  func show() {
    guard m.demo || !m.config.server.isEmpty else {
      settings()
      return
    }
    panel.level =
      m.pinned
      ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    if hidden || (!m.demo && autoHide && m.known && !m.active && !m.fault) {
      panel.orderOut(nil)
    } else {
      panel.orderFrontRegardless()
    }
    camera()
  }
  func camera() {
    if m.demo { return }
    if !panel.isVisible || Date().timeIntervalSince(last) > 10 {
      task?.cancel()
      task = nil
      m.photo = nil
    }
    if panel.isVisible && task == nil {
      last = Date()
      task = feed.begin(m.config.stream)
    }
  }
  func poll() {
    if m.demo {
      simulate()
      return
    }
    guard !m.config.server.isEmpty else { return }
    guard !busy else { return }
    busy = true
    let id = generation
    query = api.dataTask(with: m.config.request(key)) { data, response, _ in
      let status = try? statusData(data, response)
      let code = (response as? HTTPURLResponse)?.statusCode
      DispatchQueue.main.async {
        guard self.generation == id else { return }
        self.busy = false
        self.lastStatus = status
        self.loadJob(status)
        self.m.update(status)
        self.updateBar()
        if let event = self.monitor.observe(PrintState.read(status)) {
          self.alerts.notify(
            event, printer: self.m.config.name, status: status,
            photo: self.m.photo, stream: self.m.config.stream, angle: self.m.config.angle)
        }
        if code == 401 || code == 403 { self.m.state = tr("Access denied", "Acceso denegado") }
        self.bar.button?.toolTip = "Klipper Vista · " + self.m.state
        if self.autoHide { self.show() }

      }
    }
    query?.resume()
  }
  func restart() {
    generation += 1
    task?.cancel()
    task = nil
    m.photo = nil
    jobTask?.cancel()
    jobTask = nil
    m.job = JobDetails()
    lastStatus = nil
    retryJob = .distantPast
    query?.cancel()
    busy = false
    timer?.invalidate()
    if m.demo {
      simulate()
      show()
      timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in self.simulate() }
      return
    }
    guard !m.config.server.isEmpty else {
      panel.orderOut(nil)
      bar.button?.title = ""
      settings()
      return
    }
    alerts.start()
    last = .distantPast
    m.update(nil)
    updateBar()
    m.state = tr("Connecting…", "Conectando…")
    show()
    poll()
    timer = Timer.scheduledTimer(withTimeInterval: Double(m.config.seconds), repeats: true) { _ in
      self.poll()
    }
  }
  @objc func settings() {
    if editor?.isVisible != true {
      let w = NSWindow(
        contentRect: NSMakeRect(0, 0, 530, 718), styleMask: [.titled, .closable],
        backing: .buffered, defer: false)
      w.isReleasedWhenClosed = false
      w.title = tr("Klipper Vista Settings", "Ajustes de Klipper Vista")
      w.contentView = NSHostingView(
        rootView: SettingsView(
          c: m.config, initial: m.config, hasKey: hasKey,
          apply: { config, key in
            self.key = key
            if self.m.config.server != config.server { self.monitor = PrintMonitor() }
            self.m.demo = false
            self.m.config = config
            self.restart()
          }, close: { [weak w] in w?.close() }))
      w.level = .floating
      w.center()
      editor = w
      NotificationCenter.default.addObserver(
        self, selector: #selector(editorClosed), name: NSWindow.willCloseNotification, object: w)
    }
    NSApp.activate(ignoringOtherApps: true)
    editor?.makeKeyAndOrderFront(nil)
  }
  @objc func editorClosed(_ note: Notification) {
    NotificationCenter.default.removeObserver(
      self, name: NSWindow.willCloseNotification, object: note.object)
    editor = nil
  }
  func popup() { menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ name: String, _ action: Selector, _ checked: Bool = false) {
      let i = menu.addItem(withTitle: name, action: action, keyEquivalent: "")
      i.target = self
      i.state = checked ? .on : .off
    }
    add(
      panel.isVisible ? tr("Hide Camera", "Ocultar cámara") : tr("Show Camera", "Mostrar cámara"),
      #selector(toggle))
    add(tr("Always on Top", "Siempre encima"), #selector(pin), m.pinned)
    add(tr("Hide When Idle", "Ocultar sin impresión"), #selector(auto), autoHide)
    menu.addItem(.separator())
    add(tr("Compact mode", "Modo compacto"), #selector(compactMode), m.compact)
    add(tr("Small", "Pequeño"), #selector(small), m.width == 280)
    add(tr("Medium", "Mediano"), #selector(medium), m.width == 336)
    add(tr("Large", "Grande"), #selector(large), m.width == 448)
    menu.addItem(.separator())
    add(tr("Demo mode", "Modo de demostración"), #selector(demoMode), m.demo)
    add(tr("Settings…", "Ajustes…"), #selector(settings))
    add(tr("Open Web Interface", "Abrir panel web"), #selector(openWeb))
    add(tr("Reconnect", "Reconectar"), #selector(reconnect))
    if (m.demo || !m.config.server.isEmpty) && !m.shutdown && !m.stopping {
      menu.addItem(.separator())
      add(
        m.demo
          ? tr("Simulate stop…", "Simular parada…")
          : tr("Emergency stop…", "Parada de emergencia…"), #selector(emergencyStop))
      menu.addItem(.separator())
    }
    add(
      tr("Open at Login", "Abrir al iniciar sesión"), #selector(login),
      SMAppService.mainApp.status == .enabled)
    menu.addItem(.separator())
    add(tr("Quit Klipper Vista", "Salir de Klipper Vista"), #selector(quit))
  }
  @objc func toggle() {
    hidden = panel.isVisible
    if !hidden && autoHide && !m.active {
      autoHide = false
      prefs.set(false, forKey: "autoHide")
    }
    show()
  }
  @objc func pin() {
    m.pinned.toggle()
    prefs.set(m.pinned, forKey: "pin")
    show()
  }
  @objc func auto() {
    autoHide.toggle()
    hidden = false
    prefs.set(autoHide, forKey: "autoHide")
    show()
  }
  @objc func openWeb() {
    if m.demo { return }
    guard !m.config.server.isEmpty else {
      settings()
      return
    }
    NSWorkspace.shared.open(m.config.dashboard)
  }
  @objc func reconnect() {
    last = .distantPast
    camera()
    poll()
  }
  @objc func login() {
    do {
      let service = SMAppService.mainApp
      if service.status == .enabled {
        try service.unregister()
      } else if service.status == .requiresApproval {
        SMAppService.openSystemSettingsLoginItems()
      } else {
        try service.register()
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
      }
    } catch { NSAlert(error: error).runModal() }
  }
  @objc func quit() { NSApp.terminate(nil) }
}
let app = NSApplication.shared
let controller = Controller()
app.delegate = controller
app.run()
