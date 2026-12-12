import Cocoa

if CommandLine.arguments.dropFirst().first == "--test" {
  var bad = 0
  for path in CommandLine.arguments.dropFirst(2) {
    let url = URL(fileURLWithPath: path)
    let native = await !Video().needsPreview(url)
    guard let p = playerCreate(1, 0) else { fatalError("libmpv") }
    defer { playerClose(p) }
    var bytes = [UInt8](repeating: 0, count: 320 * 192 * 4)
    _ = playFile(p, path)
    var count = 0
    for _ in 0..<400 {
      if failed(p) != 0 { break }
      if frame(p, 320, 192, &bytes, 0) != 0 && bytes.contains(where: { $0 > 10 }) { count += 1 }
      if count >= 3 && number(p, "time-pos") > 0.12 { break }
      usleep(10000)
    }
    print(native ? "native" : "mpv", count, number(p, "time-pos"), url.lastPathComponent)
    if count < 3 || number(p, "time-pos") <= 0.12 { bad += 1 }
  }
  exit(Int32(bad))
}

let app = NSApplication.shared
let controller = Controller()
app.delegate = controller
app.setActivationPolicy(.accessory)
func runApp() { NSApp.run() }
runApp()
