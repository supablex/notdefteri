import AppKit
import Carbon
import ServiceManagement

// MARK: - Ayarlar

enum Settings {
    static let changed = Notification.Name("NotDefteriAyarlarDegisti")
    private static let defaults = UserDefaults.standard

    static var font: NSFont {
        get {
            let size = defaults.double(forKey: "FontSize")
            if let name = defaults.string(forKey: "FontName"), size > 0, let font = NSFont(name: name, size: size) {
                return font
            }
            return NSFont(name: "Menlo", size: 13) ?? NSFont.userFixedPitchFont(ofSize: 13)!
        }
        set {
            defaults.set(newValue.fontName, forKey: "FontName")
            defaults.set(Double(newValue.pointSize), forKey: "FontSize")
            post()
        }
    }

    static var wordWrap: Bool {
        get { defaults.object(forKey: "WordWrap") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "WordWrap"); post() }
    }

    static var showStatusBar: Bool {
        get { defaults.object(forKey: "ShowStatusBar") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "ShowStatusBar"); post() }
    }

    private static func post() {
        NotificationCenter.default.post(name: changed, object: nil)
    }
}

// MARK: - Kodlama ve satır sonu

enum TextEncoding: String, CaseIterable {
    case utf8, utf8BOM, utf16LE, utf16BE, windows1254, windows1252

    var title: String {
        switch self {
        case .utf8: return "UTF-8"
        case .utf8BOM: return "UTF-8 (BOM ile)"
        case .utf16LE: return "UTF-16 LE"
        case .utf16BE: return "UTF-16 BE"
        case .windows1254: return "Türkçe (Windows-1254)"
        case .windows1252: return "Batı Avrupa (Windows-1252)"
        }
    }

    var shortTitle: String {
        switch self {
        case .utf8: return "UTF-8"
        case .utf8BOM: return "UTF-8 BOM"
        case .utf16LE: return "UTF-16 LE"
        case .utf16BE: return "UTF-16 BE"
        case .windows1254: return "Windows-1254"
        case .windows1252: return "Windows-1252"
        }
    }

    private var bom: [UInt8] {
        switch self {
        case .utf8BOM: return [0xEF, 0xBB, 0xBF]
        case .utf16LE: return [0xFF, 0xFE]
        case .utf16BE: return [0xFE, 0xFF]
        default: return []
        }
    }

    private var stringEncoding: String.Encoding {
        switch self {
        case .utf8, .utf8BOM: return .utf8
        case .utf16LE: return .utf16LittleEndian
        case .utf16BE: return .utf16BigEndian
        case .windows1254:
            return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.windowsLatin5.rawValue)))
        case .windows1252: return .windowsCP1252
        }
    }

    func encode(_ text: String) -> Data? {
        guard let body = text.data(using: stringEncoding, allowLossyConversion: false) else { return nil }
        return Data(bom) + body
    }

    func decode(_ data: Data) -> String? {
        let body = data.starts(with: bom) ? data.dropFirst(bom.count) : data[...]
        return String(data: Data(body), encoding: stringEncoding)
    }

    static func detect(_ data: Data) -> (String, TextEncoding) {
        for encoding in [TextEncoding.utf8BOM, .utf16LE, .utf16BE] where data.starts(with: encoding.bom) {
            if let text = encoding.decode(data) { return (text, encoding) }
        }
        for encoding in [TextEncoding.utf8, .windows1254, .windows1252] {
            if let text = encoding.decode(data) { return (text, encoding) }
        }
        return (String(decoding: data, as: UTF8.self), .utf8)
    }
}

enum LineEnding: String, CaseIterable {
    case lf, crlf, cr

    var title: String {
        switch self {
        case .lf: return "macOS / Unix (LF)"
        case .crlf: return "Windows (CRLF)"
        case .cr: return "Klasik Mac (CR)"
        }
    }

    var shortTitle: String {
        switch self {
        case .lf: return "Unix (LF)"
        case .crlf: return "Windows (CRLF)"
        case .cr: return "Mac (CR)"
        }
    }

    var characters: String {
        switch self {
        case .lf: return "\n"
        case .crlf: return "\r\n"
        case .cr: return "\r"
        }
    }

    static func detect(_ text: NSString) -> LineEnding {
        if text.range(of: "\r\n", options: .literal).location != NSNotFound { return .crlf }
        if text.range(of: "\r", options: .literal).location != NSNotFound { return .cr }
        return .lf
    }

    static func normalize(_ text: NSString) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n", options: .literal, range: NSRange(location: 0, length: text.length))
            .replacingOccurrences(of: "\r", with: "\n", options: .literal)
    }
}

// MARK: - Belge

@objc(TextDocument)
final class TextDocument: NSDocument {
    var encoding: TextEncoding = .utf8
    var lineEnding: LineEnding = .lf
    private var storedText = ""

    private var editor: EditorWindowController? { windowControllers.first as? EditorWindowController }
    private var text: String { editor?.textView.string ?? storedText }

    override class var autosavesInPlace: Bool { false }

    override func makeWindowControllers() {
        addWindowController(EditorWindowController(text: storedText))
        storedText = ""
    }

    override func read(from data: Data, ofType typeName: String) throws {
        let (raw, detected) = TextEncoding.detect(data)
        encoding = detected
        setText(raw)
    }

    private func setText(_ raw: String) {
        let ns = raw as NSString
        lineEnding = LineEnding.detect(ns)
        let normalized = LineEnding.normalize(ns)
        if let editor {
            editor.replaceAllText(normalized)
            undoManager?.removeAllActions()
        } else {
            storedText = normalized
        }
    }

    override func data(ofType typeName: String) throws -> Data {
        let output = lineEnding == .lf ? text : text.replacingOccurrences(of: "\n", with: lineEnding.characters)
        guard let data = encoding.encode(output) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteInapplicableStringEncodingError, userInfo: [
                NSLocalizedDescriptionKey: "Metin \(encoding.title) kodlamasıyla kaydedilemiyor.",
                NSLocalizedRecoverySuggestionErrorKey: "Metinde bu kodlamada olmayan karakterler var. Biçim > Kodlama menüsünden UTF-8'i seçip yeniden kaydedin.",
            ])
        }
        return data
    }

    override func writableTypes(for saveOperation: NSDocument.SaveOperationType) -> [String] {
        var types = super.writableTypes(for: saveOperation)
        if let fileType, !types.contains(fileType) { types.insert(fileType, at: 0) }
        return types
    }

    override var shouldRunSavePanelWithAccessoryView: Bool { false }

    override func prepareSavePanel(_ savePanel: NSSavePanel) -> Bool {
        savePanel.allowsOtherFileTypes = true
        savePanel.isExtensionHidden = false
        return true
    }

    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        let info = printInfo.copy() as! NSPrintInfo
        info.dictionary().addEntries(from: printSettings)
        info.horizontalPagination = .fit
        info.isVerticallyCentered = false
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        view.string = text
        view.font = Settings.font
        view.textColor = .black
        view.backgroundColor = .white
        view.isVerticallyResizable = true
        view.sizeToFit()
        return NSPrintOperation(view: view, printInfo: info)
    }

    @objc func setEncoding(_ sender: NSMenuItem) {
        guard let chosen = TextEncoding(rawValue: sender.representedObject as? String ?? ""), chosen != encoding else { return }
        encoding = chosen
        updateChangeCount(.changeDone)
        editor?.updateStatus()
    }

    @objc func setLineEnding(_ sender: NSMenuItem) {
        guard let chosen = LineEnding(rawValue: sender.representedObject as? String ?? ""), chosen != lineEnding else { return }
        lineEnding = chosen
        updateChangeCount(.changeDone)
        editor?.updateStatus()
    }

    @objc func reopenWithEncoding(_ sender: NSMenuItem) {
        guard let chosen = TextEncoding(rawValue: sender.representedObject as? String ?? ""), let url = fileURL else { return }
        if isDocumentEdited {
            let alert = NSAlert()
            alert.messageText = "Kaydedilmemiş değişiklikler kaybolacak."
            alert.informativeText = "Dosya \(chosen.title) kodlamasıyla diskten yeniden okunacak."
            alert.addButton(withTitle: "Yeniden Aç")
            alert.addButton(withTitle: "Vazgeç")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            guard let decoded = chosen.decode(try Data(contentsOf: url)) else {
                let alert = NSAlert()
                alert.messageText = "Dosya \(chosen.title) kodlamasıyla okunamadı."
                alert.runModal()
                return
            }
            encoding = chosen
            setText(decoded)
            updateChangeCount(.changeCleared)
            editor?.updateStatus()
        } catch {
            presentError(error)
        }
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let value = item.representedObject as? String
        switch item.action {
        case #selector(setEncoding(_:)):
            item.state = value == encoding.rawValue ? .on : .off
            return true
        case #selector(setLineEnding(_:)):
            item.state = value == lineEnding.rawValue ? .on : .off
            return true
        case #selector(reopenWithEncoding(_:)):
            return fileURL != nil
        default:
            return super.validateMenuItem(item)
        }
    }
}

// MARK: - Metin görünümü

final class EditorTextView: NSTextView {
    override func changeFont(_ sender: Any?) {
        Settings.font = NSFontManager.shared.convert(Settings.font)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                         options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return super.performDragOperation(sender) }
        for url in urls {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
        }
        return true
    }
}

// MARK: - Pencere

final class EditorWindowController: NSWindowController, NSTextViewDelegate {
    let textView: EditorTextView
    private let scrollView = NSScrollView()
    private let statusBar = NSView()
    private let positionLabel = NSTextField(labelWithString: "")
    private let infoLabel = NSTextField(labelWithString: "")
    private var statusConstraint: NSLayoutConstraint!
    private var fullConstraint: NSLayoutConstraint!
    private var zoom: CGFloat = 1
    private var statusPending = false

    private static let numberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "tr_TR")
        return formatter
    }()

    init(text: String) {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)
        textView = EditorTextView(frame: .zero, textContainer: container)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 560),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.minSize = NSSize(width: 320, height: 200)
        window.tabbingIdentifier = "NotDefteri"
        window.tabbingMode = .preferred
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.center()
        super.init(window: window)
        shouldCascadeWindows = true
        windowFrameAutosaveName = "NotDefteriPencere"
        addMenuButton(to: window)

        setUpViews()
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        applySettings()
        NotificationCenter.default.addObserver(self, selector: #selector(applySettings), name: Settings.changed, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    // Dock'suz uygulamada menü çubuğu görünmez; menüler bu düğmeden açılır.
    private func addMenuButton(to window: NSWindow) {
        let button = NSButton(image: NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: "Menü")!,
                              target: self, action: #selector(showMainMenu(_:)))
        button.bezelStyle = .texturedRounded
        button.isBordered = false
        button.frame = NSRect(x: 0, y: 0, width: 30, height: 22)
        let container = NSView(frame: button.frame)
        container.addSubview(button)
        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = container
        accessory.layoutAttribute = .trailing
        window.addTitlebarAccessoryViewController(accessory)
    }

    @objc private func showMainMenu(_ sender: NSButton) {
        NSApp.mainMenu?.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    override var document: AnyObject? {
        didSet { updateStatus() }
    }

    private func setUpViews() {
        guard let content = window?.contentView else { return }

        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 4, height: 6)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFontPanel = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.smartInsertDeleteEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.textColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        textView.delegate = self

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        let separator = NSBox()
        separator.boxType = .separator
        for label in [positionLabel, infoLabel] {
            label.font = .systemFont(ofSize: 11)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
        }
        positionLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [separator, positionLabel, infoLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            statusBar.addSubview(view)
        }
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(scrollView)
        content.addSubview(statusBar)

        statusConstraint = scrollView.bottomAnchor.constraint(equalTo: statusBar.topAnchor)
        fullConstraint = scrollView.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: content.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            statusBar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 22),
            separator.topAnchor.constraint(equalTo: statusBar.topAnchor),
            separator.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor),
            positionLabel.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor, constant: 10),
            positionLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor, constant: 1),
            infoLabel.leadingAnchor.constraint(greaterThanOrEqualTo: positionLabel.trailingAnchor, constant: 16),
            infoLabel.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor, constant: -10),
            infoLabel.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor, constant: 1),
        ])
    }

    @objc private func applySettings() {
        applyFont()
        applyWrap(Settings.wordWrap)
        let showStatus = Settings.showStatusBar
        statusBar.isHidden = !showStatus
        fullConstraint.isActive = !showStatus
        statusConstraint.isActive = showStatus
        updateStatus()
    }

    private func applyFont() {
        let base = Settings.font
        let font = NSFont(descriptor: base.fontDescriptor, size: max(4, (base.pointSize * zoom).rounded())) ?? base
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = []
        paragraph.defaultTabInterval = ("    " as NSString).size(withAttributes: [.font: font]).width
        textView.font = font
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [.font: font, .paragraphStyle: paragraph, .foregroundColor: NSColor.textColor]
        if let storage = textView.textStorage {
            storage.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: storage.length))
        }
    }

    private func applyWrap(_ wrap: Bool) {
        guard let container = textView.textContainer else { return }
        scrollView.hasHorizontalScroller = !wrap
        textView.isHorizontallyResizable = !wrap
        container.widthTracksTextView = wrap
        if wrap {
            let width = scrollView.contentSize.width
            textView.setFrameSize(NSSize(width: width, height: textView.frame.height))
            container.containerSize = NSSize(width: width - 2 * textView.textContainerInset.width,
                                             height: CGFloat.greatestFiniteMagnitude)
        } else {
            container.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
    }

    func replaceAllText(_ text: String) {
        textView.string = text
        applyFont()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
        updateStatus()
    }

    // MARK: Durum çubuğu

    func textDidChange(_ notification: Notification) { scheduleStatus() }
    func textViewDidChangeSelection(_ notification: Notification) { scheduleStatus() }

    private func scheduleStatus() {
        guard !statusPending else { return }
        statusPending = true
        DispatchQueue.main.async { [weak self] in
            self?.statusPending = false
            self?.updateStatus()
        }
    }

    private static func lineAndColumn(in text: NSString, at location: Int) -> (line: Int, column: Int) {
        var line = 1
        var lastNewline = -1
        let chunk = 8192
        var buffer = [unichar](repeating: 0, count: chunk)
        var index = 0
        while index < location {
            let count = min(chunk, location - index)
            text.getCharacters(&buffer, range: NSRange(location: index, length: count))
            for offset in 0..<count where buffer[offset] == 10 {
                line += 1
                lastNewline = index + offset
            }
            index += count
        }
        return (line, location - lastNewline)
    }

    private func format(_ number: Int) -> String {
        Self.numberFormatter.string(from: NSNumber(value: number)) ?? "\(number)"
    }

    func updateStatus() {
        guard !statusBar.isHidden, let document = document as? TextDocument, let storage = textView.textStorage else { return }
        let text = storage.mutableString
        let selection = textView.selectedRange()
        let position = Self.lineAndColumn(in: text, at: min(selection.location, text.length))
        var left = "Satır \(format(position.line)), Sütun \(format(position.column))"
        if selection.length > 0 { left += "    (\(format(selection.length)) karakter seçili)" }
        positionLabel.stringValue = left
        infoLabel.stringValue = [
            "\(format(text.length)) karakter",
            "%\(Int((zoom * 100).rounded()))",
            document.lineEnding.shortTitle,
            document.encoding.shortTitle,
        ].joined(separator: "     ")
    }

    // MARK: Menü eylemleri

    // Sekme çubuğu tek sekmede de görünsün ki "+" düğmesi hep erişilebilir olsun.
    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window, let group = window.tabGroup, !group.isTabBarVisible else { return }
            window.toggleTabBar(nil)
        }
    }

    override func newWindowForTab(_ sender: Any?) {
        NSDocumentController.shared.newDocument(sender)
    }

    private func setZoom(_ value: CGFloat) {
        zoom = min(5, max(0.3, (value * 10).rounded() / 10))
        applyFont()
        updateStatus()
    }

    @objc func zoomInText(_ sender: Any?) { setZoom(zoom + 0.1) }
    @objc func zoomOutText(_ sender: Any?) { setZoom(zoom - 0.1) }
    @objc func resetTextZoom(_ sender: Any?) { setZoom(1) }

    @objc func insertDateTime(_ sender: Any?) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm dd.MM.yyyy"
        textView.insertText(formatter.string(from: Date()), replacementRange: textView.selectedRange())
    }

    @objc func goToLine(_ sender: Any?) {
        guard let window, let storage = textView.textStorage else { return }
        let text = storage.mutableString
        let total = Self.lineAndColumn(in: text, at: text.length).line
        let current = Self.lineAndColumn(in: text, at: min(textView.selectedRange().location, text.length)).line

        let alert = NSAlert()
        alert.messageText = "Satıra Git"
        alert.informativeText = "Satır numarası (1–\(format(total))):"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = "\(current)"
        alert.accessoryView = field
        alert.addButton(withTitle: "Git")
        alert.addButton(withTitle: "Vazgeç")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn,
                  let number = Int(field.stringValue.trimmingCharacters(in: .whitespaces)), number >= 1 else { return }
            var location = 0
            for _ in 1..<min(number, total) {
                let found = text.range(of: "\n", options: .literal,
                                       range: NSRange(location: location, length: text.length - location))
                if found.location == NSNotFound { break }
                location = found.location + 1
            }
            let range = NSRange(location: location, length: 0)
            self.textView.setSelectedRange(range)
            self.textView.scrollRangeToVisible(range)
            window.makeFirstResponder(self.textView)
        }
    }
}

// MARK: - Uygulama

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation, NSMenuDelegate {
    private let recentMenu = NSMenu(title: "Son Kullanılanlar")

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "loginConfigured"), Bundle.main.bundlePath.hasPrefix("/Applications/") {
            defaults.set(true, forKey: "loginConfigured")
            try? SMAppService.mainApp.register()
        }
        HotKey.register(keyCode: UInt32(kVK_ANSI_H), modifiers: UInt32(optionKey)) { [weak self] in self?.toggleFromHotKey() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    // Girişte pencere açmadan arka planda başlar.
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return !(event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem)
    }

    private func toggleFromHotKey() {
        if NSApp.isActive, NSApp.keyWindow?.windowController is EditorWindowController {
            NSApp.hide(nil)
            return
        }
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate(ignoringOtherApps: true)
        // Gizliyken pencereler isVisible=false döner; bu yüzden belgelerden bulunur.
        let editors = NSDocumentController.shared.documents.flatMap(\.windowControllers).compactMap(\.window)
        let found = NSApp.orderedWindows.first { editors.contains($0) } ?? editors.first
        guard let found else { return newTab(nil) }
        let window = found.tabGroup?.selectedWindow ?? found
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    @objc func toggleLogin(_ sender: Any?) {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.presentError(error)
        }
    }

    @objc func newTab(_ sender: Any?) {
        NSDocumentController.shared.newDocument(sender)
    }

    @objc func newWindow(_ sender: Any?) {
        guard let document = try? NSDocumentController.shared.openUntitledDocumentAndDisplay(false) else { return }
        document.makeWindowControllers()
        for controller in document.windowControllers {
            controller.window?.tabbingMode = .disallowed
            controller.showWindow(nil)
            DispatchQueue.main.async { controller.window?.tabbingMode = .preferred }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for url in NSDocumentController.shared.recentDocumentURLs {
            let item = self.item(url.lastPathComponent, #selector(openRecent(_:)))
            item.representedObject = url
            item.toolTip = url.path
            item.image = NSWorkspace.shared.icon(forFile: url.path)
            item.image?.size = NSSize(width: 16, height: 16)
            menu.addItem(item)
        }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }
        menu.addItem(item("Menüyü Temizle", #selector(NSDocumentController.clearRecentDocuments(_:))))
    }

    @objc func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { NSApp.presentError(error) }
        }
    }

    @objc func toggleWordWrap(_ sender: Any?) { Settings.wordWrap.toggle() }
    @objc func toggleStatusBar(_ sender: Any?) { Settings.showStatusBar.toggle() }

    @objc func showFontPanel(_ sender: Any?) {
        NSFontManager.shared.setSelectedFont(Settings.font, isMultiple: false)
        NSFontManager.shared.orderFrontFontPanel(sender)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleWordWrap(_:)): item.state = Settings.wordWrap ? .on : .off
        case #selector(toggleStatusBar(_:)): item.state = Settings.showStatusBar ? .on : .off
        case #selector(toggleLogin(_:)): item.state = SMAppService.mainApp.status == .enabled ? .on : .off
        default: break
        }
        return true
    }

    private func item(_ title: String, _ action: Selector?, _ key: String = "",
                      _ modifiers: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.tag = tag
        return item
    }

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private func buildMenu() -> NSMenu {
        let main = NSMenu()
        recentMenu.delegate = self
        let recentItem = NSMenuItem(title: recentMenu.title, action: nil, keyEquivalent: "")
        recentItem.submenu = recentMenu
        let finder = #selector(NSResponder.performTextFinderAction(_:))
        let encodingItems = { (action: Selector) in
            TextEncoding.allCases.map { encoding -> NSMenuItem in
                let item = self.item(encoding.title, action)
                item.representedObject = encoding.rawValue
                return item
            }
        }
        let lineEndingItems = LineEnding.allCases.map { ending -> NSMenuItem in
            let item = self.item(ending.title, #selector(TextDocument.setLineEnding(_:)))
            item.representedObject = ending.rawValue
            return item
        }

        main.addItem(submenu("Not Defteri", [
            item("Not Defteri Hakkında", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Girişte Başlat", #selector(toggleLogin(_:))),
            .separator(),
            item("Not Defteri'ni Gizle", #selector(NSApplication.hide(_:)), "h"),
            item("Diğerlerini Gizle", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Tümünü Göster", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Not Defteri'nden Çık", #selector(NSApplication.terminate(_:)), "q"),
        ]))

        main.addItem(submenu("Dosya", [
            item("Yeni Sekme", #selector(newTab(_:)), "n"),
            item("Yeni Pencere", #selector(newWindow(_:)), "n", [.command, .shift]),
            item("Aç…", #selector(NSDocumentController.openDocument(_:)), "o"),
            recentItem,
            .separator(),
            item("Kaydet", #selector(NSDocument.save(_:)), "s"),
            item("Farklı Kaydet…", #selector(NSDocument.saveAs(_:)), "s", [.command, .shift]),
            item("Son Kaydedilene Dön", #selector(NSDocument.revertToSaved(_:))),
            .separator(),
            item("Sayfa Yapısı…", #selector(NSDocument.runPageLayout(_:)), "p", [.command, .shift]),
            item("Yazdır…", #selector(NSDocument.printDocument(_:)), "p"),
            .separator(),
            item("Sekmeyi Kapat", #selector(NSWindow.performClose(_:)), "w"),
        ]))

        main.addItem(submenu("Düzen", [
            item("Geri Al", Selector(("undo:")), "z"),
            item("Yinele", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Kes", #selector(NSText.cut(_:)), "x"),
            item("Kopyala", #selector(NSText.copy(_:)), "c"),
            item("Yapıştır", #selector(NSText.paste(_:)), "v"),
            item("Sil", #selector(NSText.delete(_:))),
            .separator(),
            item("Bul…", finder, "f", tag: NSTextFinder.Action.showFindInterface.rawValue),
            item("Değiştir…", finder, "f", [.command, .option], tag: NSTextFinder.Action.showReplaceInterface.rawValue),
            item("Sonrakini Bul", finder, "g", tag: NSTextFinder.Action.nextMatch.rawValue),
            item("Öncekini Bul", finder, "g", [.command, .shift], tag: NSTextFinder.Action.previousMatch.rawValue),
            item("Seçimi Aramada Kullan", finder, "e", tag: NSTextFinder.Action.setSearchString.rawValue),
            item("Satıra Git…", #selector(EditorWindowController.goToLine(_:)), "l"),
            .separator(),
            item("Tümünü Seç", #selector(NSText.selectAll(_:)), "a"),
            item("Saat/Tarih", #selector(EditorWindowController.insertDateTime(_:)),
                 String(UnicodeScalar(UInt16(NSF5FunctionKey))!), []),
        ]))

        main.addItem(submenu("Biçim", [
            item("Sözcük Kaydır", #selector(toggleWordWrap(_:)), "w", [.command, .option]),
            item("Yazı Tipi…", #selector(showFontPanel(_:)), "t", [.command, .option]),
            .separator(),
            submenu("Kodlama", encodingItems(#selector(TextDocument.setEncoding(_:)))),
            submenu("Farklı Kodlamayla Yeniden Aç", encodingItems(#selector(TextDocument.reopenWithEncoding(_:)))),
            submenu("Satır Sonu", lineEndingItems),
        ]))

        main.addItem(submenu("Görünüm", [
            item("Yakınlaştır", #selector(EditorWindowController.zoomInText(_:)), "+"),
            item("Uzaklaştır", #selector(EditorWindowController.zoomOutText(_:)), "-"),
            item("Varsayılan Yakınlaştırma", #selector(EditorWindowController.resetTextZoom(_:)), "0"),
            .separator(),
            item("Durum Çubuğu", #selector(toggleStatusBar(_:))),
        ]))

        let windowMenu = submenu("Pencere", [
            item("Küçült", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Büyüt", #selector(NSWindow.performZoom(_:))),
            .separator(),
            item("Tümünü Öne Getir", #selector(NSApplication.arrangeInFront(_:))),
        ])
        main.addItem(windowMenu)
        NSApp.windowsMenu = windowMenu.submenu
        return main
    }
}

enum HotKey {
    static var handlers: [UInt32: () -> Void] = [:]
    static var refs: [EventHotKeyRef?] = []

    static func register(keyCode: UInt32, modifiers: UInt32, handler: @escaping () -> Void) {
        if handlers.isEmpty {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hotKey = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
                let number = hotKey.id
                DispatchQueue.main.async { HotKey.handlers[number]?() }
                return noErr
            }, 1, &spec, nil, nil)
        }
        let number = UInt32(handlers.count + 1)
        handlers[number] = handler
        var ref: EventHotKeyRef?
        RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: OSType(0x4E_44_48_4B), id: number),
                            GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
