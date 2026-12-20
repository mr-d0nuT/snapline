import AppKit
import SnaplineCore
import SwiftUI

struct WorkspaceWindowView: View {
    @ObservedObject var model: SnaplineAppModel

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 260)
        } detail: {
            VStack(spacing: 0) {
                toolbar
                Divider()
                detailContent
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    if !model.selectedIDs.isEmpty {
                        batchActionBar
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if let toast = model.statusBanner {
                        Text(toast)
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .snapGlass(cornerRadius: 18)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.bottom, 16)
            }
            .animation(.easeOut(duration: 0.18), value: model.statusBanner)
            .animation(.easeOut(duration: 0.18), value: model.selectedIDs)
        }
        .id(model.language)
        .sheet(isPresented: $model.showAddSheet) { AddItemSheet(model: model) }
        .sheet(isPresented: $model.showSettingsSheet) { SettingsSheet(model: model) }
        .sheet(isPresented: $model.showWindowPicker) { WindowPickerSheet(model: model) }
        .sheet(isPresented: $model.showChromeGuide) { ChromeGuideSheet(model: model) }
        .sheet(item: $model.editingItem) { item in EditItemSheet(model: model, item: item) }
        .sheet(item: $model.markupItem) { item in MarkupSheet(model: model, item: item) }
        .sheet(item: $model.trimItem) { item in VideoTrimSheet(model: model, item: item) }
        .alert("Snapline", isPresented: Binding(
            get: { model.errorBanner != nil },
            set: { if !$0 { model.errorBanner = nil } }
        )) {
            Button("OK") { model.errorBanner = nil }
        } message: {
            Text(model.errorBanner ?? "")
        }
        .preferredColorScheme(model.colorScheme)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(SnapTheme.accent)
                    .frame(width: 9, height: 9)
                Text("SNAPLINE")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .tracking(1.6)
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)

            VStack(spacing: 4) {
                ForEach(WorkspaceTab.allCases) { tab in
                    Button {
                        model.selectedTab = tab
                    } label: {
                        HStack {
                            Label(L(tab.label), systemImage: tab.symbol)
                            Spacer()
                            if let count = badgeCount(for: tab), count > 0 {
                                Text("\(count)")
                                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.08), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            model.selectedTab == tab ? SnapTheme.accent.opacity(0.16) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)

            Spacer()

            Divider().padding(.horizontal, 12)

            VStack(alignment: .leading, spacing: 4) {
                Button { model.showWindowPicker = true } label: {
                    Label(L("Capture App Window"), systemImage: "macwindow.badge.plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 4)

                Button { model.showChromeGuide = true } label: {
                    Label(L("Connect Chrome"), systemImage: "puzzlepiece.extension")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 4)

                Button { model.showSettingsSheet = true } label: {
                    Label(L("Settings…"), systemImage: "gearshape")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 4)

                HStack {
                    Button {
                        model.darkAppearance = !(model.darkAppearance ?? false)
                    } label: {
                        Image(systemName: model.darkAppearance == true ? "sun.max.fill" : "moon.fill")
                    }
                    .buttonStyle(.borderless)
                    .help("Toggle Light/Dark theme")

                    Spacer()

                    Button {
                        model.undo()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!model.canUndo)
                    .help("Undo last action")
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search titles, OCR text, tags, notes, URLs…", text: $model.searchQuery)
                    .textFieldStyle(.plain)
                if !model.searchQuery.isEmpty {
                    Button { model.searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .frame(maxWidth: 340)

            Spacer()

            Button(L("Show on Desktop")) { model.onRevealShelf?() }
                .buttonStyle(.bordered)

            Button {
                model.showAddSheet = true
            } label: {
                Label(L("Add"), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(SnapTheme.accent)
            .keyboardShortcut("n", modifiers: .command)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch model.selectedTab {
        case .shelf: shelfPage
        case .list: listPage
        case .archive: archivePage
        case .spike: spikePage
        }
    }

    private var shelfPage: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(ShelfFilter.allCases) { filter in
                    Button(L(filter.label)) { model.activeFilter = filter }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: model.activeFilter == filter ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            model.activeFilter == filter ? SnapTheme.accent.opacity(0.18) : Color.primary.opacity(0.05),
                            in: Capsule()
                        )
                }
                Spacer()
                if !model.filteredActiveItems.isEmpty {
                    Button(L("Archive All")) {
                        model.archive(model.filteredActiveItems.map(\.id))
                    }
                    .buttonStyle(.borderless)
                    Button(L("Delete All"), role: .destructive) {
                        model.delete(model.filteredActiveItems.map(\.id))
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    HorizonLineView(sag: 18)
                        .frame(height: 60)
                        .padding(.top, 12)

                    if model.filteredActiveItems.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "tray")
                                .font(.system(size: 32))
                                .foregroundStyle(.secondary)
                            Text("Drop files, screenshots, links, or click + Add")
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ForEach(model.filteredActiveItems) { item in
                            let cx = geo.size.width * item.layout.x
                            let cy = ShelfGeometry.lineY(atX: cx, totalWidth: geo.size.width, baseTop: 24, maxSag: 18)
                            ShelfItemCard(item: item, model: model, compact: false, containerWidth: geo.size.width)
                                .position(x: cx, y: cy + 118)
                                .zIndex(model.draggingItemID == item.id ? 100_000 : Double(item.layout.zOrder))
                        }
                    }
                }
                .contentShape(Rectangle())
                .onDrop(of: [.fileURL, .image, .url, .plainText], isTargeted: nil) { providers in
                    model.acceptDrop(providers)
                }
            }
        }
    }

    private var batchActionBar: some View {
        let ids = Array(model.selectedIDs)
        return HStack(spacing: 10) {
            Text(String(format: L("%d selected"), ids.count))
                .font(.system(size: 12, weight: .bold).monospacedDigit())
            Divider().frame(height: 16)
            Button(L("Select All")) { model.selectAllVisible() }.buttonStyle(.borderless)
            Button(L("Pin")) { model.togglePin(ids, pinned: true) }.buttonStyle(.borderless)
            if !model.tags.isEmpty {
                Menu(L("Tag")) {
                    Button(L("None")) { model.assignTag(nil, to: ids) }
                    Divider()
                    ForEach(model.tags) { tag in
                        Button(tag.name) { model.assignTag(tag.id, to: ids) }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            Button(L("Archive")) { model.archive(ids) }.buttonStyle(.borderedProminent).tint(SnapTheme.accent)
            Button(L("Delete"), role: .destructive) { model.delete(ids) }.buttonStyle(.bordered)
            Button { model.clearSelection() } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .snapGlass(cornerRadius: 20)
    }

    private var listPage: some View {
        List {
            ForEach(model.filteredActiveItems) { item in
                let selected = model.selectedIDs.contains(item.id)
                HStack(spacing: 12) {
                    Button { model.toggleSelection(item.id) } label: {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? SnapTheme.accent : .secondary)
                    }
                    .buttonStyle(.plain)

                    Group {
                        if let img = model.previewImage(for: item) {
                            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                        } else {
                            RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08))
                                .overlay(Image(systemName: "doc").foregroundStyle(.secondary))
                        }
                    }
                    .frame(width: 52, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.title).font(.headline).lineLimit(1)
                            if let tag = model.tag(for: item) {
                                Text(tag.name)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color(rgbHex: tag.colorHex), in: Capsule())
                                    .foregroundStyle(SnapTheme.contrastingInk(for: tag.colorHex))
                            }
                            if let platform = item.meetingPlatform {
                                Text(platform.displayName)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(SnapTheme.accent)
                            }
                        }
                        Text(item.displayDomain ?? (item.body.isEmpty ? item.kind.rawValue.capitalized : item.body))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if [.screenshot, .image, .appWindow].contains(item.kind), model.previewImage(for: item) != nil {
                        Button(L("Markup")) { model.markupItem = item }.buttonStyle(.bordered)
                    }
                    if item.kind == .recording, item.fileURL != nil {
                        Button(L("Trim Video")) { model.trimItem = item }.buttonStyle(.bordered)
                    }
                    Button(L("Open")) { model.open(item) }.buttonStyle(.bordered)
                    Button(L("Done")) { model.archive([item.id]) }.buttonStyle(.borderedProminent).tint(SnapTheme.accent)
                    Button { model.editingItem = item } label: { Image(systemName: "ellipsis") }.buttonStyle(.borderless)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var archivePage: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Group by", selection: $model.archiveGrouping) {
                    Text(L("Day")).tag(ArchiveGrouping.day)
                    Text(L("Week")).tag(ArchiveGrouping.week)
                    Text(L("Month")).tag(ArchiveGrouping.month)
                    Text(L("Tag")).tag(ArchiveGrouping.tag)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                Spacer()
            }
            .padding(14)

            List {
                ForEach(model.archiveBuckets) { bucket in
                    DisclosureGroup(isExpanded: .constant(true)) {
                        ForEach(bucket.items) { item in
                            HStack(spacing: 10) {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).fontWeight(.medium)
                                    if let done = item.archivedAt {
                                        Text(done.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Button(L("Restore")) { model.restore([item.id]) }.buttonStyle(.bordered)
                                Button(role: .destructive) { model.delete([item.id]) } label: {
                                    Image(systemName: "trash")
                                }.buttonStyle(.borderless)
                            }
                        }
                    } label: {
                        HStack {
                            Text(bucket.title).font(.headline)
                            Text("\(bucket.items.count)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private var spikePage: some View {
        HSplitView {
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [Color(rgbHex: 0x0F172A, opacity: 0.08), Color(rgbHex: 0x0EA5E9, opacity: 0.05)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                Spike3DViewport(
                    items: model.spikedItems,
                    tags: model.tags,
                    onMove: { id, x, y, z in model.moveOnSpike(id, x: x, y: y, z: z) },
                    onScale: { id, scale in model.scaleOnSpike(id, scale: scale) }
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text("DONE SPIKE · \(model.schedule.formattedRange)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                    Text("Drag empty space to orbit · Scroll to zoom · Drag receipts to move")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(14)
            }
            .frame(minWidth: 380)

            List {
                Section("On the Spike (\(model.spikedItems.count))") {
                    ForEach(model.spikedItems) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.title).lineLimit(1).fontWeight(.medium)
                                Spacer()
                                Button("Take off") { model.setSpikeAttached(item.id, attached: false) }
                                    .buttonStyle(.bordered)
                            }
                            Slider(
                                value: Binding(
                                    get: { item.spike.scale },
                                    set: { model.scaleOnSpike(item.id, scale: $0) }
                                ),
                                in: 0.6...1.5
                            )
                        }
                        .padding(.vertical, 3)
                    }
                }
                Section("Off the Spike (\(model.offSpikeItems.count))") {
                    ForEach(model.offSpikeItems) { item in
                        HStack {
                            Text(item.title).lineLimit(1)
                            Spacer()
                            Button("Put back") { model.setSpikeAttached(item.id, attached: true) }
                                .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .frame(minWidth: 260, idealWidth: 300)
        }
    }

    private func badgeCount(for tab: WorkspaceTab) -> Int? {
        switch tab {
        case .shelf, .list: return model.activeItems.count
        case .archive: return model.archivedItems.count
        case .spike: return model.spikedItems.count
        }
    }
}

// MARK: - Sheets

struct AddItemSheet: View {
    @ObservedObject var model: SnaplineAppModel
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var url = ""
    @State private var note = ""
    @State private var hasReminder = false
    @State private var reminderAt = Date().addingTimeInterval(3600)
    @State private var selectedTagID: UUID?

    private var detectedMeeting: MeetingPlatform? { URLSanitizer.detectMeeting(url) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Hang Something New").font(.title3.bold())
            TextField("Title", text: $title).textFieldStyle(.roundedBorder)
            HStack {
                TextField("Optional URL or meeting link (https://…)", text: $url).textFieldStyle(.roundedBorder)
                if let detectedMeeting {
                    Label(detectedMeeting.displayName, systemImage: "video.fill")
                        .font(.caption.bold())
                        .foregroundStyle(SnapTheme.accent)
                }
            }
            TextEditor(text: $note)
                .frame(height: 86)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
            HStack {
                Toggle("Reminder", isOn: $hasReminder)
                if hasReminder {
                    DatePicker("", selection: $reminderAt, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                }
            }
            if !model.tags.isEmpty {
                Picker("Tag", selection: $selectedTagID) {
                    Text("None").tag(UUID?.none)
                    ForEach(model.tags) { tag in
                        Text(tag.name).tag(UUID?.some(tag.id))
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Hang") {
                    model.addNoteOrIdea(
                        title: title,
                        body: note,
                        kind: hasReminder ? .reminder : (url.isEmpty ? .idea : .webPage),
                        urlString: url.isEmpty ? nil : url,
                        reminderAt: hasReminder ? reminderAt : nil,
                        tagID: selectedTagID
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(SnapTheme.accent)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

struct EditItemSheet: View {
    @ObservedObject var model: SnaplineAppModel
    let item: SnapItem
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var bodyText: String
    @State private var tagID: UUID?
    @State private var hasReminder: Bool
    @State private var reminderAt: Date

    init(model: SnaplineAppModel, item: SnapItem) {
        self.model = model
        self.item = item
        _title = State(initialValue: item.title)
        _bodyText = State(initialValue: item.body)
        _tagID = State(initialValue: item.tagID)
        _hasReminder = State(initialValue: item.reminder != nil)
        _reminderAt = State(initialValue: item.reminder?.fireAt ?? Date().addingTimeInterval(3600))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit Item").font(.title3.bold())
            TextField("Title", text: $title).textFieldStyle(.roundedBorder)
            TextEditor(text: $bodyText)
                .frame(height: 110)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
            if !model.tags.isEmpty {
                Picker("Tag", selection: $tagID) {
                    Text("None").tag(UUID?.none)
                    ForEach(model.tags) { tag in Text(tag.name).tag(UUID?.some(tag.id)) }
                }
            }
            HStack {
                Toggle("Reminder", isOn: $hasReminder)
                if hasReminder {
                    DatePicker("", selection: $reminderAt, displayedComponents: [.date, .hourAndMinute]).labelsHidden()
                }
            }
            HStack {
                Button("Mark Done") {
                    model.archive([item.id])
                    dismiss()
                }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    var updated = item
                    updated.title = title
                    updated.body = bodyText
                    updated.tagID = tagID
                    updated.reminder = hasReminder ? ReminderInfo(fireAt: reminderAt) : nil
                    model.updateItem(updated)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(SnapTheme.accent)
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

struct WindowPickerSheet: View {
    @ObservedObject var model: SnaplineAppModel
    @Environment(\.dismiss) private var dismiss
    @State private var windows: [VisibleAppWindow] = []
    @State private var errorMessage: String?
    @State private var loading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Capture App Window").font(.title3.bold())
                Spacer()
                Button("Refresh") { Task { await reload() } }
            }
            if let errorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    Text(errorMessage).foregroundStyle(.secondary)
                    Button("Open Screen Recording Settings") { WindowSnapService.openScreenRecordingSettings() }
                }
            } else if loading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 160)
            } else {
                List(windows) { win in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(win.title).lineLimit(1).fontWeight(.medium)
                            Text(win.appName).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Capture") {
                            Task {
                                do {
                                    let shot = try await WindowSnapService.capture(bundleID: win.bundleID, preferredWindowID: win.windowID)
                                    model.importWindow(shot)
                                    dismiss()
                                } catch {
                                    self.errorMessage = error.localizedDescription
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(SnapTheme.accent)
                    }
                }
                .frame(height: 300)
            }
            HStack {
                Spacer()
                Button("Close") { dismiss() }
            }
        }
        .padding(20)
        .frame(width: 500)
        .task { await reload() }
    }

    private func reload() async {
        loading = true
        errorMessage = nil
        do {
            windows = try await WindowSnapService.listVisibleWindows()
        } catch {
            errorMessage = error.localizedDescription
        }
        loading = false
    }
}

struct ChromeGuideSheet: View {
    @ObservedObject var model: SnaplineAppModel
    @Environment(\.dismiss) private var dismiss
    @State private var installed = false
    @State private var statusMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect Chrome").font(.title3.bold())
            Text("Snapline uses Chrome Native Messaging (app.snapline.capture) — no local HTTP server or tracking.")
                .foregroundStyle(.secondary)

            HStack {
                Image(systemName: installed ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(installed ? .green : .secondary)
                Text(installed ? "Native messaging host installed" : "Native host not installed yet")
                Spacer()
                Button("Install Host") {
                    do {
                        try ChromeBridgeService.install(dataDirectory: model.dataDirectory)
                        installed = ChromeBridgeService.isInstalled(dataDirectory: model.dataDirectory)
                        statusMessage = "Host installed successfully."
                    } catch {
                        statusMessage = error.localizedDescription
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(SnapTheme.accent)
            }

            if let extDir = Bundle.main.resourceURL?.appendingPathComponent("ChromeExtension") {
                Button("Show Extension Folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([extDir])
                }
            }

            if let statusMessage {
                Text(statusMessage).font(.caption).foregroundStyle(.secondary)
            }

            Text("Then open chrome://extensions, enable Developer mode, click Load unpacked, and select the ChromeExtension folder.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack { Spacer(); Button("Done") { dismiss() } }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            installed = ChromeBridgeService.isInstalled(dataDirectory: model.dataDirectory)
        }
    }
}

struct SettingsSheet: View {
    @ObservedObject var model: SnaplineAppModel
    @Environment(\.dismiss) private var dismiss

    @State private var draftTags: [TagCategory] = []
    @State private var newTagName = ""
    @State private var newTagColor: UInt32 = 0x0EA5E9
    @State private var startHour = 0
    @State private var endHour = 0
    @State private var endsNextDay = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L("Snapline Settings")).font(.title2.bold())

            GroupBox(L("Language")) {
                Picker(L("Language"), selection: $model.language) {
                    ForEach(SnapLanguage.allCases) { lang in
                        Text(lang.label).tag(lang)
                    }
                }
                .pickerStyle(.segmented)
                .padding(6)
            }

            GroupBox(L("Desktop Shelf")) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(L("Always show shelf on desktop"), isOn: $model.alwaysVisible)
                    HStack {
                        Text(L("Vertical position"))
                        Slider(value: $model.verticalPosition, in: 0...1)
                        Text("\(Int((model.verticalPosition * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
                .padding(6)
            }

            GroupBox(L("Done Spike Workday Window")) {
                HStack(spacing: 16) {
                    Stepper("Start: \(String(format: "%02d:00", startHour))", value: $startHour, in: 0...23)
                    Stepper("End: \(String(format: "%02d:00", endHour))", value: $endHour, in: 0...23)
                    Toggle(L("Next day"), isOn: $endsNextDay)
                }
                .padding(6)
                .onChange(of: startHour) { _, _ in pushSchedule() }
                .onChange(of: endHour) { _, _ in pushSchedule() }
                .onChange(of: endsNextDay) { _, _ in pushSchedule() }
            }

            GroupBox(L("Tags")) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        TextField("New tag name…", text: $newTagName).textFieldStyle(.roundedBorder)
                        Menu {
                            ForEach(SnapTheme.tagPalette, id: \.self) { hex in
                                Button(String(format: "#%06X", hex)) { newTagColor = hex }
                            }
                        } label: {
                            Circle().fill(Color(rgbHex: newTagColor)).frame(width: 20, height: 20)
                        }
                        Button("Add") {
                            let name = newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !name.isEmpty else { return }
                            draftTags.append(TagCategory(name: name, colorHex: newTagColor))
                            model.saveTags(draftTags)
                            newTagName = ""
                        }
                    }
                    ForEach(draftTags) { tag in
                        HStack {
                            Circle().fill(Color(rgbHex: tag.colorHex)).frame(width: 12, height: 12)
                            Text(tag.name)
                            Spacer()
                            Button(role: .destructive) {
                                draftTags.removeAll { $0.id == tag.id }
                                model.saveTags(draftTags)
                            } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .padding(6)
            }

            HStack { Spacer(); Button("Done") { dismiss() }.buttonStyle(.borderedProminent).tint(SnapTheme.accent) }
        }
        .padding(20)
        .frame(width: 540)
        .onAppear {
            draftTags = model.tags
            startHour = model.schedule.startMinute / 60
            endHour = model.schedule.endMinute / 60
            endsNextDay = model.schedule.endsNextDay
        }
    }

    private func pushSchedule() {
        model.updateSchedule(WorkSchedule(startMinute: startHour * 60, endMinute: endHour * 60, endsNextDay: endsNextDay))
    }
}
