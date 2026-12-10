import AppKit
import Network
import PDFKit

nonisolated struct RtexCaret: Codable, Equatable, Sendable {
    let page: Int
    let x: CGFloat
    let y: CGFloat
    var size: CGFloat?
}

nonisolated struct RtexGlyph: Decodable, Sendable {
    let x: CGFloat
    let y: CGFloat
    let size: CGFloat
    let width: CGFloat
    let text: String
    let font: Int
    let code: Int
    let index: Int?
    let stretch: CGFloat
    let shear: CGFloat
    let color: [CGFloat]
}

nonisolated struct RtexRule: Decodable, Sendable {
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat
    let color: [CGFloat]
}

nonisolated struct RtexInk: Decodable, Sendable {
    let glyphs: [RtexGlyph]
    let rules: [RtexRule]
}

nonisolated struct RtexPagePatch: Decodable, Sendable {
    let page: Int
    let whole: RtexInk?
    let erase: [[CGFloat]]
    let overlay: RtexInk
}

nonisolated struct RtexFontData: Decodable, Sendable {
    let id: Int
    let kind: String
    let data: Data?
    let upem: CGFloat?
    let glyphs: [String: String]?
}

nonisolated struct RtexMessage: Decodable, Sendable {
    let type: String
    let session: UUID
    let revision: Int
    let name: String?
    let base: Data?
    let layout: Int?
    let patches: [RtexPagePatch]?
    let fonts: [RtexFontData]?
    let caret: RtexCaret?
    let waitingPages: [Int]?
}

final class RtexConnection {
    private let connection: NWConnection
    private var buffer = Data()
    private var scanned = 0
    private var session: UUID?
    private let onMessage: (RtexMessage, RtexConnection) -> Void
    var onClose: (() -> Void)?
    private var closed = false
    private static let limit = 64 * 1024 * 1024

    init(_ connection: NWConnection, onMessage: @escaping (RtexMessage, RtexConnection) -> Void) {
        self.connection = connection
        self.onMessage = onMessage
        connection.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.close() }
        }
        connection.start(queue: .main)
        receive()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 128 * 1024) { [weak self] data, _, complete, error in
            guard let self, !self.closed else { return }
            if let data { self.buffer.append(data) }
            while let newline = self.buffer.dropFirst(self.scanned).firstIndex(of: 10) {
                let line = self.buffer.prefix(upTo: newline)
                guard line.count <= Self.limit, let message = try? JSONDecoder().decode(RtexMessage.self, from: line),
                      self.session.map({ $0 == message.session }) ?? (message.type == "frame" && message.base != nil) else {
                    self.close()
                    return
                }
                self.buffer.removeSubrange(...newline)
                self.scanned = 0
                self.session = message.session
                self.onMessage(message, self)
                if self.closed { return }
            }
            self.scanned = self.buffer.count
            guard !complete, error == nil, self.buffer.count <= Self.limit else { self.close(); return }
            self.receive()
        }
    }

    func jump(session: UUID, revision: Int, caret: RtexCaret) {
        struct Hit: Encodable {
            let type = "jump"
            let session: UUID
            let revision: Int
            let caret: RtexCaret
        }
        send(Hit(session: session, revision: revision, caret: caret))
    }

    func acknowledge(session: UUID, revision: Int) {
        struct Ready: Encodable {
            let type = "ready"
            let session: UUID
            let revision: Int
        }
        send(Ready(session: session, revision: revision))
    }

    private func send(_ message: some Encodable) {
        guard !closed, var data = try? JSONEncoder().encode(message) else { return }
        data.append(10)
        connection.send(content: data, completion: .contentProcessed { _ in })
    }

    func stopPreview() { close() }

    func close() {
        guard !closed else { return }
        closed = true
        connection.cancel()
        onClose?()
    }
}

final class RtexBridge {
    private var listener: NWListener?
    private var clients: [UUID: RtexConnection] = [:]

    func start(receive: @escaping (RtexMessage, RtexConnection) -> Void, disconnect: @escaping (RtexConnection) -> Void) {
        guard listener == nil else { return }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 47822)
        guard let listener = try? NWListener(using: parameters) else { return }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard case .failed(let error) = state, let self, let listener, self.listener === listener else { return }
            NSLog("Paper Live TeX could not listen: %@", String(describing: error))
            listener.cancel()
            self.listener = nil
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self, self.clients.count < 8 else { connection.cancel(); return }
            let id = UUID()
            let client = RtexConnection(connection, onMessage: receive)
            client.onClose = { [weak self, weak client] in
                self?.clients.removeValue(forKey: id)
                if let client { disconnect(client) }
            }
            self.clients[id] = client
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
        let open = clients
        clients.removeAll()
        for client in open.values { client.close() }
    }
}

final class RtexPreviewSession {
    let id: UUID
    let connection: RtexConnection
    let fileURL: URL
    private let renderer = RtexPDFRenderer()
    private(set) var revision = -1
    private(set) var caret: RtexCaret?
    private(set) var waitingPages: Set<Int> = []

    init(id: UUID, connection: RtexConnection, name: String) {
        self.id = id
        self.connection = connection
        let safe = URL(fileURLWithPath: name).lastPathComponent
        fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
            .appendingPathComponent(safe.isEmpty || safe == "/" ? "Live Preview.pdf" : safe)
    }

    func apply(_ message: RtexMessage) -> PDFDocument? {
        guard message.revision > revision, let layout = message.layout, let patches = message.patches,
              let document = renderer.render(layout: layout, base: message.base, patches: patches, fonts: message.fonts ?? [])
        else { return nil }
        revision = message.revision
        caret = nil
        waitingPages = Set(message.waitingPages ?? [])
        return document
    }

    func setCaret(_ message: RtexMessage) -> Bool {
        guard message.revision == revision else { return false }
        caret = message.caret
        return true
    }
}
