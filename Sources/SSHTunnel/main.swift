import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let worker = DispatchQueue(label: "local.ssh-tunnel.monitor")
    private let monitor: TunnelMonitor
    private var configuration: TunnelConfiguration
    private var timer: DispatchSourceTimer?
    private var statusItem: NSStatusItem?
    private let arrowView = StatusArrowView()
    private var arrowLeading: NSLayoutConstraint?
    private var settings: SettingsWindowController?
    private let vpnItem = NSMenuItem()
    private let tunnelItem = NSMenuItem()
    private let speedItem = NSMenuItem()
    private let detailItem = NSMenuItem()
    private let toggleItem = NSMenuItem()
    private var enabled = true
    private var lastStatus: TunnelStatus?

    init(configuration: TunnelConfiguration) {
        self.configuration = configuration
        monitor = TunnelMonitor(configuration: configuration)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        if let button = item.button {
            button.imagePosition = .imageOnly
            arrowView.image = StatusArtwork.greenArrow
            arrowView.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(arrowView)
            let leading = arrowView.leadingAnchor.constraint(equalTo: button.centerXAnchor)
            arrowLeading = leading
            NSLayoutConstraint.activate([
                leading,
                arrowView.centerYAnchor.constraint(equalTo: button.centerYAnchor),
                arrowView.widthAnchor.constraint(equalToConstant: StatusArtwork.greenArrow.size.width),
                arrowView.heightAnchor.constraint(equalToConstant: StatusArtwork.greenArrow.size.height)
            ])
        }
        updateIndicator(available: false, detail: "正在检查 GlobalProtect")
        let menu = NSMenu()
        menu.autoenablesItems = false

        for row in [vpnItem, tunnelItem, speedItem, detailItem] {
            row.isEnabled = false
            menu.addItem(row)
        }
        vpnItem.title = "正在检查 GlobalProtect"
        tunnelItem.title = "SOCKS5 \(configuration.proxy)"
        detailItem.isHidden = true
        menu.addItem(.separator())

        toggleItem.title = "暂停隧道"
        toggleItem.target = self
        toggleItem.action = #selector(toggleTunnel)
        menu.addItem(toggleItem)
        addAction("复制 SOCKS5 地址", action: #selector(copyProxy), to: menu)
        addAction("SSH 设置…", action: #selector(showSettings), to: menu, shortcut: ",")
        addAction("打开 GlobalProtect", action: #selector(openVPN), to: menu)
        menu.addItem(.separator())
        addAction("退出 SSH 隧道", action: #selector(quit), to: menu, shortcut: "q")
        item.menu = menu

        let timer = DispatchSource.makeTimerSource(queue: worker)
        timer.schedule(deadline: .now(), repeating: .seconds(TunnelConfiguration.healthCheckInterval),
                       leeway: .milliseconds(250))
        timer.setEventHandler { [weak self] in self?.refresh() }
        self.timer = timer
        timer.resume()
    }

    private func addAction(_ title: String, action: Selector, to menu: NSMenu, shortcut: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: shortcut)
        item.target = self
        menu.addItem(item)
    }

    private func refresh() {
        let checkedConfiguration = monitor.configuration
        let status = monitor.tick()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.configuration == checkedConfiguration else { return }
            self.display(status)
        }
    }

    private func display(_ status: TunnelStatus) {
        guard status != lastStatus else { return }
        lastStatus = status
        let label: String
        switch status.phase {
        case .paused: label = "已暂停"
        case .waiting: label = "等待 VPN"
        case .connecting: label = "正在连接"
        case .connected: label = "已连接"
        case .portInUse: label = "端口已占用"
        case .retrying: label = "等待重试"
        }
        vpnItem.title = status.vpn.title
        tunnelItem.title = "\(configuration.proxy) · \(label)"
        settings?.displayStatus(vpn: vpnItem.title, tunnel: tunnelItem.title)
        detailItem.title = status.message ?? ""
        detailItem.isHidden = status.message == nil
        updateIndicator(available: status.phase == .connected, detail: label, rates: status.rates)
    }

    private func updateIndicator(available: Bool, detail: String, rates: TunnelRates? = nil) {
        let showsSpeed = configuration.showsSpeed
        speedItem.isHidden = !showsSpeed || !available
        speedItem.title = "下载 \(rates?.download ?? "—")  ·  上传 \(rates?.upload ?? "—")"
        guard let button = statusItem?.button else { return }
        arrowView.isHidden = !available
        let image = StatusArtwork.image(available: available, showsSpeed: showsSpeed, rates: rates)
        arrowLeading?.constant = -image.size.width / 2
        button.image = image
        let description = available ? "SSH 隧道可用" : "SSH 隧道不可用"
        let speed = speedItem.isHidden ? "" : "\n\(speedItem.title)"
        button.toolTip = "\(description) · \(detail)\(speed)"
        button.setAccessibilityLabel(button.toolTip)
    }

    @objc private func toggleTunnel() {
        enabled.toggle()
        toggleItem.title = enabled ? "暂停隧道" : "启动隧道"
        worker.async { [weak self, enabled] in
            self?.monitor.setEnabled(enabled)
            self?.refresh()
        }
    }

    @objc private func copyProxy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(configuration.proxy, forType: .string)
    }

    @objc private func showSettings() {
        if settings?.window?.isVisible != true {
            settings = SettingsWindowController(configuration: configuration) { [weak self] configuration in
                try self?.apply(configuration)
            }
        }
        settings?.displayStatus(vpn: vpnItem.title, tunnel: tunnelItem.title)
        NSApp.activate(ignoringOtherApps: true)
        settings?.showWindow(self)
        settings?.window?.makeKeyAndOrderFront(self)
    }

    private func apply(_ newConfiguration: TunnelConfiguration) throws {
        guard newConfiguration != configuration else { return }
        try newConfiguration.save()
        let connectionChanged = !configuration.usesSameConnection(as: newConfiguration)
        configuration = newConfiguration
        let previousStatus = lastStatus
        lastStatus = nil
        if connectionChanged {
            vpnItem.title = "正在检查 GlobalProtect"
            tunnelItem.title = "\(configuration.proxy) · 正在应用设置"
            detailItem.isHidden = true
            updateIndicator(available: false, detail: "正在应用设置")
        } else if var status = previousStatus {
            status.rates = nil
            display(status)
        } else {
            updateIndicator(available: false, detail: vpnItem.title)
        }
        worker.async { [weak self] in
            self?.monitor.apply(newConfiguration)
            self?.refresh()
        }
    }

    @objc private func openVPN() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/Applications/GlobalProtect.app"),
                                           configuration: NSWorkspace.OpenConfiguration())
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        timer?.cancel()
        worker.async {
            self.monitor.setEnabled(false)
            DispatchQueue.main.async { sender.reply(toApplicationShouldTerminate: true) }
        }
        return .terminateLater
    }
}

let configuration = TunnelConfiguration.load()
if CommandLine.arguments.dropFirst().first == "--status" {
    let vpn = GlobalProtectCheck().status(for: configuration.host)
    print(vpn.title)
    let occupied = listening(port: configuration.port)
    print("\(configuration.proxy) · " + (occupied.map { $0 ? "端口已占用" : "端口可用" } ?? "端口状态未知"))
} else {
    let application = NSApplication.shared
    let delegate = AppDelegate(configuration: configuration)
    application.setActivationPolicy(.accessory)
    application.delegate = delegate
    application.run()
}
