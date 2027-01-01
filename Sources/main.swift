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
  @Published var eta = "—"
  @Published var progress = 0.0
  @Published var pinned = prefs.bool(forKey: "pin")
  var active = false, known = false, fault = false
  func update(_ s: Dict?) {
    let stats = s?["print_stats"] as? Dict
    let code = PrintState.read(s)?.rawValue ?? ""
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
      return String(format: "%.0f°", t)
    }
    nozzle = temp("extruder")
    bed = temp("heater_bed")
    let p = (s?["display_status"] as? Dict)?["progress"] as? Double ?? 0
    progress = code == "complete" ? 1 : (active ? min(1, max(0, p)) : 0)
    eta = "—"
    if active, p >= 0.01, p <= 1, let elapsed = stats?["print_duration"] as? Double {
      let m = Int(min(999999, max(0, ceil(elapsed * (1 - p) / p / 60))))
      eta = m >= 60 ? "~\(m/60) h \(m%60) min" : "~\(m) min"
    }
  }
}
struct Card: View {
  @AppStorage("language") var language = "system"
  @ObservedObject var m: Model
  let menu: () -> Void
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 7) {
        Image(systemName: "cube.transparent").foregroundStyle(mint)
        Text(m.config.name).lineLimit(1).truncationMode(.tail).font(
          .system(size: 14, weight: .semibold))
        Spacer()
        Circle().fill(m.fault ? .red : (m.active ? mint : .orange)).frame(width: 6, height: 6)
        Text(m.state).fixedSize().font(.system(size: 12, weight: .medium))
        Button(action: menu) {
          Image(systemName: m.pinned ? "pin.fill" : "ellipsis.circle").frame(width: 24, height: 28)
        }.buttonStyle(.plain).help(tr("Klipper Vista options", "Opciones de Klipper Vista"))
      }.padding(.horizontal, 13).frame(height: 40)
      ZStack {
        Color.black
        if let photo = m.photo {
          Image(nsImage: photo).resizable().scaledToFit().frame(
            width: m.config.angle % 180 == 0 ? 336 : 252,
            height: m.config.angle % 180 == 0 ? 252 : 336
          ).rotationEffect(.degrees(Double(m.config.angle)))
        } else {
          Label(tr("Connecting to camera…", "Conectando con la cámara…"), systemImage: "video")
            .foregroundStyle(.secondary)
        }
      }.frame(width: 336, height: 252)
      VStack(spacing: 10) {
        HStack {
          Text(m.file).help(m.file).lineLimit(1).truncationMode(.middle).foregroundStyle(
            .white.opacity(0.82))
          Spacer()
          Text("\(Int((100*m.progress).rounded()))%").bold().foregroundStyle(mint)
        }
        GeometryReader { g in
          Capsule().fill(.white.opacity(0.13)).overlay(alignment: .leading) {
            Capsule().fill(mint).frame(width: g.size.width * m.progress)
          }
        }.frame(height: 4)
        HStack {
          Label(m.nozzle, systemImage: "thermometer.medium").help(tr("Nozzle", "Boquilla"))
          Spacer()
          Label(m.bed, systemImage: "square.stack.3d.up").help(tr("Bed", "Cama"))
          Spacer()
          Label(m.eta, systemImage: "clock").help(
            tr(
              "Estimated time remaining based on print progress",
              "Tiempo restante estimado según el progreso"))
        }.font(.system(size: 13, weight: .medium)).monospacedDigit()
      }.padding(.horizontal, 15).frame(height: 90)
    }.frame(width: 336, height: 382).background(Color(red: 0.075, green: 0.095, blue: 0.12))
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
      if p.y > 342 && p.x > 296 {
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
    bar = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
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
      contentRect: NSMakeRect(0, 0, 336, 382), styleMask: [.borderless, .nonactivatingPanel],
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
      panel.setFrameOrigin(NSPoint(x: r.maxX - 356, y: r.maxY - 402))
    }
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
    if m.config.server.isEmpty { settings() }
    Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in self.camera() }
  }
  func show() {
    guard !m.config.server.isEmpty else {
      settings()
      return
    }
    panel.level =
      m.pinned
      ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    if hidden || (autoHide && m.known && !m.active && !m.fault) {
      panel.orderOut(nil)
    } else {
      panel.orderFrontRegardless()
    }
    camera()
  }
  func camera() {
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
        self.m.update(status)
        if let event = self.monitor.observe(PrintState.read(status)) {
          self.alerts.notify(event, printer: self.m.config.name, status: status)
        }
        if code == 401 || code == 403 { self.m.state = tr("Access denied", "Acceso denegado") }
        self.bar.button?.toolTip = "Klipper Vista · " + self.m.state
        if self.autoHide { self.show() }

      }
    }
    query?.resume()
  }
  func restart() {
    guard !m.config.server.isEmpty else { return }
    alerts.start()
    generation += 1
    query?.cancel()
    busy = false
    timer?.invalidate()
    last = .distantPast
    m.update(nil)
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
        contentRect: NSMakeRect(0, 0, 530, 672), styleMask: [.titled, .closable],
        backing: .buffered, defer: false)
      w.isReleasedWhenClosed = false
      w.title = tr("Klipper Vista Settings", "Ajustes de Klipper Vista")
      w.contentView = NSHostingView(
        rootView: SettingsView(
          c: m.config, initial: m.config, hasKey: hasKey,
          apply: { config, key in
            self.key = key
            if self.m.config.server != config.server { self.monitor = PrintMonitor() }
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
    add(tr("Settings…", "Ajustes…"), #selector(settings))
    add(tr("Open Web Interface", "Abrir panel web"), #selector(openWeb))
    add(tr("Reconnect", "Reconectar"), #selector(reconnect))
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
