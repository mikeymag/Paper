import Foundation
import Network

@main struct RtexTransportRegression {
    @MainActor private final class State {
        var receiver: RtexConnection?
        var revisions: [Int] = []
        var closed = false
        var listening = false
        var connected = false
    }

    @MainActor static func main() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        let state = State()
        listener.newConnectionHandler = { connection in
            MainActor.assumeIsolated {
                state.receiver = RtexConnection(connection) { message, sender in
                    state.revisions.append(message.revision)
                    if message.type == "frame" { sender.acknowledge(session: message.session, revision: message.revision) }
                }
                state.receiver?.onClose = { state.closed = true }
            }
        }
        listener.stateUpdateHandler = { status in
            if case .ready = status { MainActor.assumeIsolated { state.listening = true } }
        }
        listener.start(queue: .main)
        defer { listener.cancel(); state.receiver?.close(); state.receiver = nil }
        try await wait("listener") { state.listening }
        let client = NWConnection(host: "127.0.0.1", port: listener.port!, using: .tcp)
        client.stateUpdateHandler = { status in
            if case .ready = status { MainActor.assumeIsolated { state.connected = true } }
        }
        client.start(queue: .main)
        defer { client.cancel() }
        try await wait("client") { state.connected }

        let session = UUID().uuidString.lowercased()
        let base = Data(repeating: 65, count: 400_000).base64EncodedString()
        let first = Data("{\"type\":\"frame\",\"session\":\"\(session)\",\"revision\":1,\"base\":\"\(base)\"}\n".utf8)
        let second = "{\"type\":\"caret\",\"session\":\"\(session)\",\"revision\":2}\n"
        let wrongSession = "{\"type\":\"show\",\"session\":\"\(UUID())\",\"revision\":3}\n"
        client.send(content: first.prefix(178_500), completion: .contentProcessed { _ in })
        try await Task.sleep(for: .milliseconds(75))
        precondition(state.revisions.isEmpty)
        var remainder = Data(first.dropFirst(178_500))
        remainder.append(contentsOf: (second + wrongSession).utf8)
        client.send(content: remainder, completion: .contentProcessed { _ in })
        try await wait("delivery and close") { state.closed }
        precondition(state.revisions == [1, 2], "Do not accept a second session on the same socket.")
        print("PASS: fragmented live preview messages, ordered delivery, and per-connection session isolation")
    }

    @MainActor private static func wait(_ description: String, _ predicate: () -> Bool) async throws {
        for _ in 0..<200 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw NSError(domain: "Paper transport test", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for \(description)."])
    }
}
