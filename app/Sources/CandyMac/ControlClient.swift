import Foundation
import Darwin

enum ControlError: LocalizedError {
    case socket(String)
    case notConnected
    case timeout
    case server(String)
    case protocolError(String)

    var errorDescription: String? {
        switch self {
        case .socket(let message): return "无法连接辅助程序：\(message)"
        case .notConnected: return "辅助程序未连接"
        case .timeout: return "辅助程序响应超时"
        case .server(let message): return message
        case .protocolError(let message): return "协议错误：\(message)"
        }
    }
}

/// 与 candyd 的 Unix socket 控制通道，逐行传输 JSON。
final class ControlClient {
    private(set) var isConnected = false

    private var fd: Int32 = -1
    private let ioQueue = DispatchQueue(label: "com.rock339.candy.control")
    private var source: DispatchSourceRead?
    private var buffer = Data()
    private var pending: [Int64: (Result<Data, ControlError>) -> Void] = [:]
    private var nextID: Int64 = 1

    /// 收到守护进程主动推送的事件。
    var onEvent: ((String, Data) -> Void)?
    /// 连接断开（守护进程退出或 socket 关闭）。
    var onClose: (() -> Void)?

    deinit { close() }

    func connect(path: String) throws {
        close()

        let sock = socket(AF_UNIX, SOCK_STREAM, 0)
        guard sock >= 0 else {
            throw ControlError.socket(String(cString: strerror(errno)))
        }
        var on: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let capacity = MemoryLayout.size(ofValue: addr.sun_path)
        path.withCString { cstring in
            withUnsafeMutablePointer(to: &addr.sun_path.0) { pointer in
                _ = strlcpy(pointer, cstring, capacity)
            }
        }
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)

        let result = withUnsafePointer(to: &addr) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.connect(sock, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            let code = errno
            Darwin.close(sock)
            throw ControlError.socket(String(cString: strerror(code)))
        }

        _ = fcntl(sock, F_SETFL, O_NONBLOCK)
        fd = sock
        let readSource = DispatchSource.makeReadSource(fileDescriptor: sock, queue: ioQueue)
        readSource.setEventHandler { [weak self] in self?.readAvailable() }
        readSource.setCancelHandler { Darwin.close(sock) }
        source = readSource
        isConnected = true
        readSource.resume()
    }

    func close() {
        ioQueue.sync {
            closeLocked()
        }
    }

    private func closeLocked() {
        source?.cancel()
        source = nil
        fd = -1
        isConnected = false
        buffer.removeAll()
        let callbacks = pending
        pending.removeAll()
        for (_, callback) in callbacks {
            callback(.failure(.notConnected))
        }
    }

    func request(method: String,
                 params: Data? = nil,
                 completion: @escaping (Result<Data, ControlError>) -> Void) {
        ioQueue.async { [weak self] in
            guard let self, self.fd >= 0, self.isConnected else {
                DispatchQueue.main.async { completion(.failure(.notConnected)) }
                return
            }
            let id = self.nextID
            self.nextID += 1

            var payload: [String: Any] = ["id": id, "method": method]
            if let params,
               let object = try? JSONSerialization.jsonObject(with: params) {
                payload["params"] = object
            }
            guard var line = try? JSONSerialization.data(withJSONObject: payload) else {
                DispatchQueue.main.async { completion(.failure(.protocolError("请求编码失败"))) }
                return
            }
            line.append(0x0A)

            self.pending[id] = { result in
                DispatchQueue.main.async { completion(result) }
            }
            if !self.write(line) {
                let callback = self.pending.removeValue(forKey: id)
                DispatchQueue.main.async { callback?(.failure(.socket("写入失败"))) }
                return
            }
            self.ioQueue.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, let callback = self.pending.removeValue(forKey: id) else { return }
                DispatchQueue.main.async { callback(.failure(.timeout)) }
            }
        }
    }

    /// 发送一个不需要响应的命令，用于应用退出前同步停止隧道。
    func sendAndForget(method: String) {
        ioQueue.sync {
            guard fd >= 0, isConnected else { return }
            let id = nextID
            nextID += 1
            let payload: [String: Any] = ["id": id, "method": method]
            guard var data = try? JSONSerialization.data(withJSONObject: payload) else { return }
            data.append(0x0A)
            _ = write(data)
        }
    }

    private func write(_ data: Data) -> Bool {
        var offset = 0
        while offset < data.count {
            let sent = data.withUnsafeBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return send(fd, base.advanced(by: offset), data.count - offset, 0)
            }
            if sent > 0 {
                offset += sent
                continue
            }
            if sent < 0 && errno == EINTR { continue }
            return false
        }
        return true
    }

    private func readAvailable() {
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = recv(fd, &chunk, chunk.count, 0)
            if count > 0 {
                buffer.append(chunk, count: count)
                continue
            }
            if count == 0 {
                handleClose()
                return
            }
            if errno == EAGAIN || errno == EWOULDBLOCK { break }
            if errno == EINTR { continue }
            handleClose()
            return
        }
        drain()
    }

    private func drain() {
        while let index = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: 0..<index)
            buffer.removeSubrange(0...index)
            if !line.isEmpty {
                handle(line: line)
            }
        }
    }

    private func handle(line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else {
            return
        }
        if let event = object["event"] as? String {
            let data = encode(object["data"])
            DispatchQueue.main.async { [weak self] in
                self?.onEvent?(event, data)
            }
            return
        }
        guard let id = (object["id"] as? NSNumber)?.int64Value,
              let callback = pending.removeValue(forKey: id) else {
            return
        }
        let ok = object["ok"] as? Bool ?? false
        if ok {
            callback(.success(encode(object["result"])))
        } else {
            callback(.failure(.server(object["error"] as? String ?? "未知错误")))
        }
    }

    private func encode(_ value: Any?) -> Data {
        guard let value, JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value) else {
            return Data("{}".utf8)
        }
        return data
    }

    private func handleClose() {
        let wasConnected = isConnected
        closeLocked()
        if wasConnected {
            DispatchQueue.main.async { [weak self] in
                self?.onClose?()
            }
        }
    }
}
