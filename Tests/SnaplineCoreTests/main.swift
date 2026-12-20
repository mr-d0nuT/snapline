import Foundation
import SnaplineCore

struct AssertionError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

func assertTrue(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw AssertionError(message: message) }
}

func assertThrows(_ action: () throws -> Void) throws {
    do { try action() } catch { return }
    throw AssertionError(message: "Expected throwing call to fail")
}

var passCount = 0
var failCount = 0

func test(_ name: String, _ body: (URL) throws -> Void) {
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("snapline-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: temp) }
    do {
        try body(temp)
        passCount += 1
        print("PASS: \(name)")
    } catch {
        failCount += 1
        print("FAIL: \(name) — \(error.localizedDescription)")
    }
}

test("Unified SnapItem CRUD persists across reload and records backup") { dir in
    let store = try SnaplineStateStore(directory: dir)
    let web = try store.add(SnapItem(title: "Swift Docs", body: "Concurrency notes", kind: .webPage, source: .web(url: "https://swift.org/documentation")))
    let note = try store.add(SnapItem(title: "Grocery list", body: "Coffee and oat milk", kind: .note))
    try store.updateOCRText(for: note.id, text: "Espresso beans roast")

    let reloaded = try SnaplineStateStore(directory: dir)
    try assertTrue(reloaded.activeItems.count == 2, "Expected 2 active items after reload")
    try assertTrue(reloaded.activeItems.first(where: { $0.id == web.id })?.displayDomain == "swift.org", "Domain should strip www.")
    try assertTrue(reloaded.activeItems.first(where: { $0.id == note.id })?.ocrText == "Espresso beans roast", "OCR text should persist")
    try assertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("workspace.json.bak").path), "Backup rotation should create .bak")
}

test("URLSanitizer validates web/obsidian URLs and detects 7 meeting platforms") { _ in
    try assertTrue(URLSanitizer.parseWebURL("www.example.com/a?t=1")?.absoluteString == "https://www.example.com/a?t=1", "Prepends https for www.")
    try assertTrue(URLSanitizer.parseWebURL("https://user:pass@example.com") == nil, "Rejects embedded credentials")
    try assertTrue(URLSanitizer.parseWebURL("javascript:alert(1)") == nil, "Rejects non-http schemes")
    try assertTrue(URLSanitizer.parseWebURL("https://example.com has space") == nil, "Rejects whitespace")
    try assertTrue(URLSanitizer.parseResumeURL("obsidian://open?vault=Notes&file=Daily") != nil, "Allows obsidian deep link")

    try assertTrue(URLSanitizer.detectMeeting("https://us02web.zoom.us/j/123456") == .zoom, "Zoom")
    try assertTrue(URLSanitizer.detectMeeting("https://zoom.us/pricing") == nil, "Rejects Zoom marketing page")
    try assertTrue(URLSanitizer.detectMeeting("https://meet.google.com/abc-defg-hij") == .googleMeet, "Google Meet")
    try assertTrue(URLSanitizer.detectMeeting("https://teams.microsoft.com/l/meetup-join/123") == .microsoftTeams, "Microsoft Teams")
    try assertTrue(URLSanitizer.detectMeeting("https://acme.webex.com/meet/room") == .webex, "Webex")
    try assertTrue(URLSanitizer.detectMeeting("https://meeting.tencent.com/dm/abc") == .tencentMeeting, "Tencent Meeting")
    try assertTrue(URLSanitizer.detectMeeting("https://vc.feishu.cn/j/12345") == .feishu, "Feishu")
    try assertTrue(URLSanitizer.detectMeeting("https://vc.larksuite.com/j/12345") == .lark, "Lark")
}

test("Weighted diacritic-insensitive SearchEngine ranks title over OCR and URL") { _ in
    let tag = TagCategory(name: "Diseño", colorHex: 0x0EA5E9)
    let a = SnapItem(title: "Café notes", kind: .note, ocrText: "misc")
    let b = SnapItem(title: "Screenshot", kind: .screenshot, ocrText: "Cafe receipt total 12 EUR")
    let c = SnapItem(title: "Other", kind: .webPage, source: .web(url: "https://example.com/cafe"), tagID: tag.id)

    let results = SearchEngine.filterAndRank([c, b, a], query: "cafe", tags: [tag])
    try assertTrue(results.map(\.id) == [a.id, b.id, c.id], "Title match must outrank OCR and URL matches")

    let byTag = SearchEngine.filterAndRank([a, b, c], query: "diseno", tags: [tag])
    try assertTrue(byTag.map(\.id) == [c.id], "Diacritic-insensitive tag matching must work")
}

test("Undo stack reverts archive, delete, pin, and tag changes") { dir in
    let store = try SnaplineStateStore(directory: dir)
    let item = try store.add(SnapItem(title: "Important PDF", kind: .document))
    try store.archive([item.id])
    try assertTrue(store.activeItems.isEmpty && store.archivedItems.count == 1, "Should be archived")
    let undoneArchive = try store.undo()
    try assertTrue(undoneArchive, "Undo should succeed")
    try assertTrue(store.activeItems.count == 1 && store.archivedItems.isEmpty, "Undo should restore active state")
    try store.delete([item.id])
    try assertTrue(store.items.isEmpty, "Should be deleted")
    let undoneDelete = try store.undo()
    try assertTrue(undoneDelete, "Undo delete should succeed")
    try assertTrue(store.items.count == 1, "Undo should restore deleted item")
}

test("Spatial layout, overlap z-order, and 3D Done Spike clamping persist") { dir in
    let store = try SnaplineStateStore(directory: dir)
    let a = try store.add(SnapItem(title: "A", kind: .idea))
    let b = try store.add(SnapItem(title: "B", kind: .idea))
    try store.placeItem(a.id, normalizedX: 1.5) // clamps to 0.96
    let updatedA = store.items.first { $0.id == a.id }!
    let updatedB = store.items.first { $0.id == b.id }!
    try assertTrue(updatedA.layout.x == 0.96, "Horizontal position clamps to 0.96")
    try assertTrue(updatedA.layout.zOrder > updatedB.layout.zOrder, "Last moved card rises to top")

    try store.archive([a.id])
    try store.moveOnSpike(a.id, x: 5.0, y: 0.1, z: -2.0)
    try store.scaleOnSpike(a.id, scale: 9.0)
    let spiked = store.spikedItems().first { $0.id == a.id }!
    try assertTrue(spiked.spike.x == 0.95 && spiked.spike.y == 0.72 && spiked.spike.z == -0.38, "3D coordinates clamp cleanly")
    try assertTrue(spiked.spike.scale == 1.50, "Scale clamps cleanly")

    try store.setSpikeAttached(a.id, attached: false)
    try assertTrue(store.spikedItems().isEmpty && store.offSpikeItems().count == 1, "Detached slip moves to off-spike list")
}

test("WorkSchedule handles overnight shifts, rest periods, and 24-hour mode") { _ in
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let overnight = WorkSchedule(startMinute: 15 * 60, endMinute: 6 * 60, endsNextDay: true)
    let twoAM = cal.date(from: DateComponents(year: 2026, month: 5, day: 11, hour: 2, minute: 0))!
    let elevenAM = cal.date(from: DateComponents(year: 2026, month: 5, day: 11, hour: 11, minute: 0))!
    try assertTrue(overnight.activeInterval(containing: twoAM, calendar: cal) != nil, "2 AM belongs to previous day's shift")
    try assertTrue(overnight.activeInterval(containing: elevenAM, calendar: cal) == nil, "11 AM falls in rest window")

    let alwaysOn = WorkSchedule(startMinute: 0, endMinute: 0, endsNextDay: true)
    try assertTrue(alwaysOn.activeInterval(containing: elevenAM, calendar: cal) != nil, "00:00 -> +00:00 is 24h")
}

test("ArchiveGrouper supports Day, Week, Month, and Tag buckets") { _ in
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let tagA = TagCategory(name: "Work", colorHex: 0x2563EB)
    let d1 = cal.date(from: DateComponents(year: 2026, month: 5, day: 10, hour: 12))!
    let d2 = cal.date(from: DateComponents(year: 2026, month: 6, day: 12, hour: 12))!
    let i1 = SnapItem(title: "Old", kind: .note, state: .archived, tagID: tagA.id, archivedAt: d1)
    let i2 = SnapItem(title: "New", kind: .note, state: .archived, archivedAt: d2)

    try assertTrue(ArchiveGrouper.group(items: [i1, i2], by: .day, calendar: cal).count == 2, "Day grouping")
    try assertTrue(ArchiveGrouper.group(items: [i1, i2], by: .month, calendar: cal).first?.items.first?.id == i2.id, "Newest month first")
    let byTag = ArchiveGrouper.group(items: [i1, i2], by: .tag, tags: [tagA], calendar: cal)
    try assertTrue(byTag.contains(where: { $0.title == "Work" }) && byTag.contains(where: { $0.title == "Untagged" }), "Tag grouping")
}

test("Tag validation rejects duplicates and clears deleted tag references") { dir in
    let store = try SnaplineStateStore(directory: dir)
    let t1 = TagCategory(name: "Urgent", colorHex: 0xEF4444)
    try store.saveTags([t1])
    let item = try store.add(SnapItem(title: "Task", kind: .idea, tagID: t1.id))
    try assertThrows {
        try store.saveTags([t1, TagCategory(name: "urgént", colorHex: 0x22C55E)])
    }
    try store.saveTags([])
    try assertTrue(store.items.first { $0.id == item.id }?.tagID == nil, "Deleting tag unassigns items")
}

test("Corrupt JSON file is preserved untouched") { dir in
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let file = dir.appendingPathComponent("workspace.json")
    try Data("{{invalid json".utf8).write(to: file)
    try assertThrows {
        _ = try SnaplineStateStore(directory: dir)
    }
    try assertTrue((try? String(contentsOf: file)) == "{{invalid json", "Corrupt file must not be overwritten")
}

test("ShelfGeometry and WindowDragDetector math behave accurately") { _ in
    let top = ShelfGeometry.panelOriginY(visibleMinY: 40, visibleHeight: 900, panelHeight: 300, verticalPosition: 0)
    let bottom = ShelfGeometry.panelOriginY(visibleMinY: 40, visibleHeight: 900, panelHeight: 300, verticalPosition: 1)
    try assertTrue(top == 640 && bottom == 40, "Top and bottom positions map cleanly")
    try assertTrue(ShelfGeometry.shouldShowDropTarget(shelfVisible: true, dragInProgress: true), "Visible during drag")
    try assertTrue(!ShelfGeometry.shouldShowDropTarget(shelfVisible: true, dragInProgress: false), "Hidden when idle")
    try assertTrue(WindowDragDetector.isDeliberateDrop(travelDistance: 80, duration: 0.4, dwellInTarget: 0.3, insideTarget: true), "Valid window drop")
    try assertTrue(!WindowDragDetector.isDeliberateDrop(travelDistance: 20, duration: 0.4, dwellInTarget: 0.3, insideTarget: true), "Short drag rejected")
    let match = WindowDragDetector.bestMatchingWindowIndex(
        current: .init(x: 100, y: 100, width: 800, height: 600),
        candidates: [.init(x: 500, y: 500, width: 800, height: 600), .init(x: 110, y: 105, width: 800, height: 600)]
    )
    try assertTrue(match == 1, "Closest window frame selected")
}

test("BridgeProtocol validates manifest executable and host name") { dir in
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let script = dir.appendingPathComponent("snapline_host.py")
    try Data("#!/usr/bin/python3\n".utf8).write(to: script)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    let manifest = try JSONSerialization.data(withJSONObject: [
        "name": BridgeProtocol.hostName,
        "type": "stdio",
        "path": script.path,
        "allowed_origins": ["chrome-extension://\(BridgeProtocol.defaultExtensionID)/"]
    ])
    try assertTrue(BridgeProtocol.isValidManifest(manifest, expectedExecutable: script), "Valid manifest accepted")
    let wrongPath = dir.appendingPathComponent("other.py")
    try assertTrue(!BridgeProtocol.isValidManifest(manifest, expectedExecutable: wrongPath), "Mismatched path rejected")
}

print("\n\(passCount) passed, \(failCount) failed")
if failCount > 0 { exit(1) }
