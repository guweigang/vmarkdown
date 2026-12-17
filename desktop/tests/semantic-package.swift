import AppKit
import ApplicationServices

let pid = pid_t(CommandLine.arguments[1])!
let cache = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let model = URL(fileURLWithPath: CommandLine.arguments[3]).resolvingSymlinksInPath()
guard AXIsProcessTrusted(), CGPreflightPostEventAccess() else {
    fatalError("Run the package regression from a macOS GUI session with Accessibility access.")
}
let app = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(app, 0.8)

func attribute(_ node: AXUIElement, _ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(node, name as CFString, &result) == .success ? result : nil
}

func text(_ node: AXUIElement, _ name: String) -> String {
    attribute(node, name) as? String ?? ""
}

func children(_ node: AXUIElement) -> [AXUIElement] {
    let elements = node == app ? kAXWindowsAttribute : kAXChildrenAttribute
    return attribute(node, elements) as? [AXUIElement] ?? []
}

func find(_ node: AXUIElement, _ matches: (AXUIElement) -> Bool) -> AXUIElement? {
    if matches(node) { return node }
    for child in children(node) {
        if let match = find(child, matches) { return match }
    }
    return nil
}

func identified(_ id: String, in root: AXUIElement = app) -> AXUIElement? {
    find(root) { text($0, kAXIdentifierAttribute) == id }
}

func require(_ condition: Bool, _ message: String) {
    if !condition {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

func poll<T>(seconds: Double, _ check: () -> T?) -> T? {
    let deadline = Date().addingTimeInterval(seconds)
    repeat {
        if let result = check() { return result }
        Thread.sleep(forTimeInterval: 0.06)
    } while Date() < deadline
    return nil
}

func waitFor<T>(_ label: String, seconds: Double = 8, _ check: () -> T?) -> T {
    if let result = poll(seconds: seconds, check) { return result }
    fputs("Timed out: \(label)\n", stderr)
    exit(1)
}

func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], globally: Bool = false) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        event.flags = flags
        if globally { event.post(tap: .cghidEventTap) } else { event.postToPid(pid) }
    }
}

func paste(_ value: String, untilEntered: () -> Bool) -> Bool {
    let board = NSPasteboard.general
    let previous = board.pasteboardItems?.map { item in
        item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
    } ?? []
    board.clearContents()
    board.setString(value, forType: .string)
    let change = board.changeCount
    defer {
        if board.changeCount == change {
            board.clearContents()
            board.writeObjects(previous.map { types in
                let item = NSPasteboardItem()
                for (type, data) in types { item.setData(data, forType: type) }
                return item
            })
        }
    }
    key(9, .maskCommand)
    return untilEntered()
}

func click(_ node: AXUIElement) {
    guard let position = attribute(node, kAXPositionAttribute),
          let dimensions = attribute(node, kAXSizeAttribute) else {
        require(false, "Accessibility control has no click frame")
        return
    }
    var origin = CGPoint.zero
    var size = CGSize.zero
    AXValueGetValue(position as! AXValue, .cgPoint, &origin)
    AXValueGetValue(dimensions as! AXValue, .cgSize, &size)
    let point = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
    for kind in [CGEventType.leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }
}

func press(_ node: AXUIElement) {
    let status = AXUIElementPerformAction(node, kAXPressAction as CFString)
    if status != .success && status != .cannotComplete { click(node) }
}

_ = waitFor("fresh app window with the starting document") {
    children(app).first { text($0, kAXTitleAttribute).hasPrefix("Recipes.md") }
}
NSRunningApplication(processIdentifier: pid)?.activate()

let modelPathFile = cache.appendingPathComponent("model-path")
require(!FileManager.default.fileExists(atPath: modelPathFile.path), "model was set before first launch")
key(19, .maskCommand) // Read
key(3, [.maskCommand, .maskShift]) // Search Workspace
_ = waitFor("search panel") { identified("workspace-search-query") }
let mode = waitFor("Semantic Search option") {
    find(app) { node in
        ["Semantic Search", "语义搜索", "workspace-search-semantic"].contains {
            [kAXIdentifierAttribute, kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute]
                .map { text(node, $0) }.contains($0)
        }
    }
}
click(mode)
_ = waitFor("Semantic Search settings action") {
    find(app) { node in
        ["Settings…", "设置…"].contains {
            [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute]
                .map { text(node, $0) }.contains($0)
        }
    }
}
let field = waitFor("query field") { identified("workspace-search-query") }
let query = "Submarine cables carry international internet traffic"
click(field)
_ = waitFor("query field is focused") {
    guard let current = identified("workspace-search-query") else { return nil as Bool? }
    return attribute(current, kAXFocusedAttribute) as? Bool == true ? true : nil
}
key(0, .maskCommand)
let entered = paste(query) {
    poll(seconds: 8) {
        guard let current = identified("workspace-search-query") else { return nil as Bool? }
        return text(current, kAXValueAttribute) == query ? true : nil
    } ?? false
}
require(entered, "the query could not be entered before configuration")

key(43, .maskCommand) // Settings
let choose = waitFor("Choose Model button") { identified("settings-choose-model") }
DispatchQueue.global().async {
    AXUIElementPerformAction(choose, kAXPressAction as CFString)
}
let panel = waitFor("native Open panel") { identified("open-panel") }
key(19, .maskCommand, globally: true) // List view in the native picker
let file = waitFor("GGUF row visible") {
    find(panel) {
        text($0, kAXRoleAttribute) == kAXTextFieldRole && text($0, kAXValueAttribute) == model.lastPathComponent
    }
}
var row = file
while text(row, kAXRoleAttribute) != kAXRowRole {
    guard let parent = attribute(row, kAXParentAttribute) else { fatalError("No GGUF file row") }
    row = parent as! AXUIElement
}
let table = attribute(row, kAXParentAttribute) as! AXUIElement
require(AXUIElementSetAttributeValue(table, kAXSelectedRowsAttribute as CFString, [row] as CFArray) == .success,
        "the GGUF row could not be selected")
require(attribute(row, kAXSelectedAttribute) as? Bool == true, "the GGUF row is not selected")
let open = waitFor("enabled native Open button") {
    guard let button = identified("OKButton", in: panel),
          attribute(button, kAXEnabledAttribute) as? Bool == true else { return nil as AXUIElement? }
    return button
}
press(open)
_ = waitFor("picker closed and selected model persisted") {
    guard identified("open-panel") == nil,
          let saved = try? String(contentsOf: modelPathFile, encoding: .utf8),
          URL(fileURLWithPath: saved).resolvingSymlinksInPath() == model else { return nil as Bool? }
    return true
}
print("PASS: selected the GGUF in the native picker, closed it, and persisted the model.")

key(53) // Leave Settings and return to the retained query
_ = waitFor("the search query survived model setup") {
    guard let field = identified("workspace-search-query") else { return nil as Bool? }
    return text(field, kAXValueAttribute) == query ? true : nil
}
_ = waitFor("footer indexing progress") { identified("semantic-index-progress") }
let snippet = "海底光缆承载全球互联网流量。"
_ = waitFor("top semantic hit from the bundled helper", seconds: 45) {
    guard let results = identified("workspace-search-results"),
          let first = children(results).first(where: { node in
              [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute].contains {
                  text(node, $0).range(of: #"^\d+\s"#, options: .regularExpression) != nil
              }
          }) else { return nil as Bool? }
    return [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute].contains {
        text(first, $0).contains(snippet)
    } ? true : nil
}
key(36) // Open the selected top result
_ = waitFor("jump to the matching Markdown document in Read") {
    guard identified("workspace-search-query") == nil,
          let window = children(app).first(where: { text($0, kAXTitleAttribute).hasPrefix("Optics.md") }),
          let reader = identified("document:component:scroll", in: window) else { return nil as AXUIElement? }
    return find(reader) { text($0, kAXValueAttribute).contains(snippet) }
}
print("PASS: the bundled helper built the index, ran the retained query, and opened the matching Markdown in Read.")
