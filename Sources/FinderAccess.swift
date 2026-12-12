import Cocoa

func axValue(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
  var v: CFTypeRef?
  AXUIElementCopyAttributeValue(el, name as CFString, &v)
  return v
}
func axList(_ el: AXUIElement, _ name: String) -> [AXUIElement] {
  axValue(el, name) as? [AXUIElement] ?? []
}
func axRect(_ el: AXUIElement) -> CGRect? {
  var p = CGPoint.zero
  var s = CGSize.zero
  guard let pos = axValue(el, "AXPosition"), let size = axValue(el, "AXSize"),
    AXValueGetValue(pos as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s)
  else { return nil }
  return CGRect(origin: p, size: s)
}
func resolveFile(_ el: AXUIElement, _ depth: Int = 2) -> URL? {
  if let ref = axValue(el, "AXURL") as? NSURL, ref.isFileURL, let url = ref.filePathURL,
    !url.path.hasPrefix("/.file/")
  {
    return url
  }
  guard depth > 0 else { return nil }
  for child in axList(el, "AXChildren").prefix(3) {
    if let url = resolveFile(child, depth - 1) { return url }
  }
  return nil
}
func finderView(_ pid: pid_t) -> AXUIElement? {
  let app = AXUIElementCreateApplication(pid)
  AXUIElementSetMessagingTimeout(app, 0.06)
  if let f = axValue(app, "AXFocusedUIElement") {
    let view = f as! AXUIElement
    if let role = axValue(view, "AXRole") as? String,
      ["AXList", "AXOutline", "AXTable", "AXBrowser"].contains(role)
    {
      return view
    }
    if axValue(view, "AXSubrole") as? String != "Quick Look" { return nil }
  }
  guard
    let window = axList(app, "AXWindows").first(where: {
      axValue($0, "AXIdentifier") as? String == "FinderWindow"
    })
  else { return nil }
  func search(_ item: AXUIElement, _ depth: Int) -> AXUIElement? {
    guard depth > 0, let role = axValue(item, "AXRole") as? String else { return nil }
    if ["AXList", "AXOutline", "AXTable", "AXBrowser"].contains(role) { return item }
    guard ["AXWindow", "AXSplitGroup", "AXScrollArea", "AXGroup"].contains(role) else { return nil }
    for c in axList(item, "AXChildren").reversed() {
      if let found = search(c, depth - 1) { return found }
    }
    return nil
  }
  return search(window, 7)
}
func visibleSelection(_ pid: pid_t) -> URL? {
  guard let v = finderView(pid) else { return nil }
  let rows =
    (axValue(v, "AXSelectedChildren") ?? axValue(v, "AXSelectedRows")) as? [AXUIElement] ?? []
  return rows.count == 1 ? resolveFile(rows[0]) : nil
}
