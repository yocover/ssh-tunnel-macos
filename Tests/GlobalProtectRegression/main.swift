import Foundation

let mode = CommandLine.arguments.dropFirst().first
if mode == "--live" || mode == "--live-fallback" {
    let check = GlobalProtectCheck(runCommand: { executable, arguments in
        if mode == "--live-fallback", executable == "/usr/sbin/netstat" { return (0, "") }
        return runLocal(executable, arguments)
    })
    let status = check.status(for: TunnelConfiguration.load().host)
    print(status.title)
    if case .ready = status { exit(0) }
    exit(1)
}

let host = "192.0.2.9"
let address = "192.0.2.8"
let service = "/Applications/GlobalProtect.app/Contents/Resources/PanGPS"
let connectedLog = """
P 933-T17935 12/28/2026 09:51:05:562 Debug( 553): pan_generate_conf_interface: utun4.
P 933-T17935 12/28/2026 09:51:05:607 Debug(1813): tunnel interface got ip 192.0.2.8
P 933-T17935 12/28/2026 09:51:06:609 Debug(15322): VPN tunnel is connected.
"""
let gatewaySockets = """
Active kernel control sockets
Proto Recv-Q Send-Q rxbytes txbytes rhiwat shiwat process:pid state options gencnt flags flags1 usecnt rtncnt fltrs unit id name
kctl 0 0 11596 0 524288 524288 identityservices:790 00182 00000000 00000000000011c3 00008000 00000000 1 0 000000 1 5 com.apple.net.utun_control
kctl 0 0 205388712 3017829587 524288 524288 PanGPS:933 00182 00000000 0000000000001bfe 00008000 00000000 1 0 000000 5 5 com.apple.net.utun_control
kctl 0 0 128554412 64203975 8388608 524288 mihomo:27512 00182 00000000 0000000000b1f46a 00008000 00000000 1 0 000000 1501 5 com.apple.net.utun_control
"""

func status(interface: String = "utun4", flags: String = "UP,GATEWAY,HOST,DONE",
            localAddress: String? = address, sockets: String? = gatewaySockets, owner: String? = service,
            startTime: String = "09:50:03", logs: [Int: String] = [:]) -> VPNStatus {
    let check = GlobalProtectCheck(runCommand: { executable, args in
        switch (executable, args) {
        case ("/sbin/route", ["-n", "get", "-inet", host]):
            return (0, "route to: \(host)\ninterface: \(interface)\nflags: <\(flags)>\n")
        case ("/usr/sbin/netstat", ["-anv", "-p", "kctl"]):
            return sockets.map { (0, $0) }
        case ("/bin/ps", ["-p", "933", "-o", "comm="]):
            return owner.map { (0, $0 + "\n") }
        case ("/bin/ps", ["-axww", "-o", "pid=,uid=,lstart=,comm="]):
            return owner.map { (0, "  933     0 Mon Dec 28 \(startTime) 2026     \($0)\n") }
        default:
            fatalError("Unexpected system command: \(executable) \(args)")
        }
    }, interfaceAddress: { $0 == interface ? localAddress : nil }, readPanGPSLog: { logs[$0] })
    return check.status(for: host)
}

func expect(_ condition: Bool, _ message: String) {
    guard condition else {
        fputs("FAIL \(message)\n", stderr)
        exit(1)
    }
}

func expectWaiting(_ status: VPNStatus, _ message: String) {
    if case .waiting = status { return }
    expect(false, message)
}

expect(status() == .ready(GlobalProtectPath(address: address, interface: "utun4", destination: host)),
       "A current PanGPS route must work independently of the GlobalProtect logs")
expectWaiting(status(interface: "utun1500"), "Another VPN must not count as GlobalProtect")
expectWaiting(status(interface: "en0"), "A physical interface must not count as GlobalProtect")
expectWaiting(status(localAddress: nil), "The VPN interface must have an active IPv4 address")
expectWaiting(status(flags: "UP,REJECT"), "A rejected route must not be used")
expectWaiting(status(flags: "UP,BLACKHOLE"), "A blackhole route must not be used")
expectWaiting(status(sockets: nil), "Kernel socket lookup failure must wait")
expectWaiting(status(sockets: ""), "Missing kernel socket must wait")
expectWaiting(status(owner: nil), "Exited owner must not be accepted")
expectWaiting(status(owner: "/tmp/PanGPS"), "Process name alone must not establish ownership")
let expected = VPNStatus.ready(GlobalProtectPath(address: address, interface: "utun4", destination: host))
expect(status(sockets: "", logs: [0: connectedLog]) == expected,
       "A connected PanGPS session must work when the kernel socket table is empty")
expect(status(sockets: nil, logs: [0: "\n", 1: connectedLog]) == expected,
       "A current service session may span a log rotation")
expectWaiting(status(sockets: "", startTime: "09:52:00", logs: [0: connectedLog]),
              "An earlier process with the same PID must not be accepted")
expectWaiting(status(sockets: "", owner: nil, logs: [0: connectedLog]), "The service must still be running")
expectWaiting(status(localAddress: "192.0.2.10", sockets: "", logs: [0: connectedLog]),
              "The log address must match the active interface")
expectWaiting(status(interface: "utun1500", sockets: "", logs: [0: connectedLog]),
              "The log interface must match the host route")
let otherOwner = gatewaySockets.replacingOccurrences(of: "PanGPS:933", with: "mihomo:27512")
expectWaiting(status(sockets: otherOwner, logs: [0: connectedLog]),
              "Logs must not override a conflicting kernel owner")
let disconnected = "P 933-T17935 12/28/2026 09:51:12:909 Info (1150): ProTunnel: VPN disconnect event, get out of ProcTunnel"
expectWaiting(status(sockets: "", logs: [0: disconnected, 1: connectedLog]),
              "The latest disconnect must supersede a rotated connection")
let restoring = """
P 933-T17935 12/28/2026 09:51:13:562 Debug( 553): pan_generate_conf_interface: utun4.
P 933-T17935 12/28/2026 09:51:13:607 Debug(1813): tunnel interface got ip 192.0.2.8
P 933-T17935 12/28/2026 09:51:14:609 Debug(15771): VPN status connected, set tunnel connected event to wake HIP send from scheduled delay
"""
expect(status(sockets: "", logs: [0: disconnected + "\n" + restoring, 1: connectedLog]) == expected,
       "GlobalProtect can confirm a restored connection without repeating its initial connected message")
print("PASS VPN route and ownership regression checks")
