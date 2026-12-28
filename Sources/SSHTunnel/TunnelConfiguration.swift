import Foundation

struct TunnelConfiguration: Codable, Equatable {
    static let healthCheckInterval = 3

    let host: String
    let user: String
    let identityPath: String
    let port: Int
    let showsSpeed: Bool

    private enum CodingKeys: String, CodingKey {
        case host, user, identityPath, port, showsSpeed
    }

    private static let home = FileManager.default.homeDirectoryForCurrentUser.path + "/"
    private static let preferenceKey = "TunnelConfiguration"

    static let initial = TunnelConfiguration(
        host: "jump.example.com",
        user: "demo",
        identityPath: home + ".ssh/id_ed25519",
        port: 8080
    )

    private init(host: String, user: String, identityPath: String, port: Int, showsSpeed: Bool = false) {
        self.host = host
        self.user = user
        self.identityPath = identityPath
        self.port = port
        self.showsSpeed = showsSpeed
    }

    init(host: String, user: String, identityPath: String, portText: String, showsSpeed: Bool = false) throws {
        let host = host.trimmingCharacters(in: .whitespaces)
        let user = user.trimmingCharacters(in: .whitespaces)
        let path = (identityPath.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        let portText = portText.trimmingCharacters(in: .whitespaces)
        let dnsLabel = "[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?"
        guard host.utf8.count <= 253,
              host.range(of: "\\A\(dnsLabel)(?:\\.\(dnsLabel))*\\.?\\z", options: .regularExpression) != nil else {
            throw ValidationError(message: "请输入 IPv4 地址或主机名。")
        }
        guard user.range(of: #"\A[A-Za-z0-9_][A-Za-z0-9_.@-]*\z"#, options: .regularExpression) != nil else {
            throw ValidationError(message: "请输入有效的 SSH 用户名。")
        }
        guard path.hasPrefix("/"), path.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw ValidationError(message: "请输入以 ~/ 或 / 开头的私钥路径。")
        }
        guard let port = Int(portText), (1...65535).contains(port) else {
            throw ValidationError(message: "本地端口须为 1 到 65535 之间的整数。")
        }
        self.init(host: host, user: user, identityPath: URL(fileURLWithPath: path).standardizedFileURL.path,
                  port: port, showsSpeed: showsSpeed)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            host: values.decode(String.self, forKey: .host),
            user: values.decode(String.self, forKey: .user),
            identityPath: values.decode(String.self, forKey: .identityPath),
            portText: String(values.decode(Int.self, forKey: .port)),
            showsSpeed: values.decodeIfPresent(Bool.self, forKey: .showsSpeed) ?? false
        )
    }

    func usesSameConnection(as other: Self) -> Bool {
        host == other.host && user == other.user && identityPath == other.identityPath && port == other.port
    }

    var identity: URL { URL(fileURLWithPath: identityPath) }
    var proxy: String { "127.0.0.1:\(port)" }

    var displayIdentityPath: String {
        guard identityPath.hasPrefix(Self.home) else { return identityPath }
        return "~/" + identityPath.dropFirst(Self.home.count)
    }

    var commandPreview: String {
        let path = displayIdentityPath
        let quotedPath = path.hasPrefix("~/") ? "~/" + Self.shellQuote(String(path.dropFirst(2))) : Self.shellQuote(path)
        return "ssh -i \(quotedPath) -D \(port) \(user)@\(host)"
    }

    var hasReadableIdentity: Bool {
        let file = identity.resolvingSymlinksInPath()
        let regular = try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile
        return regular == true && FileManager.default.isReadableFile(atPath: file.path)
    }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: preferenceKey),
              let configuration = try? JSONDecoder().decode(Self.self, from: data) else { return initial }
        return configuration
    }

    func save(to defaults: UserDefaults = .standard) throws {
        defaults.set(try JSONEncoder().encode(self), forKey: Self.preferenceKey)
    }

    private static func shellQuote(_ value: String) -> String {
        if value.range(of: #"\A[A-Za-z0-9_./-]+\z"#, options: .regularExpression) != nil { return value }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    struct ValidationError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    func sshArguments(vpn: GlobalProtectPath) -> [String] {
        var arguments = [
            "-F", "/dev/null",
            "-N", "-T",
            "-i", identityPath,
            "-D", "localhost:\(port)",
            "-o", "BindAddress=\(vpn.address)",
            "-o", "BatchMode=yes",
            "-o", "IdentitiesOnly=yes",
            "-o", "StrictHostKeyChecking=yes",
            "-o", "ConnectTimeout=10",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "ServerAliveInterval=\(Self.healthCheckInterval)",
            "-o", "ServerAliveCountMax=3",
            "-o", "LogLevel=ERROR"
        ]
        if host != vpn.destination {
            arguments += ["-o", "HostName=\(vpn.destination)", "-o", "HostKeyAlias=\(host.lowercased())"]
        }
        return arguments + ["-l", user, host]
    }
}
