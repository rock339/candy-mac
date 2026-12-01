import Foundation

/// 守护进程返回的运行状态，字段与 core/internal/daemon/protocol.go 对应。
struct DaemonStatus: Codable, Equatable {
    var state: String
    var detail: String
    var version: String
    var pid: Int
    var uptimeSeconds: Int64
    var profileName: String
    var tunnelCidr: String
    var interfaceName: String
    var peers: Int32
    var connected: Int32
    var relay: Bool
    var rxBytes: UInt64
    var txBytes: UInt64
    var routes: [DaemonRoute]

    enum CodingKeys: String, CodingKey {
        case state, detail, version, pid
        case uptimeSeconds = "uptime_seconds"
        case profileName = "profile_name"
        case tunnelCidr = "tunnel_cidr"
        case interfaceName = "interface"
        case peers, connected, relay
        case rxBytes = "rx_bytes"
        case txBytes = "tx_bytes"
        case routes
    }

    static let idle = DaemonStatus(
        state: "idle", detail: "", version: "", pid: 0,
        uptimeSeconds: 0, profileName: "", tunnelCidr: "",
        interfaceName: "", peers: 0, connected: 0, relay: false,
        rxBytes: 0, txBytes: 0, routes: []
    )

    var isOnline: Bool { state == "online" }
    var isBusy: Bool { state == "connecting" || state == "reconnecting" || state == "stopping" }
    /// 开关应显示为打开的状态：在线或正在建立连接。
    var isActive: Bool { state == "online" || state == "connecting" || state == "reconnecting" }
}

/// 守护进程返回的对端快照，字段与 daemon.PeerInfo 对应。
struct DaemonPeer: Codable, Equatable, Identifiable {
    var address: String
    var state: String
    var connected: Bool
    var rttMillis: Int32
    var endpoint: String
    var lastActiveSeconds: Int64

    enum CodingKeys: String, CodingKey {
        case address, state, connected, endpoint
        case rttMillis = "rtt_ms"
        case lastActiveSeconds = "last_active_seconds"
    }

    var id: String { address }
}

struct DaemonRoute: Codable, Equatable, Identifiable {
    var dst: String
    var prefix: Int
    var next: String

    var id: String { "\(dst)/\(prefix)>\(next)" }
    var cidr: String { "\(dst)/\(prefix)" }
}

struct LogEntry: Codable, Equatable, Identifiable {
    var time: String
    var level: String
    var line: String

    var id: String { "\(time)-\(line)" }
}

/// UI 侧维护的配置。密码不在这里，单独放钥匙串。
struct CandyProfile: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String = "默认配置"
    var host: String = "wss://"
    var username: String = ""
    var network: String = ""
    var tun: String = ""
    var stun: String = ""
    var localhost: String = ""
    var port: Int = 0
    var discovery: Int = 0
    var routeCost: Int = 0
    var connections: Int = 1
    var mtu: Int = 1400
    var insecure: Bool = false
    var caPEM: String = ""
    var debug: Bool = false

    /// 拼出 cacao 的 WebSocket 地址：<host>/<用户名>[/<网络名>]。
    var websocket: String {
        var base = host.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let net = network.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty else { return base }
        if net.isEmpty { return "\(base)/\(user)" }
        return "\(base)/\(user)/\(net)"
    }

    var displayAddress: String { websocket }
}

/// 发送给守护进程的扁平配置，字段与 daemon.Profile 一致。
struct DaemonProfile: Encodable {
    var name: String
    var websocket: String
    var password: String
    var tun: String
    var stun: String
    var localhost: String
    var port: Int
    var discovery: Int
    var routeCost: Int
    var connections: Int
    var mtu: Int
    var insecure: Bool
    var caPEM: String
    var debug: Bool

    enum CodingKeys: String, CodingKey {
        case name, websocket, password, tun, stun, localhost, port
        case discovery
        case routeCost = "route_cost"
        case connections, mtu, insecure
        case caPEM = "ca_pem"
        case debug
    }

    init(profile: CandyProfile, password: String) {
        name = profile.name
        websocket = profile.websocket
        self.password = password
        tun = profile.tun
        stun = profile.stun
        localhost = profile.localhost
        port = profile.port
        discovery = profile.discovery
        routeCost = profile.routeCost
        connections = profile.connections
        mtu = profile.mtu
        insecure = profile.insecure
        caPEM = profile.caPEM
        debug = profile.debug
    }
}

struct ConnectParams: Encodable {
    var profile: DaemonProfile
}

struct LogsResult: Decodable {
    var entries: [LogEntry]
}

struct PeersResult: Decodable {
    var entries: [DaemonPeer]
}
