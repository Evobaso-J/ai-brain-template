import AppKit
import Foundation

// MARK: - IPC Models & Validation

private struct FieldSpec: Decodable {
    let name: String
    let label: String
    let placeholder: String?
    let secret: Bool?
}

private struct SecretRequest: Decodable {
    let label: String
    let reason: String
    let placeholder: String?
    let url: String?
    let fields: [FieldSpec]?
}

private struct ValidatedField {
    let name: String
    let label: String
    let placeholder: String?
    let isSecret: Bool
}

private struct ValidatedRequest {
    let label: String
    let reason: String
    let placeholder: String?
    let validURL: URL?
    let fields: [ValidatedField]?
}

private struct SingleSaveResponse: Encodable {
    let action: String
    let value: String
}

private struct MultiSaveResponse: Encodable {
    let action: String
    let values: [String: String]
}

private struct DeclineResponse: Encodable {
    let action: String
}

private func writeStderr(_ message: String) {
    if let data = (message + "\n").data(using: .utf8) {
        try? FileHandle.standardError.write(contentsOf: data)
    }
}

private func writeStdoutJSON<T: Encodable>(_ payload: T) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    guard var data = try? encoder.encode(payload) else {
        return
    }
    data.append(0x0A)
    try? FileHandle.standardOutput.write(contentsOf: data)
    fflush(stdout)
}

private func trimmedNonEmpty(_ raw: String?) -> String? {
    guard let raw else { return nil }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

private func parseValidHTTPURL(_ rawURL: String?) -> URL? {
    guard let trimmed = trimmedNonEmpty(rawURL) else { return nil }
    guard !trimmed.contains("\r"),
          !trimmed.contains("\n"),
          let parsed = URL(string: trimmed),
          let scheme = parsed.scheme?.lowercased(),
          scheme == "http" || scheme == "https",
          let host = parsed.host,
          !host.isEmpty
    else {
        return nil
    }
    return parsed
}

private func readAndValidateRequest() -> ValidatedRequest? {
    let inputData: Data
    do {
        inputData = try FileHandle.standardInput.readToEnd() ?? Data()
    } catch {
        writeStderr("Failed to read request from stdin.")
        return nil
    }

    if inputData.isEmpty {
        writeStderr("Invalid input: empty stdin.")
        return nil
    }

    if let rawString = String(data: inputData, encoding: .utf8),
       rawString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        writeStderr("Invalid input: empty stdin.")
        return nil
    }

    let decoded: SecretRequest
    do {
        decoded = try JSONDecoder().decode(SecretRequest.self, from: inputData)
    } catch {
        writeStderr("Invalid input: malformed JSON or missing required fields.")
        return nil
    }

    guard let label = trimmedNonEmpty(decoded.label) else {
        writeStderr("Invalid request: 'label' must be a non-empty string.")
        return nil
    }
    guard let reason = trimmedNonEmpty(decoded.reason) else {
        writeStderr("Invalid request: 'reason' must be a non-empty string.")
        return nil
    }

    var validatedFields: [ValidatedField]?
    if let rawFields = decoded.fields {
        guard !rawFields.isEmpty else {
            writeStderr("Invalid request: 'fields' must be a non-empty array.")
            return nil
        }

        var seenNames = Set<String>()
        var normalized: [ValidatedField] = []
        normalized.reserveCapacity(rawFields.count)

        for entry in rawFields {
            guard let fieldName = trimmedNonEmpty(entry.name) else {
                writeStderr("Invalid request: every field must have a non-empty 'name'.")
                return nil
            }
            guard seenNames.insert(fieldName).inserted else {
                writeStderr("Invalid request: duplicate field name.")
                return nil
            }
            guard let fieldLabel = trimmedNonEmpty(entry.label) else {
                writeStderr("Invalid request: every field must have a non-empty 'label'.")
                return nil
            }

            normalized.append(
                ValidatedField(
                    name: fieldName,
                    label: fieldLabel,
                    placeholder: trimmedNonEmpty(entry.placeholder),
                    isSecret: entry.secret ?? true
                )
            )
        }
        validatedFields = normalized
    }

    return ValidatedRequest(
        label: label,
        reason: reason,
        placeholder: trimmedNonEmpty(decoded.placeholder),
        validURL: parseValidHTTPURL(decoded.url),
        fields: validatedFields
    )
}

// MARK: - Signal Handling

private let signalQueue = DispatchQueue(label: "ai-brain.secret-prompt.signals")

private func installSignalHandlers() -> [DispatchSourceSignal] {
    let specs: [(Int32, Int32)] = [
        (SIGTERM, 143),
        (SIGINT, 130),
    ]
    var sources: [DispatchSourceSignal] = []
    sources.reserveCapacity(specs.count)

    for (sig, exitCode) in specs {
        signal(sig, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: sig, queue: signalQueue)
        source.setEventHandler {
            _exit(exitCode)
        }
        source.resume()
        sources.append(source)
    }

    return sources
}

// MARK: - AppKit Floating Dialog

private final class PromptPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

private final class SecretPromptAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate {
    private let request: ValidatedRequest
    private var panel: PromptPanel!
    private var inputEntries: [(name: String, field: NSTextField)] = []
    private var saveButton: NSButton!
    private var declineButton: NSButton!
    private var hasResponded = false

    private static let panelWidth: CGFloat = 440
    private static let outerPadding: CGFloat = 20
    private static let contentWidth: CGFloat = panelWidth - (outerPadding * 2)

    init(request: ValidatedRequest) {
        self.request = request
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = buildMainMenu()
        buildPanel()
        centerPanelOnMainScreen()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        if let firstField = inputEntries.first?.field {
            panel.makeFirstResponder(firstField)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        emitDeclineIfNeeded()
    }

    func windowWillClose(_ notification: Notification) {
        declineAndExit()
    }

    // MARK: - Menu Setup

    private func buildMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        // Application menu (Cmd+Q)
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "Quit Secret Request",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File menu (Cmd+W -> close window -> decline)
        let fileMenuItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(
            withTitle: "Close",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // Edit menu (standard clipboard and undo shortcuts for headless accessory apps)
        let editMenuItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        return mainMenu
    }

    // MARK: - UI Construction

    private func buildPanel() {
        let newPanel = PromptPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.panelWidth, height: 220),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        newPanel.title = "Secret Request"
        newPanel.level = .floating
        newPanel.isFloatingPanel = true
        // NSPanel defaults to true; with .accessory policy (no Dock/Cmd+Tab) a hidden panel is unreachable.
        newPanel.hidesOnDeactivate = false
        newPanel.becomesKeyOnlyIfNeeded = false
        newPanel.isReleasedWhenClosed = false
        newPanel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        newPanel.autorecalculatesKeyViewLoop = false
        newPanel.delegate = self
        newPanel.onCancel = { [weak self] in
            self?.declineAndExit()
        }
        self.panel = newPanel

        guard let contentView = newPanel.contentView else { return }

        let rootStack = NSStackView()
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 12
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(rootStack)

        NSLayoutConstraint.activate([
            contentView.widthAnchor.constraint(equalToConstant: Self.panelWidth),
            rootStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Self.outerPadding),
            rootStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Self.outerPadding),
            rootStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Self.outerPadding),
            rootStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Self.outerPadding),
        ])

        // 1. Header row: lock.fill SF Symbol + bold label
        let headerRow = buildHeaderRow()
        rootStack.addArrangedSubview(headerRow)
        headerRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true

        // 2. Wrapped reason text
        let reasonLabel = makeWrappingLabel(
            text: request.reason,
            font: NSFont.systemFont(ofSize: 13),
            color: .secondaryLabelColor
        )
        rootStack.addArrangedSubview(reasonLabel)
        reasonLabel.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true

        // 3. Input rows (single-field vs multi-field)
        let inputsView = buildInputRows()
        rootStack.addArrangedSubview(inputsView)
        inputsView.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true

        // 4. Security reassurance note
        let noteLabel = makeWrappingLabel(
            text: "Saved to a private 0600 file (~24h). Never added to chat history.",
            font: NSFont.systemFont(ofSize: 11),
            color: .secondaryLabelColor
        )
        rootStack.addArrangedSubview(noteLabel)
        noteLabel.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true
        rootStack.setCustomSpacing(16, after: noteLabel)

        // 5. Footer button bar
        let footerRow = buildFooterRow()
        rootStack.addArrangedSubview(footerRow)
        footerRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor).isActive = true

        // Wire key view loop smoothly across input fields and back
        if !inputEntries.isEmpty {
            for index in inputEntries.indices {
                let nextIndex = (index + 1) % inputEntries.count
                inputEntries[index].field.nextKeyView = inputEntries[nextIndex].field
            }
            newPanel.initialFirstResponder = inputEntries[0].field
        }

        newPanel.layoutIfNeeded()
        let fittingSize = contentView.fittingSize
        if fittingSize.height > 0 {
            newPanel.setContentSize(NSSize(width: Self.panelWidth, height: fittingSize.height))
            newPanel.layoutIfNeeded()
        }
    }

    private func buildHeaderRow() -> NSStackView {
        let iconView = NSImageView()
        iconView.translatesAutoresizingMaskIntoConstraints = false
        if let lockImage = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "Secret") {
            let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            iconView.image = lockImage.withSymbolConfiguration(config) ?? lockImage
        }
        iconView.contentTintColor = .controlAccentColor
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setContentCompressionResistancePriority(.required, for: .horizontal)

        let titleLabel = NSTextField(wrappingLabelWithString: request.label)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.textColor = .labelColor
        titleLabel.maximumNumberOfLines = 0
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.preferredMaxLayoutWidth = Self.contentWidth - 28

        let headerStack = NSStackView(views: [iconView, titleLabel])
        headerStack.orientation = .horizontal
        headerStack.alignment = .centerY
        headerStack.spacing = 8
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        return headerStack
    }

    private func makeWrappingLabel(text: String, font: NSFont, color: NSColor) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = font
        label.textColor = color
        label.maximumNumberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.preferredMaxLayoutWidth = Self.contentWidth
        return label
    }

    private func buildInputRows() -> NSView {
        if let fields = request.fields {
            let stack = NSStackView()
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 10
            stack.translatesAutoresizingMaskIntoConstraints = false

            for spec in fields {
                let group = NSStackView()
                group.orientation = .vertical
                group.alignment = .leading
                group.spacing = 4
                group.translatesAutoresizingMaskIntoConstraints = false

                let fieldLabel = makeWrappingLabel(
                    text: spec.label,
                    font: NSFont.boldSystemFont(ofSize: 12),
                    color: .labelColor
                )
                let textField = makeInputField(
                    placeholder: spec.placeholder,
                    isSecret: spec.isSecret
                )

                group.addArrangedSubview(fieldLabel)
                group.addArrangedSubview(textField)
                fieldLabel.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
                textField.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true

                stack.addArrangedSubview(group)
                group.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

                inputEntries.append((name: spec.name, field: textField))
            }
            return stack
        }

        let singleField = makeInputField(placeholder: request.placeholder, isSecret: true)
        inputEntries.append((name: "value", field: singleField))
        return singleField
    }

    private func makeInputField(placeholder: String?, isSecret: Bool) -> NSTextField {
        let field: NSTextField = isSecret ? NSSecureTextField() : NSTextField()
        field.translatesAutoresizingMaskIntoConstraints = false
        field.placeholderString = placeholder
        field.font = NSFont.systemFont(ofSize: 13)
        field.bezelStyle = .roundedBezel
        field.isBezeled = true
        field.isEditable = true
        field.isSelectable = true
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        if let cell = field.cell as? NSTextFieldCell {
            cell.usesSingleLineMode = true
            cell.wraps = false
            cell.isScrollable = true
        }
        field.delegate = self
        return field
    }

    private func buildFooterRow() -> NSStackView {
        let footer = NSStackView()
        footer.orientation = .horizontal
        footer.alignment = .centerY
        footer.spacing = 8
        footer.translatesAutoresizingMaskIntoConstraints = false

        if request.validURL != nil {
            let linkButton = NSButton(
                title: "Open link ↗",
                target: self,
                action: #selector(handleOpenLink(_:))
            )
            linkButton.translatesAutoresizingMaskIntoConstraints = false
            linkButton.bezelStyle = .rounded
            linkButton.setContentHuggingPriority(.required, for: .horizontal)
            linkButton.setContentCompressionResistancePriority(.required, for: .horizontal)
            footer.addArrangedSubview(linkButton)
        }

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        footer.addArrangedSubview(spacer)

        let decline = NSButton(
            title: "Decline",
            target: self,
            action: #selector(handleDecline(_:))
        )
        decline.translatesAutoresizingMaskIntoConstraints = false
        decline.bezelStyle = .rounded
        decline.keyEquivalent = "\u{1b}"
        decline.setContentHuggingPriority(.required, for: .horizontal)
        decline.setContentCompressionResistancePriority(.required, for: .horizontal)
        self.declineButton = decline
        footer.addArrangedSubview(decline)

        let save = NSButton(
            title: "Save",
            target: self,
            action: #selector(handleSave(_:))
        )
        save.translatesAutoresizingMaskIntoConstraints = false
        save.bezelStyle = .rounded
        save.keyEquivalent = "\r"
        save.bezelColor = .controlAccentColor
        save.isEnabled = false
        save.setContentHuggingPriority(.required, for: .horizontal)
        save.setContentCompressionResistancePriority(.required, for: .horizontal)
        self.saveButton = save
        footer.addArrangedSubview(save)

        return footer
    }

    private func centerPanelOnMainScreen() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            panel.center()
            return
        }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        let origin = NSPoint(
            x: visible.midX - (size.width / 2),
            y: visible.midY - (size.height / 2)
        )
        panel.setFrameOrigin(origin)
    }

    // MARK: - Validation & Actions

    private func firstEmptyField() -> NSTextField? {
        for entry in inputEntries {
            if trimmedNonEmpty(entry.field.stringValue) == nil {
                return entry.field
            }
        }
        return nil
    }

    private func updateSaveButtonState() {
        saveButton.isEnabled = (firstEmptyField() == nil)
    }

    func controlTextDidChange(_ obj: Notification) {
        updateSaveButtonState()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if let emptyField = firstEmptyField() {
                panel.makeFirstResponder(emptyField)
            } else {
                saveAndExit()
            }
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            declineAndExit()
            return true
        }
        return false
    }

    @objc private func handleOpenLink(_ sender: Any?) {
        guard let validURL = request.validURL else { return }
        NSWorkspace.shared.open(validURL)
    }

    @objc private func handleDecline(_ sender: Any?) {
        declineAndExit()
    }

    @objc private func handleSave(_ sender: Any?) {
        saveAndExit()
    }

    private func saveAndExit() {
        guard !hasResponded else { return }

        if let emptyField = firstEmptyField() {
            updateSaveButtonState()
            panel.makeFirstResponder(emptyField)
            return
        }

        if request.fields != nil {
            var collected: [String: String] = [:]
            collected.reserveCapacity(inputEntries.count)
            for entry in inputEntries {
                guard let trimmed = trimmedNonEmpty(entry.field.stringValue) else {
                    updateSaveButtonState()
                    panel.makeFirstResponder(entry.field)
                    return
                }
                collected[entry.name] = trimmed
            }
            emitAndTerminate(MultiSaveResponse(action: "save", values: collected))
        } else {
            guard let first = inputEntries.first,
                  let trimmed = trimmedNonEmpty(first.field.stringValue)
            else {
                updateSaveButtonState()
                return
            }
            emitAndTerminate(SingleSaveResponse(action: "save", value: trimmed))
        }
    }

    private func emitDeclineIfNeeded() {
        guard !hasResponded else { return }
        hasResponded = true
        writeStdoutJSON(DeclineResponse(action: "decline"))
    }

    private func declineAndExit() {
        emitAndTerminate(DeclineResponse(action: "decline"))
    }

    private func emitAndTerminate<T: Encodable>(_ response: T) {
        guard !hasResponded else { return }
        hasResponded = true
        writeStdoutJSON(response)
        panel.orderOut(nil)
        NSApp.terminate(nil)
    }
}

// MARK: - Entry Point

private func runMain() {
    let signalSources = installSignalHandlers()

    guard let validatedRequest = readAndValidateRequest() else {
        exit(2)
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let delegate = SecretPromptAppDelegate(request: validatedRequest)
    app.delegate = delegate

    withExtendedLifetime((signalSources, delegate)) {
        app.run()
    }
}

runMain()
