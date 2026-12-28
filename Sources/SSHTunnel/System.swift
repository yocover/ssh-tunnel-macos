import Darwin
import Foundation

struct GlobalProtectPath: Equatable {
    let address: String
    let interface: String
    let destination: String
}

enum VPNStatus: Equatable {
    case ready(GlobalProtectPath)
    case waiting(String)

    var title: String {
        switch self {
        case .ready: return "GlobalProtect 已连接"
        case .waiting(let reason): return reason
        }
    }
}

struct GlobalProtectCheck {
    typealias CommandRunner = (String, [String]) -> (code: Int32, output: String)?

    private static let servicePath = "/Applications/GlobalProtect.app/Contents/Resources/PanGPS"
    private let runCommand: CommandRunner
    private let interfaceAddress: (String) -> String?
    private let readPanGPSLog: (Int) -> String?

    init(runCommand: @escaping CommandRunner = runLocal,
         interfaceAddress: @escaping (String) -> String? = GlobalProtectCheck.activeIPv4Address,
         readPanGPSLog: @escaping (Int) -> String? = PanGPSStatus.readLog) {
        self.runCommand = runCommand
        self.interfaceAddress = interfaceAddress
        self.readPanGPSLog = readPanGPSLog
    }

    func status(for host: String) -> VPNStatus {
        guard let route = runCommand("/sbin/route", ["-n", "get", "-inet", host]),
              route.code == 0, let target = Self.parseRoute(route.output) else {
            return .waiting("无法查询 SSH 主机的 IPv4 路由")
        }
        guard target.interface.hasPrefix("utun"), let index = UInt32(target.interface.dropFirst(4)),
              index < UInt32.max, let address = interfaceAddress(target.interface) else {
            return .waiting("SSH 主机路由尚未走 GlobalProtect")
        }
        let path = GlobalProtectPath(address: address, interface: target.interface, destination: target.destination)
        let sockets = runCommand("/usr/sbin/netstat", ["-anv", "-p", "kctl"])
        // XNU names a utun interface with its kernel control unit minus one.
        let owner = sockets.flatMap { $0.code == 0 ? Self.socketOwner(ofUnit: index + 1, in: $0.output) : nil }
        if let owner {
            guard owner.name == "PanGPS" else { return .waiting("SSH 主机路由尚未走 GlobalProtect") }
            guard let process = runCommand("/bin/ps", ["-p", String(owner.pid), "-o", "comm="]),
                  process.code == 0,
                  process.output.trimmingCharacters(in: .whitespacesAndNewlines) == Self.servicePath else {
                return .waiting("无法确认 VPN 接口属于 GlobalProtect")
            }
        } else if !matchesPanGPSLog(path) {
            return .waiting("系统未提供 VPN 接口归属，尚未确认 GlobalProtect")
        }
        return .ready(path)
    }

    private func matchesPanGPSLog(_ path: GlobalProtectPath) -> Bool {
        guard let processes = runCommand("/bin/ps", ["-axww", "-o", "pid=,uid=,lstart=,comm="]),
              processes.code == 0,
              let service = PanGPSStatus.currentService(in: processes.output, executable: Self.servicePath),
              let current = readPanGPSLog(0) else { return false }
        if service.status(in: current)?.matches(path) == true { return true }
        guard let previous = readPanGPSLog(1) else { return false }
        return service.status(in: current, after: service.status(in: previous))?.matches(path) == true
    }

    private static func parseRoute(_ output: String) -> (interface: String, destination: String)? {
        var interface: String?
        var destination: String?
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            if fields.count == 2, fields[0] == "interface:" { interface = String(fields[1]) }
            if fields.count == 3, fields[0] == "route", fields[1] == "to:" { destination = String(fields[2]) }
            if fields.first == "flags:" && (line.contains("REJECT") || line.contains("BLACKHOLE")) { return nil }
        }
        var ipv4 = in_addr()
        guard let destination, inet_pton(AF_INET, destination, &ipv4) == 1, let interface else { return nil }
        return (interface, destination)
    }

    private static func socketOwner(ofUnit unit: UInt32, in output: String) -> (name: Substring, pid: Int32)? {
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count >= 5, fields.first == "kctl", fields.last == "com.apple.net.utun_control",
                  UInt32(fields[fields.count - 3]) == unit else { continue }
            guard let owner = fields.first(where: { $0.contains(":") }),
                  let colon = owner.lastIndex(of: ":"), colon != owner.startIndex,
                  let pid = Int32(owner[owner.index(after: colon)...]), pid > 0 else { return nil }
            return (owner[..<colon], pid)
        }
        return nil
    }

    private static func activeIPv4Address(on interface: String) -> String? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let addresses else { return nil }
        defer { freeifaddrs(addresses) }
        let requiredFlags = UInt32(IFF_UP | IFF_RUNNING | IFF_POINTOPOINT)
        var current: UnsafeMutablePointer<ifaddrs>? = addresses
        while let entry = current?.pointee {
            current = entry.ifa_next
            guard String(cString: entry.ifa_name) == interface,
                  entry.ifa_flags & requiredFlags == requiredFlags,
                  let socketAddress = entry.ifa_addr,
                  socketAddress.pointee.sa_family == AF_INET else { continue }
            var ipv4 = socketAddress.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            if ipv4.s_addr != INADDR_ANY, inet_ntop(AF_INET, &ipv4, &text, socklen_t(text.count)) != nil {
                return String(cString: text)
            }
        }
        return nil
    }
}

func runLocal(_ executable: String, _ arguments: [String]) -> (code: Int32, output: String)? {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.environment = ProcessInfo.processInfo.environment.merging(["LC_ALL": "C"]) { _, value in value }
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
    } catch {
        return nil
    }
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: output, as: UTF8.self))
}

func listening(port: Int, pid: Int32? = nil) -> Bool? {
    var arguments = ["-nP", "-a", "-iTCP:\(port)", "-sTCP:LISTEN", "-Fp"]
    if let pid { arguments += ["-p", String(pid)] }
    guard let result = runLocal("/usr/sbin/lsof", arguments) else { return nil }
    switch result.code {
    case 0: return result.output.split(whereSeparator: \.isNewline).contains { $0.hasPrefix("p") }
    case 1: return false
    default: return nil
    }
}

final class SSHProcess {
    let process = Process()
    private let errors: FileHandle

    init(configuration: TunnelConfiguration, vpn: GlobalProtectPath) throws {
        // Keep stderr readable after SSH exits and let the OS discard it when both handles close.
        var path = Array(FileManager.default.temporaryDirectory.appendingPathComponent("ssh-tunnel.XXXXXX").path.utf8CString)
        let fd = mkstemp(&path)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        errors = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        guard unlink(&path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = configuration.sshArguments(vpn: vpn)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
    }

    func exitMessage() -> String {
        let fallback = "SSH 已退出（\(process.terminationStatus)）"
        guard let end = try? errors.seekToEnd(), end > 0 else { return fallback }
        let limit: UInt64 = 4096
        do {
            try errors.seek(toOffset: end > limit ? end - limit : 0)
            let data = try errors.read(upToCount: Int(limit)) ?? Data()
            let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
            guard let last = lines.last else { return fallback }
            return String(last.prefix(160))
        } catch {
            return fallback
        }
    }

    func stop() {
        guard process.isRunning else { return }
        process.terminate()
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        while process.isRunning && ProcessInfo.processInfo.systemUptime < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        process.waitUntilExit()
    }
}
