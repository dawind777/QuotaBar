import Darwin
import Foundation

final class LoopbackServer {
    private var fd: Int32 = -1
    private var accepted: Int32 = -1

    deinit { stop() }

    func start() throws -> UInt16 {
        stop()
        fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { throw AppError.oauth("Could not open a local login port.") }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout.size(ofValue: yes)))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindOK = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindOK == 0, listen(fd, 1) == 0 else {
            stop()
            throw AppError.oauth("Could not listen for the login callback.")
        }

        var bound = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameOK = withUnsafeMutablePointer(to: &bound) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(fd, sa, &len)
            }
        }
        guard nameOK == 0 else {
            stop()
            throw AppError.oauth("Could not read the login callback port.")
        }
        return UInt16(bigEndian: bound.sin_port)
    }

    func waitForQuery(timeout: TimeInterval) throws -> [String: String] {
        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout.size(ofValue: tv)))

        var client = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        accepted = withUnsafeMutablePointer(to: &client) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                accept(fd, sa, &len)
            }
        }
        if accepted < 0 { throw AppError.loginTimeout }

        var buffer = [UInt8](repeating: 0, count: 8192)
        let n = read(accepted, &buffer, buffer.count)
        guard n > 0 else { throw AppError.oauth("Empty login callback.") }

        let raw = String(decoding: buffer.prefix(Int(n)), as: UTF8.self)
        let firstLine = raw.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? raw
        let path = firstLine.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        let query = Self.parseQuery(from: path)

        let html = """
        <!doctype html><html><head><meta charset="utf-8"><title>Grok Usage Bar</title>
        <style>
        body{margin:0;height:100vh;display:flex;align-items:center;justify-content:center;
        font:15px -apple-system,BlinkMacSystemFont,sans-serif;background:#111;color:#f5f5f7}
        .card{text-align:center;max-width:360px;padding:28px}
        h1{font-size:20px;margin:0 0 8px}p{margin:0;color:#a1a1a6;line-height:1.45}
        </style></head><body><div class="card">
        <h1>You're signed in</h1>
        <p>Close this tab and return to the menu bar.</p>
        </div></body></html>
        """
        let response = """
        HTTP/1.1 200 OK\r
        Content-Type: text/html; charset=utf-8\r
        Content-Length: \(html.utf8.count)\r
        Connection: close\r
        \r
        \(html)
        """
        _ = response.withCString { write(accepted, $0, strlen($0)) }
        close(accepted)
        accepted = -1
        return query
    }

    func stop() {
        if accepted >= 0 { close(accepted); accepted = -1 }
        if fd >= 0 { close(fd); fd = -1 }
    }

    private static func parseQuery(from pathAndQuery: String) -> [String: String] {
        guard let q = pathAndQuery.firstIndex(of: "?") else { return [:] }
        var out: [String: String] = [:]
        for pair in pathAndQuery[pathAndQuery.index(after: q)...].split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let key = parts.first else { continue }
            let value = parts.count > 1 ? String(parts[1]) : ""
            out[decode(String(key))] = decode(value)
        }
        return out
    }

    private static func decode(_ value: String) -> String {
        value.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? value
    }
}
