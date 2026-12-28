import Foundation

struct TunnelRates: Equatable {
    let download: String
    let upload: String

    private static func format(_ bytesPerSecond: Double) -> String {
        let units = ["B/s", "KB/s", "MB/s", "GB/s", "TB/s", "PB/s", "EB/s"]
        var value = bytesPerSecond
        var unit = 0
        while unit < units.count - 1 && value >= 999.95 {
            value /= 1000
            unit += 1
        }
        let precision = unit > 0 && value < 100 ? "%.1f" : "%.0f"
        return "\(String(format: precision, value)) \(units[unit])"
    }

    init(download: Double, upload: Double) {
        self.download = Self.format(download)
        self.upload = Self.format(upload)
    }
}

struct TunnelTraffic {
    struct Sample {
        let socket: String
        let downloaded: UInt64
        let uploaded: UInt64
        let time: TimeInterval

        func rates(since previous: Self?) -> TunnelRates? {
            guard let previous, socket == previous.socket, time > previous.time,
                  downloaded >= previous.downloaded, uploaded >= previous.uploaded else { return nil }
            let elapsed = time - previous.time
            guard elapsed <= Double(TunnelConfiguration.healthCheckInterval * 2) else { return nil }
            return TunnelRates(download: Double(downloaded - previous.downloaded) / elapsed,
                               upload: Double(uploaded - previous.uploaded) / elapsed)
        }
    }

    static func sample(pid: Int32, path: GlobalProtectPath) -> Sample? {
        guard let result = runLocal("/usr/bin/nettop", [
            "-n", "-x", "-m", "tcp", "-p", String(pid), "-L", "1", "-J", "bytes_in,bytes_out"
        ]), result.code == 0 else { return nil }
        return parse(result.output, path: path, time: ProcessInfo.processInfo.systemUptime)
    }

    static func parse(_ output: String, path: GlobalProtectPath, time: TimeInterval) -> Sample? {
        let lines = output.split(whereSeparator: \.isNewline)
        guard let header = lines.first?.split(separator: ",", omittingEmptySubsequences: false),
              let bytesIn = header.firstIndex(of: "bytes_in"),
              let bytesOut = header.firstIndex(of: "bytes_out") else { return nil }

        // Count only the remote SSH socket. Loopback SOCKS clients also appear under the SSH PID.
        let local = "tcp4 \(path.address):"
        let remote = "<->\(path.destination):22"
        for line in lines.dropFirst() {
            let columns = line.split(separator: ",", omittingEmptySubsequences: false)
            guard columns.count > max(bytesIn, bytesOut), let socket = columns.first,
                  socket.hasPrefix(local), socket.hasSuffix(remote),
                  let downloaded = UInt64(columns[bytesIn]), let uploaded = UInt64(columns[bytesOut]) else { continue }
            return Sample(socket: String(socket), downloaded: downloaded, uploaded: uploaded, time: time)
        }
        return nil
    }
}
