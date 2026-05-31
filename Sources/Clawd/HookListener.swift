import AppKit
import Foundation
import Darwin

/// Minimal HTTP server bound to 127.0.0.1:53777 that receives Claude Code hook
/// events POSTed via `curl` from a `type: command` hook. Parses the JSON body
/// into a HookEvent and dispatches to the registered handler on the main queue.
///
/// Uses BSD sockets via Darwin rather than Network.framework. Reason: on this
/// Mac (CommandLineTools 6.2.0.19.9 + macOS 26 SDK 6.2.0.17.14) the prebuilt
/// Network swiftmodule fails to load with "this SDK is not supported by the
/// compiler." Darwin is a C interface with no swiftmodule version mismatch.
/// ~50 more LOC than Network.framework but bulletproof.
///
/// Manual HTTP parsing (happy path: curl uses Content-Length, no chunked).
final class HookListener {
    static let shared = HookListener()

    /// Posted on the main queue every time a real hook event is parsed.
    /// Used by OnboardingWindow to flip from "Waiting..." to "Connected!"
    /// without coupling to AppDelegate's StateMachine wiring.
    static let hookReceivedNotification = Notification.Name("ClawdHookReceivedNotification")

    private let port: UInt16 = 53777
    private var serverSocket: Int32 = -1
    private var listenThread: Thread?

    /// Handler called on the main queue for each parsed event.
    var onEvent: ((HookEvent) -> Void)?

    func start() {
        let sock = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else {
            fail("socket() failed: \(String(cString: strerror(errno)))")
            return
        }

        // SO_REUSEADDR so a quick restart doesn't get "Address already in use"
        // for a TIME_WAIT slot.
        var yes: Int32 = 1
        _ = Darwin.setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        // Bind to 127.0.0.1:53777. Kernel enforces loopback isolation; no app-layer
        // "reject non-loopback" check needed.
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindResult = withUnsafePointer(to: &addr) { addrPtr -> Int32 in
            addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockAddrPtr in
                Darwin.bind(sock, sockAddrPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let err = String(cString: strerror(errno))
            Darwin.close(sock)
            fail("bind to 127.0.0.1:\(port) failed: \(err). Port may be in use — kill existing clawd-touchbar instance or restart Mac.")
            return
        }

        guard Darwin.listen(sock, 16) == 0 else {
            Darwin.close(sock)
            fail("listen() failed: \(String(cString: strerror(errno)))")
            return
        }

        serverSocket = sock
        FileHandle.standardOutput.write(Data(
            "clawd-touchbar: hook listener ready on 127.0.0.1:\(port)\n".utf8
        ))

        let thread = Thread { [weak self] in self?.acceptLoop() }
        thread.name = "clawd-hook-listener"
        thread.start()
        listenThread = thread
    }

    func stop() {
        let s = serverSocket
        serverSocket = -1
        if s >= 0 { Darwin.close(s) }
        listenThread = nil
    }

    private func acceptLoop() {
        while serverSocket >= 0 {
            var clientAddr = sockaddr()
            var addrLen = socklen_t(MemoryLayout<sockaddr>.size)
            let client = Darwin.accept(serverSocket, &clientAddr, &addrLen)
            if client < 0 {
                // shutdown closes the server socket → accept() returns -1
                if serverSocket < 0 { break }
                continue
            }
            handleClient(socket: client)
            Darwin.close(client)
        }
        FileHandle.standardOutput.write(Data("clawd-touchbar: hook listener stopped.\n".utf8))
    }

    private func handleClient(socket client: Int32) {
        // Receive once. 256KB headroom; Stop payloads carry last_assistant_message
        // which can be many KB. Anything beyond gets truncated — sufficient for v1.
        let bufferSize = 262_144
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        let n = buffer.withUnsafeMutableBufferPointer { ptr -> Int in
            Darwin.recv(client, ptr.baseAddress, bufferSize, 0)
        }

        // Send minimal 200 OK response regardless of parse outcome — Claude Code
        // doesn't need a body and we don't want to make hook timeouts more likely.
        Self.okResponse.withUnsafeBytes { ptr in
            _ = Darwin.send(client, ptr.baseAddress, Self.okResponse.count, 0)
        }

        guard n > 0 else { return }
        let data = Data(buffer.prefix(n))
        process(rawRequest: data)
    }

    private func process(rawRequest data: Data) {
        guard let body = Self.extractHTTPBody(data) else {
            FileHandle.standardError.write(Data("clawd-touchbar: malformed HTTP request — no body separator\n".utf8))
            return
        }
        do {
            let event = try HookEvent.parse(json: body)
            DispatchQueue.main.async { [weak self] in
                self?.onEvent?(event)
                NotificationCenter.default.post(
                    name: HookListener.hookReceivedNotification,
                    object: nil,
                    userInfo: ["event": event]
                )
            }
        } catch {
            FileHandle.standardError.write(Data(
                "clawd-touchbar: failed to parse hook event: \(error)\n".utf8
            ))
        }
    }

    /// Locate the HTTP body by splitting on the canonical \r\n\r\n header/body separator.
    static func extractHTTPBody(_ request: Data) -> Data? {
        let separator = Data([0x0D, 0x0A, 0x0D, 0x0A])  // \r\n\r\n
        guard let range = request.range(of: separator) else { return nil }
        return request.subdata(in: range.upperBound..<request.count)
    }

    private static let okResponse: Data = {
        let s = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        return s.data(using: .utf8)!
    }()

    private func fail(_ message: String) {
        FileHandle.standardError.write(Data("clawd-touchbar: \(message)\n".utf8))
        DispatchQueue.main.async { NSApp?.terminate(nil) }
    }
}
