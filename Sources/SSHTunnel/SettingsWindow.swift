import AppKit

final class SettingsWindowController: NSWindowController, NSTextFieldDelegate {
    private let host = NSTextField()
    private let user = NSTextField()
    private let identityPath = NSTextField()
    private let port = NSTextField()
    private let showSpeed = NSButton(checkboxWithTitle: "显示网速", target: nil, action: nil)
    private let preview = NSTextField(wrappingLabelWithString: "")
    private let vpnStatus = NSTextField(labelWithString: "")
    private let tunnelStatus = NSTextField(labelWithString: "")
    private let feedback = NSTextField(labelWithString: "")
    private let save = NSButton(title: "保存并应用", target: nil, action: nil)
    private let originalConfiguration: TunnelConfiguration
    private let onSave: (TunnelConfiguration) throws -> Void

    init(configuration: TunnelConfiguration, onSave: @escaping (TunnelConfiguration) throws -> Void) {
        originalConfiguration = configuration
        self.onSave = onSave
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 548, height: 388),
            styleMask: [.titled, .closable],
            backing: .buffered, defer: false
        )
        window.title = "SSH 设置"
        window.isReleasedWhenClosed = false
        super.init(window: window)

        host.stringValue = configuration.host
        user.stringValue = configuration.user
        identityPath.stringValue = configuration.displayIdentityPath
        port.stringValue = String(configuration.port)
        showSpeed.state = configuration.showsSpeed ? .on : .off
        window.contentView = makeContent()
        window.initialFirstResponder = host
        window.defaultButtonCell = save.cell as? NSButtonCell
        window.center()
        updatePreview()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic window") }

    func displayStatus(vpn: String, tunnel: String) {
        vpnStatus.stringValue = vpn
        tunnelStatus.stringValue = tunnel
    }

    private func makeContent() -> NSView {
        let content = NSView()
        let vpnLabel = label("VPN")
        let tunnelLabel = label("SOCKS5")
        for status in [vpnStatus, tunnelStatus] {
            status.font = .systemFont(ofSize: 12, weight: .medium)
            status.lineBreakMode = .byTruncatingTail
        }
        let statuses = NSGridView(views: [[vpnLabel, vpnStatus], [tunnelLabel, tunnelStatus]])
        statuses.columnSpacing = 12
        statuses.rowSpacing = 5
        statuses.column(at: 0).xPlacement = .leading

        let browse = NSButton(title: "选取…", target: self, action: #selector(chooseIdentity))
        browse.setContentHuggingPriority(.required, for: .horizontal)
        browse.setContentCompressionResistancePriority(.required, for: .horizontal)
        let keyRow = NSStackView(views: [identityPath, browse])
        keyRow.spacing = 8
        let rows: [(String, NSTextField, NSView)] = [
            ("SSH 主机", host, host),
            ("SSH 用户名", user, user),
            ("私钥文件", identityPath, keyRow),
            ("本地端口", port, port)
        ]
        for (title, field, _) in rows {
            field.setAccessibilityLabel(title)
            field.delegate = self
            field.usesSingleLineMode = true
            field.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        }
        let form = NSGridView(views: rows.map { title, _, view in [label(title), view] }
                              + [[label("菜单栏"), showSpeed]])
        form.rowSpacing = 10
        form.columnSpacing = 14
        form.column(at: 0).width = 78
        form.column(at: 0).xPlacement = .leading
        form.column(at: 1).xPlacement = .fill
        form.rowAlignment = .firstBaseline

        let command = makeCommandPreview()
        let separator = NSBox()
        separator.boxType = .separator
        let body = NSStackView(views: [statuses, separator, form, command])
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 16
        body.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(body)
        for view in [statuses, separator, form, command] {
            view.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let versionLabel = label(version.map { "版本 \($0)" } ?? "开发版")
        versionLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        versionLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(versionLabel)

        feedback.font = .systemFont(ofSize: 11)
        feedback.textColor = .systemRed
        feedback.lineBreakMode = .byTruncatingTail
        feedback.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelChanges))
        cancel.keyEquivalent = "\u{1b}"
        save.target = self
        save.action = #selector(saveChanges)
        save.keyEquivalent = "\r"
        let actions = NSStackView(views: [cancel, save])
        actions.spacing = 8
        actions.setHuggingPriority(.required, for: .horizontal)
        actions.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(actions)
        feedback.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(feedback)

        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            body.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 22),
            body.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -22),
            body.bottomAnchor.constraint(lessThanOrEqualTo: actions.topAnchor, constant: -12),
            actions.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            actions.trailingAnchor.constraint(equalTo: body.trailingAnchor),
            versionLabel.leadingAnchor.constraint(equalTo: body.leadingAnchor),
            versionLabel.centerYAnchor.constraint(equalTo: actions.centerYAnchor),
            feedback.leadingAnchor.constraint(equalTo: versionLabel.trailingAnchor, constant: 14),
            feedback.trailingAnchor.constraint(lessThanOrEqualTo: actions.leadingAnchor, constant: -8),
            feedback.centerYAnchor.constraint(equalTo: actions.centerYAnchor)
        ])
        return content
    }

    private func makeCommandPreview() -> NSStackView {
        preview.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        preview.isSelectable = true
        preview.maximumNumberOfLines = 2
        preview.lineBreakMode = .byTruncatingMiddle
        preview.translatesAutoresizingMaskIntoConstraints = false

        let well = NSBox()
        well.boxType = .custom
        well.borderColor = .separatorColor
        well.borderWidth = 1
        well.fillColor = .controlBackgroundColor
        well.cornerRadius = 7
        let interior = NSView()
        well.contentView = interior
        interior.addSubview(preview)
        NSLayoutConstraint.activate([
            well.heightAnchor.constraint(equalToConstant: 44),
            preview.leadingAnchor.constraint(equalTo: interior.leadingAnchor, constant: 8),
            preview.trailingAnchor.constraint(equalTo: interior.trailingAnchor, constant: -8),
            preview.centerYAnchor.constraint(equalTo: interior.centerYAnchor)
        ])

        let section = NSStackView(views: [label("命令预览"), well])
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 6
        well.widthAnchor.constraint(equalTo: section.widthAnchor).isActive = true
        return section
    }

    private func label(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.textColor = .secondaryLabelColor
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.setContentHuggingPriority(.required, for: .horizontal)
        return label
    }

    private func draft() throws -> TunnelConfiguration {
        try TunnelConfiguration(
            host: host.stringValue, user: user.stringValue,
            identityPath: identityPath.stringValue, portText: port.stringValue,
            showsSpeed: showSpeed.state == .on
        )
    }

    func controlTextDidChange(_ obj: Notification) { updatePreview() }

    private func updatePreview() {
        do {
            preview.stringValue = try draft().commandPreview
            feedback.stringValue = ""
            save.isEnabled = true
        } catch {
            preview.stringValue = ""
            feedback.stringValue = error.localizedDescription
            save.isEnabled = false
        }
    }

    @objc private func chooseIdentity() {
        guard let window else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = true
        picker.canChooseDirectories = false
        picker.showsHiddenFiles = true
        picker.prompt = "选取"
        picker.message = "选择 SSH 私钥文件"
        picker.directoryURL = URL(fileURLWithPath: (identityPath.stringValue as NSString).expandingTildeInPath)
            .deletingLastPathComponent()
        picker.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK, let url = picker.url else { return }
            self?.identityPath.stringValue = url.path
            self?.updatePreview()
        }
    }

    @objc private func cancelChanges() { close() }

    @objc private func saveChanges() {
        do {
            let configuration = try draft()
            guard configuration.usesSameConnection(as: originalConfiguration) || configuration.hasReadableIdentity else {
                throw TunnelConfiguration.ValidationError(message: "找不到私钥文件，或当前用户没有读取权限。")
            }
            try onSave(configuration)
            close()
        } catch {
            feedback.stringValue = error.localizedDescription
        }
    }
}
