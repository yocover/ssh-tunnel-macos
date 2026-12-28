import Darwin
import Foundation

struct PanGPSStatus {
    struct Tunnel {
        var interface: String?
        var address: String?
        var connected = false

        func matches(_ path: GlobalProtectPath) -> Bool {
            connected && interface == path.interface && address == path.address
        }
    }

    private let pid: Int32
    private let startedAt: Date

    static func currentService(in processes: String, executable: String) -> Self? {
        let dates = dateFormatter("EEE MMM d HH:mm:ss yyyy")
        for line in processes.split(whereSeparator: \.isNewline) {
            let fields = line.split(maxSplits: 7, whereSeparator: \.isWhitespace)
            guard fields.count == 8, fields[1] == "0",
                  fields[7].trimmingCharacters(in: .whitespaces) == executable,
                  let pid = Int32(fields[0]), pid > 0,
                  let startedAt = dates.date(from: fields[2...6].joined(separator: " ")) else { continue }
            return Self(pid: pid, startedAt: startedAt)
        }
        return nil
    }

    func status(in log: String, after previous: Tunnel? = nil) -> Tunnel? {
        let dates = Self.dateFormatter("MM/dd/yyyy HH:mm:ss:SSS")
        let source = "\(pid)-T"
        var tunnel = previous
        log.enumerateLines { line, _ in
            guard line.hasPrefix("P"), let separator = line.range(of: "): ") else { return }
            let message = line[separator.upperBound...]
            let interfacePrefix = "pan_generate_conf_interface: "
            let addressPrefix = "tunnel interface got ip "
            let isUp = message == "VPN tunnel is connected."
                || message.hasPrefix("VPN status connected, set tunnel connected event")
            let isDown = message == "VPN tunnel is not connected."
                || message.hasPrefix("ProTunnel: VPN disconnect event")
                || message.hasPrefix("Stop ProcTunnel before disconnect")
                || (message.hasPrefix("ProcessServerPortal: StopThreads") && message.contains("VPN=0,"))
            guard isUp || isDown || message.hasPrefix(interfacePrefix) || message.hasPrefix(addressPrefix) else { return }

            let fields = line[..<separator.lowerBound].dropFirst().split(maxSplits: 3, whereSeparator: \.isWhitespace)
            guard fields.count >= 3, fields[0].hasPrefix(source),
                  let time = dates.date(from: "\(fields[1]) \(fields[2])"), time >= startedAt else { return }

            if isDown {
                tunnel = Tunnel()
            } else if message.hasPrefix(interfacePrefix) {
                let name = message.dropFirst(interfacePrefix.count).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                tunnel = Tunnel(interface: name)
            } else if message.hasPrefix(addressPrefix) {
                let address = message.dropFirst(addressPrefix.count).trimmingCharacters(in: .whitespaces)
                tunnel = Tunnel(interface: tunnel?.interface, address: address)
            } else if tunnel?.interface != nil && tunnel?.address != nil {
                tunnel?.connected = true
            }
        }
        return tunnel
    }

    static func readLog(_ rotation: Int) -> String? {
        let filename = rotation == 0 ? "PanGPS.log" : "PanGPS.\(rotation).log"
        let fd = open("/Library/Logs/PaloAltoNetworks/GlobalProtect/\(filename)", O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == 0,
              info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o022 == 0 else { return nil }
        do {
            let end = try handle.seekToEnd()
            let limit: UInt64 = 8 * 1024 * 1024
            let offset = end > limit ? end - limit : 0
            try handle.seek(toOffset: offset)
            guard let data = try handle.read(upToCount: Int(end - offset)),
                  let lastLine = data.lastIndex(of: 10) else { return "" }
            let start = offset == 0 ? data.startIndex : (data.firstIndex(of: 10) ?? lastLine) + 1
            guard start <= lastLine else { return "" }
            return String(decoding: data[start...lastLine], as: UTF8.self)
        } catch {
            return nil
        }
    }

    private static func dateFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }
}
