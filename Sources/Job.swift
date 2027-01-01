import AppKit

struct JobDetails {
  var name = ""
  var metadata: Dict = [:]
  var preview: NSImage?
  var duration: Double? { metadata["estimated_time"] as? Double }

  func layers(_ status: Dict?) -> String {
    let info = (status?["print_stats"] as? Dict)?["info"] as? Dict
    let total = info?["total_layer"] as? Int ?? metadata["layer_count"] as? Int ?? 0
    var current = info?["current_layer"] as? Int ?? 0
    var approximate = false
    if current <= 0, let xyz = (status?["gcode_move"] as? Dict)?["gcode_position"] as? [Double],
      xyz.count >= 3, xyz[2] > 0, let height = metadata["layer_height"] as? Double, height > 0,
      let first = metadata["first_layer_height"] as? Double
    {
      let value = 1 + ((xyz[2] - first) / height).rounded()
      if value >= 1 && value < 1_000_000 {
        current = min(Int(value), total > 0 ? total : Int(value))
        approximate = true
      }
    }
    guard total > 0 || current > 0 else { return "—" }
    let n = current > 0 ? String(current) : "—"
    return (approximate ? "≈" : "") + n + (total > 0 ? "/\(total)" : "")
  }

  static func fetch(name: String, config: Config, key: String) async throws -> JobDetails {
    var parts = URLComponents(string: config.server + "/server/files/metadata")!
    parts.queryItems = [URLQueryItem(name: "filename", value: name)]
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(
      of: "+", with: "%2B")
    var request = config.request(key)
    request.url = parts.url
    let (data, response) = try await api.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
      let root = try JSONSerialization.jsonObject(with: data) as? Dict,
      let meta = root["result"] as? Dict
    else { throw URLError(.badServerResponse) }
    var job = JobDetails(name: name, metadata: meta)
    let images = (meta["thumbnails"] as? [Dict] ?? []).filter {
      (1...2048).contains($0["width"] as? Int ?? 0) && ($0["size"] as? Int ?? 0) < 5_000_000
    }
    guard
      let thumb = images.min(by: {
        abs(($0["width"] as? Int ?? 0) - 300) < abs(($1["width"] as? Int ?? 0) - 300)
      }),
      let path = thumb["relative_path"] as? String
    else { return job }
    let segments = name.split(separator: "/").dropLast() + path.split(separator: "/")[...]
    var url = URL(string: config.server + "/server/files/gcodes")!
    for component in segments {
      guard component != "..", component != ".", !component.contains("\\") else { return job }
      url.appendPathComponent(String(component))
    }
    request.url = url
    if let (bytes, r) = try? await api.data(for: request),
      (r as? HTTPURLResponse)?.statusCode == 200,
      bytes.count < 5_000_000
    {
      job.preview = NSImage(data: bytes)
    }
    return job
  }
}

extension Controller {
  func loadJob(_ status: Dict?) {
    guard !m.demo, let stats = status?["print_stats"] as? Dict else { return }
    let name = stats["filename"] as? String ?? ""
    if name != m.job.name {
      jobTask?.cancel()
      jobTask = nil
      m.job = JobDetails(name: name)
      retryJob = .distantPast
    }
    guard !name.isEmpty, jobTask == nil, m.job.metadata.isEmpty, Date() >= retryJob else { return }
    let id = generation
    let config = m.config
    let secret = key
    retryJob = Date().addingTimeInterval(60)
    jobTask = Task { @MainActor in
      let job = try? await JobDetails.fetch(name: name, config: config, key: secret)
      guard !Task.isCancelled, id == generation, m.job.name == name else { return }
      jobTask = nil
      if let job {
        m.job = job
        m.update(lastStatus)
      }
    }
  }
}
