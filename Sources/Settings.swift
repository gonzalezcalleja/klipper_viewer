import Security
import SwiftUI

func tr(_ english: String, _ spanish: String) -> String {
  let language = UserDefaults.standard.string(forKey: "language") ?? "system"
  let useSpanish =
    language == "es"
    || (language == "system" && Bundle.preferredLocalizations(from: ["en", "es"]).first == "es")
  return useSpanish ? spanish : english
}

struct Problem: LocalizedError {
  var errorDescription: String?
  init(_ text: String) { errorDescription = text }
}
struct Config: Codable, Equatable {
  var name = tr("3D Printer", "Impresora 3D"), server = "", web = "",
    camera = "/webcam/?action=stream"
  var angle = 0, seconds = 5
  static func load() -> Config {
    guard let data = prefs.data(forKey: "connection"),
      var c = try? JSONDecoder().decode(Self.self, from: data),
      (try? c.validate()) != nil
    else { return Config() }
    return c
  }
  mutating func validate() throws {
    func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    name = trim(name)
    server = trim(server)
    web = trim(web)
    camera = trim(camera)
    while server.hasSuffix("/") { server.removeLast() }
    func valid(_ text: String, _ base: Bool = false) -> Bool {
      guard let u = URLComponents(string: text),
        ["https", "http"].contains(u.scheme?.lowercased() ?? ""),
        let h = u.host, !h.isEmpty, u.user == nil, u.password == nil, u.fragment == nil,
        !text.contains("\\"), !text.contains(where: { $0.isWhitespace }),
        (1...65535).contains(u.port ?? 80), u.url != nil
      else { return false }
      return !base || u.query == nil
    }
    guard !name.isEmpty else {
      throw Problem(tr("Enter a printer name.", "Escribe un nombre para la impresora."))
    }
    guard valid(server, true) else {
      throw Problem(
        tr(
          "Enter a Moonraker base URL starting with http:// or https:// without query parameters.",
          "Usa una URL base de Moonraker con http:// o https://, sin parámetros."))
    }
    guard web.isEmpty || valid(web, true) else {
      throw Problem(tr("Check the web interface URL.", "Revisa la URL del panel web."))
    }
    guard !camera.isEmpty, valid(stream), !camera.hasPrefix("//") else {
      throw Problem(
        tr(
          "Enter an MJPEG URL or a path such as /webcam/?action=stream.",
          "Indica una URL MJPEG o una ruta como /webcam/?action=stream."))
    }
    guard (1...120).contains(seconds) else {
      throw Problem(tr("Invalid refresh interval.", "Intervalo no válido."))
    }
  }
  var stream: String { camera.hasPrefix("/") ? server + camera : camera }
  var dashboard: URL { URL(string: web.isEmpty ? server : web)! }
  func request(_ key: String) -> URLRequest {
    let url = URL(
      string: server
        + "/printer/objects/query?webhooks=state,state_message&print_stats&display_status&extruder=temperature,target&heater_bed=temperature,target&gcode_move=gcode_position"
    )!
    var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
    if !key.isEmpty { r.setValue(key, forHTTPHeaderField: "X-Api-Key") }
    return r
  }
}
enum Vault {
  static func query(_ server: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "app.klippervista.viewer")
        + ".Moonraker",
      kSecAttrAccount as String: server,
    ]
  }
  static func check(_ code: OSStatus) throws {
    if code != errSecSuccess {
      throw Problem(
        tr("Could not access Keychain (\(code)).", "No se pudo acceder al Llavero (\(code))."))
    }
  }
  static func read(_ server: String) throws -> String {
    var q = query(server)
    q[kSecReturnData as String] = true
    var item: CFTypeRef?
    let code = SecItemCopyMatching(q as CFDictionary, &item)
    if code == errSecItemNotFound { return "" }
    try check(code)
    guard let d = item as? Data, let s = String(data: d, encoding: .utf8) else {
      throw Problem(
        tr("Could not read the API key from Keychain.", "Clave ilegible en el Llavero."))
    }
    return s
  }
  static func save(_ key: String, _ server: String) throws {
    var q = query(server)
    if key.isEmpty {
      let code = SecItemDelete(q as CFDictionary)
      if code != errSecItemNotFound { try check(code) }
      return
    }
    let values = [kSecValueData as String: Data(key.utf8)]
    let code = SecItemUpdate(q as CFDictionary, values as CFDictionary)
    if code == errSecItemNotFound {
      q[kSecValueData as String] = Data(key.utf8)
      q[kSecAttrLabel as String] = "Klipper Vista · " + server
      try check(SecItemAdd(q as CFDictionary, nil))
    } else {
      try check(code)
    }
  }
}
final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
let api = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
func statusData(_ data: Data?, _ response: URLResponse?) throws -> Dict {
  let code = (response as? HTTPURLResponse)?.statusCode ?? 0
  if code == 401 || code == 403 {
    throw Problem(tr("Access denied. Check your API key.", "Acceso denegado. Revisa la clave API."))
  }
  guard code == 200 else {
    throw Problem(
      code == 0
        ? tr("Offline", "Sin conexión")
        : tr("Moonraker returned HTTP \(code).", "Moonraker respondió con HTTP \(code)."))
  }
  guard let d = data, let j = (try? JSONSerialization.jsonObject(with: d)) as? Dict,
    let s = (j["result"] as? Dict)?["status"] as? Dict,
    s["print_stats"] != nil || PrintState.read(s) == .shutdown
  else {
    throw Problem(
      tr(
        "Moonraker did not return the printer status.",
        "Moonraker no devolvió el estado de Klipper."))
  }
  return s
}
@MainActor func checkVideo(_ c: Config) async throws {
  let feed = Feed()
  var received = false
  feed.deliver = { _, _ in received = true }
  let task = feed.begin(c.stream)
  defer {
    task.cancel()
    feed.client.invalidateAndCancel()
  }
  for _ in 0..<80 {
    try await Task.sleep(nanoseconds: 100_000_000)
    if received { return }
    if task.state == .completed { break }
  }
  throw Problem(tr("No valid MJPEG frame received.", "No se recibió una imagen MJPEG válida."))
}
struct SettingsView: View {
  @AppStorage("language") var language = "system"
  @AppStorage("alertPhotos") var alertPhotos = true
  @AppStorage("alerts") var alerts = true
  @State var c: Config
  @State var secret = ""
  @State var removeKey = false
  @State var message = ""
  @State var ok = false
  @State var checking = false
  @State var probe: Task<Void, Never>?
  let initial: Config
  let hasKey: Bool
  let apply: (Config, String) -> Void
  let close: () -> Void
  var same: Bool {
    var url = c.server.trimmingCharacters(in: .whitespacesAndNewlines)
    while url.hasSuffix("/") { url.removeLast() }
    return url == initial.server
  }
  func prepared() throws -> (Config, String) {
    var config = c
    try config.validate()
    var key = secret.trimmingCharacters(in: .whitespacesAndNewlines)
    if removeKey {
      key = ""
    } else if key.isEmpty && same && hasKey {
      key = try Vault.read(initial.server)
    }
    guard key.utf8.allSatisfy({ 33...126 ~= $0 }) else {
      throw Problem(
        tr("The API key contains invalid characters.", "La clave contiene caracteres no válidos."))
    }
    return (config, key)
  }
  func save() {
    do {
      let (config, key) = try prepared()
      let data = try JSONEncoder().encode(config)
      if !key.isEmpty && !secret.isEmpty { try Vault.save(key, config.server) }
      if removeKey && same { try Vault.save("", config.server) }
      prefs.set(data, forKey: "connection")
      prefs.set(key.isEmpty ? "" : config.server, forKey: "keyServer")
      apply(config, key)
      close()
    } catch {
      message = error.localizedDescription
      ok = false
    }
  }
  func test() {
    checking = true
    ok = false
    message = tr("Connecting to Moonraker…", "Consultando Moonraker…")
    probe = Task { @MainActor in
      defer { checking = false }
      do {
        let (config, key) = try prepared()
        let (data, response) = try await api.data(for: config.request(key))
        _ = try statusData(data, response)
        message = tr(
          "Connected to Moonraker. Checking camera…", "Moonraker conectado. Comprobando la cámara…")
        do { try await checkVideo(config) } catch {
          throw Problem(
            tr("Connected to Moonraker. Camera error. ", "Moonraker conectado. Cámara: ")
              + error.localizedDescription)
        }
        message = tr(
          "Connected to Moonraker and received video.", "Moonraker conectado y vídeo recibido.")
        ok = true
      } catch { message = error.localizedDescription }
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      Form {
        Picker(tr("Language", "Idioma"), selection: $language) {
          Text(tr("System", "Sistema")).tag("system")
          Text("English").tag("en")
          Text("Español").tag("es")
        }.pickerStyle(.segmented).onChange(of: language) { _, _ in
          message = ""
          if c.name == "3D Printer" || c.name == "Impresora 3D" {
            c.name = tr("3D Printer", "Impresora 3D")
          }
          controller.refreshLanguage()
        }
        Section(tr("Printer", "Impresora")) {
          TextField(tr("Name", "Nombre"), text: $c.name)
          TextField(
            tr("Moonraker URL", "URL de Moonraker"), text: $c.server,
            prompt: Text("http://printer.local")
          )
          .onChange(of: c.server) { _, _ in
            secret = ""
            removeKey = false
          }
          TextField(
            tr("Web interface", "Panel web"), text: $c.web,
            prompt: Text(tr("Same as Moonraker", "Misma URL que Moonraker")))
          SecureField(
            tr("API key", "Clave API"), text: $secret,
            prompt: Text(
              hasKey && same
                ? tr("Saved · type to replace", "Guardada · escribe para sustituir")
                : tr("Optional", "Opcional"))
          ).disabled(removeKey)
          if hasKey && same {
            Toggle(
              tr(
                "Remove the key from Keychain when saving",
                "Eliminar la clave del Llavero al guardar"), isOn: $removeKey)
          }
          Text(
            tr(
              "The key is stored in Keychain for this URL. Use HTTPS to encrypt the connection.",
              "La clave se guarda en el Llavero para esta URL. Usa HTTPS para cifrar la conexión.")
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        Section(tr("Camera", "Cámara")) {
          TextField(tr("MJPEG path or URL", "Ruta o URL MJPEG"), text: $c.camera)
          Picker(tr("Rotation", "Giro"), selection: $c.angle) {
            ForEach([0, 90, 180, 270], id: \.self) { n in Text("\(n)°").tag(n) }
          }.pickerStyle(.segmented)
          Text(
            tr(
              "Paths starting with / are appended to the Moonraker URL. The API key is never sent to the camera.",
              "Las rutas que empiezan por / se añaden a la URL de Moonraker. La cámara no recibe la clave API."
            )
          ).font(.caption).foregroundStyle(.secondary)
        }
        Section(tr("Print status", "Estado de impresión")) {
          HStack {
            Toggle(tr("Status notifications", "Notificaciones de estado"), isOn: $alerts)
              .onChange(of: alerts) { _, on in if on { controller.alerts.start() } }
            Spacer()
            Button(tr("Test alert", "Probar aviso")) { controller.alerts.test() }.disabled(!alerts)
          }
          Toggle(
            tr("Camera photo on completion or error", "Foto de la cámara al finalizar o fallar"),
            isOn: $alertPhotos
          ).disabled(!alerts)
          Stepper(
            tr("Refresh every \(c.seconds) s", "Actualizar cada \(c.seconds) s"), value: $c.seconds,
            in: 1...120)
        }
      }.formStyle(.grouped).disabled(checking)
        .onChange(of: c) { _, _ in message = "" }.onChange(of: secret) { _, _ in message = "" }
        .onChange(of: removeKey) { _, _ in message = "" }
      Divider()
      VStack(alignment: .leading, spacing: 10) {
        if !message.isEmpty {
          Text(message).font(.callout).foregroundStyle(
            checking ? Color.secondary : (ok ? Color.green : Color.red)
          ).fixedSize(horizontal: false, vertical: true)
        }
        HStack {
          if initial.server.isEmpty {
            Button(tr("Demo", "Demo")) { controller.demoMode() }.disabled(checking)
          }
          Button(tr("Test Connection", "Probar conexión"), action: test).disabled(checking)
          if checking { ProgressView().controlSize(.small) }
          Spacer()
          Button(tr("Cancel", "Cancelar")) {
            probe?.cancel()
            close()
          }.keyboardShortcut(.cancelAction)
          Button(tr("Save", "Guardar"), action: save).keyboardShortcut(.defaultAction).disabled(
            checking)
        }
      }.padding(16)
    }.frame(width: 530, height: 718).onDisappear { probe?.cancel() }
  }
}
