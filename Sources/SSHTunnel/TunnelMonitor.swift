import Foundation

struct TunnelStatus: Equatable {
    enum Phase: Equatable {
        case paused, waiting, connecting, connected, portInUse, retrying
    }

    let vpn: VPNStatus
    let phase: Phase
    let message: String?
    var rates: TunnelRates? = nil
}

/// All methods run on the same serial worker queue.
final class TunnelMonitor {
    private struct Session {
        let ssh: SSHProcess
        let vpn: GlobalProtectPath
        let startedAt: TimeInterval
        var connectedAt: TimeInterval?
        var traffic: TunnelTraffic.Sample?
    }

    private(set) var configuration: TunnelConfiguration
    private let checkVPN: (String) -> VPNStatus
    private var session: Session?
    private var retryAt: TimeInterval = 0
    private var retryDelay: TimeInterval = 3
    private var lastError: String?
    private var enabled = true

    init(configuration: TunnelConfiguration, checkVPN: @escaping (String) -> VPNStatus = GlobalProtectCheck().status) {
        self.configuration = configuration
        self.checkVPN = checkVPN
    }

    func setEnabled(_ enabled: Bool) {
        self.enabled = enabled
        if !enabled { stopSession() }
        resetRetry()
    }

    func apply(_ configuration: TunnelConfiguration) {
        guard self.configuration != configuration else { return }
        if !self.configuration.usesSameConnection(as: configuration) {
            stopSession()
            resetRetry()
        }
        session?.traffic = nil
        self.configuration = configuration
    }

    func tick() -> TunnelStatus {
        let vpn = checkVPN(session?.vpn.destination ?? configuration.host)
        guard enabled else { return TunnelStatus(vpn: vpn, phase: .paused, message: nil) }
        guard case .ready(let path) = vpn else {
            stopSession()
            resetRetry()
            return TunnelStatus(vpn: vpn, phase: .waiting, message: nil)
        }

        let now = ProcessInfo.processInfo.systemUptime
        if let current = session {
            if current.vpn != path {
                stopSession()
                resetRetry()
            } else {
                return poll(current, vpn: vpn, now: now)
            }
        }

        guard now >= retryAt else { return TunnelStatus(vpn: vpn, phase: .retrying, message: lastError) }
        switch listening(port: configuration.port) {
        case true?:
            return TunnelStatus(vpn: vpn, phase: .portInUse, message: "端口释放后将自动建立隧道")
        case false?:
            break
        case nil:
            return retry(vpn, now: now, message: "无法确认本地代理端口是否可用")
        }
        guard configuration.hasReadableIdentity else {
            return retry(vpn, now: now, message: "无法读取配置的私钥文件")
        }

        do {
            let ssh = try SSHProcess(configuration: configuration, vpn: path)
            session = Session(ssh: ssh, vpn: path, startedAt: now)
            return TunnelStatus(vpn: vpn, phase: .connecting, message: nil)
        } catch {
            return retry(vpn, now: now, message: error.localizedDescription)
        }
    }

    private func poll(_ current: Session, vpn: VPNStatus, now: TimeInterval) -> TunnelStatus {
        let process = current.ssh.process
        guard process.isRunning else {
            session = nil
            if let connectedAt = current.connectedAt, now - connectedAt >= 60 { resetRetry() }
            return retry(vpn, now: now, message: current.ssh.exitMessage())
        }
        if current.connectedAt != nil
            || (listening(port: configuration.port, pid: process.processIdentifier) == true && process.isRunning) {
            session?.connectedAt = current.connectedAt ?? now
            guard configuration.showsSpeed else {
                return TunnelStatus(vpn: vpn, phase: .connected, message: nil)
            }
            let sample = TunnelTraffic.sample(pid: process.processIdentifier, path: current.vpn)
            session?.traffic = sample
            return TunnelStatus(vpn: vpn, phase: .connected, message: nil, rates: sample?.rates(since: current.traffic))
        }
        if now - current.startedAt >= 20 {
            stopSession()
            return retry(vpn, now: now, message: "SSH 未能在 20 秒内开启 SOCKS 代理")
        }
        return TunnelStatus(vpn: vpn, phase: .connecting, message: nil)
    }

    private func retry(_ vpn: VPNStatus, now: TimeInterval, message: String) -> TunnelStatus {
        lastError = message
        retryAt = now + retryDelay
        retryDelay = min(retryDelay * 2, 60)
        return TunnelStatus(vpn: vpn, phase: .retrying, message: message)
    }

    private func resetRetry() {
        retryAt = 0
        retryDelay = 3
        lastError = nil
    }

    private func stopSession() {
        session?.ssh.stop()
        session = nil
    }
}
