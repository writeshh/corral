import Network
import QuickLook
import SwiftUI

/// One caught message: an .eml file in <home>/mail. Quick Look renders it, so Corral parses only the headers.
struct MailMessage: Identifiable, Sendable {
    let url: URL
    let subject: String
    let from: String
    let to: String
    let inbox: String     // the SMTP user name, like Herd's inboxes. Corral's .env setup uses the site name.
    let date: Date
    var id: URL { url }

    init(url: URL) {
        self.url = url
        let start = (try? FileHandle(forReadingFrom: url)).flatMap { h in defer { try? h.close() }; return try? h.read(upToCount: 64 * 1024) }
        let headers = Self.headers(String(decoding: start ?? Data(), as: UTF8.self).components(separatedBy: "\r\n\r\n")[0])
        subject = headers["subject"].map(Self.decodeWords) ?? "(no subject)"
        from = headers["from"].map(Self.decodeWords) ?? ""
        to = headers["to"].map(Self.decodeWords) ?? ""
        inbox = headers["x-corral-inbox"] ?? ""
        date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }

    /// Header names in lowercase. Folded lines (starting with a space or tab) continue the line before.
    static func headers(_ head: String) -> [String: String] {
        var out: [String: String] = [:], last = ""
        for line in head.components(separatedBy: "\r\n") {
            if line.first == " " || line.first == "\t", !last.isEmpty {
                out[last, default: ""] += " " + line.trimmingCharacters(in: .whitespaces)
            } else if let colon = line.firstIndex(of: ":") {
                last = line[..<colon].lowercased()
                out[last] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
        }
        return out
    }

    /// RFC 2047 encoded words, for example =?utf-8?Q?Gr=C3=BC=C3=9Fe?= in a subject.
    static func decodeWords(_ value: String) -> String {
        value.replacing(/=\?([^?]+)\?([BbQq])\?([^?]*)\?=(\s+(?==\?))?/) { m in
            let text = String(m.3)
            let bytes: Data? = m.2.uppercased() == "B" ? Data(base64Encoded: text) : {
                var data = Data(), chars = Array(text.utf8), i = 0
                while i < chars.count {
                    if chars[i] == UInt8(ascii: "="), i + 2 < chars.count, let b = UInt8(String(decoding: chars[i+1...i+2], as: UTF8.self), radix: 16) {
                        data.append(b); i += 3
                    } else {
                        data.append(chars[i] == UInt8(ascii: "_") ? UInt8(ascii: " ") : chars[i]); i += 1
                    }
                }
                return data
            }()
            return bytes.map { String(decoding: $0, as: UTF8.self) } ?? String(m.0)
        }
    }
}

extension Corral {
    var mailDir: String { home + "/mail" }
}

extension MailMessage {
    /// The caught messages in dir, newest first. File names start with the time in milliseconds.
    static func all(in dir: URL) -> [MailMessage] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "eml" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .map(MailMessage.init)
    }

    /// The links in a raw message, in order, without repeats. Quoted-printable is undone first,
    /// so a long link that the mailer wrapped with "=" at the line end still matches.
    static func links(_ raw: String) -> [String] {
        var text = raw.replacingOccurrences(of: "=\r\n", with: "").replacingOccurrences(of: "=\n", with: "")
        text = text.replacing(/=([0-9A-F]{2})/) { m in UInt8(m.1, radix: 16).map { String(UnicodeScalar($0)) } ?? String(m.0) }
        // HTML parts write & as &amp;. A sentence can end right after a link.
        return text.matches(of: /https?:\/\/[^\s"'<>()]+/)
            .map { String($0.0).replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?")) }
            .reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// The parts of a raw message that have a file name, decoded, in order. Nested multipart bodies count too.
    // ponytail: no RFC 2231 continuations (filename*0=…). Mailers use them only for very long names.
    static func attachments(_ raw: Data) -> [(name: String, data: Data)] {
        parts(raw).compactMap { p in p.name.map { ($0, p.data) } }
    }

    /// The first text/plain or text/html part that is not an attachment, as UTF-8 text.
    // ponytail: reads every charset as UTF-8, the charset of nearly all app mail.
    static func body(_ raw: Data, type: String) -> String? {
        parts(raw).first { $0.name == nil && $0.type.lowercased().hasPrefix(type) }.map { String(decoding: $0.data, as: UTF8.self) }
    }

    /// Every leaf part of a raw message, decoded, in order: its content type, file name, and data.
    static func parts(_ raw: Data) -> [(type: String, name: String?, data: Data)] {
        // Latin-1 keeps every byte, so an 8bit part comes back unchanged.
        let text = String(data: raw, encoding: .isoLatin1) ?? ""
        return entity(text.replacingOccurrences(of: "\r\n", with: "\n"))
    }

    private static func entity(_ text: String) -> [(type: String, name: String?, data: Data)] {
        let split = text.range(of: "\n\n")
        let head = split.map { String(text[..<$0.lowerBound]) } ?? text
        let body = split.map { String(text[$0.upperBound...]) } ?? ""
        let fields = headers(head.replacingOccurrences(of: "\n", with: "\r\n"))
        let type = fields["content-type"] ?? "text/plain"
        if type.lowercased().hasPrefix("multipart/"), let boundary = param(type, "boundary") {
            var parts = ("\n" + body).components(separatedBy: "\n--" + boundary).dropFirst() // the first piece is the preamble
            if let end = parts.firstIndex(where: { $0.hasPrefix("--") }) { parts = parts[..<end] }
            return parts.flatMap { part in entity(part.firstIndex(of: "\n").map { String(part[part.index(after: $0)...]) } ?? "") }
        }
        let name = fields["content-disposition"].flatMap({ param($0, "filename") }) ?? param(type, "name")
        let data: Data? = switch fields["content-transfer-encoding"]?.lowercased().trimmingCharacters(in: .whitespaces) {
        case "base64": Data(base64Encoded: body, options: .ignoreUnknownCharacters)
        case "quoted-printable": quotedPrintable(body)
        default: body.data(using: .isoLatin1)
        }
        return data.map { [(type, name, $0)] } ?? []
    }

    /// --to, --from and --subject of the mail commands: parts of the header, in any case.
    func matches(_ filters: [String: String]) -> Bool {
        [("to", to), ("from", from), ("subject", subject)].allSatisfy { key, value in
            filters[key].map { value.localizedCaseInsensitiveContains($0) } ?? true
        }
    }

    /// A header parameter such as filename="a.pdf", name=a.pdf, or filename*=utf-8''%C3%A4.pdf (RFC 2231).
    static func param(_ header: String, _ key: String) -> String? {
        guard let regex = try? Regex("(?i)(?:^|;)\\s*\(key)(\\*?)=\\s*(\"[^\"]*\"|[^;]+)", as: (Substring, Substring, Substring).self),
              let m = header.firstMatch(of: regex) else { return nil }
        var value = m.2.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 { value = String(value.dropFirst().dropLast()) }
        if m.1 == "*" { return value.components(separatedBy: "''").last?.removingPercentEncoding ?? value }
        return decodeWords(value)
    }

    static func quotedPrintable(_ text: String) -> Data {
        let chars = Array(text.replacingOccurrences(of: "=\n", with: "").utf8)
        var out = Data(), i = 0
        while i < chars.count {
            if chars[i] == UInt8(ascii: "="), i + 2 < chars.count, let b = UInt8(String(decoding: chars[i+1...i+2], as: UTF8.self), radix: 16) {
                out.append(b); i += 3
            } else { out.append(chars[i]); i += 1 }
        }
        return out
    }
}

/// A minimal SMTP server on 127.0.0.1:2525, Herd's mail port. It accepts every message and every login.
/// ponytail: no STARTTLS and no size limit. Local apps only; add Mailpit if people need its API or search.
@MainActor
final class MailServer: ObservableObject {
    static let port = 2525, limit = 1000
    /// One server for the app: Insights shows it, and "Send Mail to Corral" turns it on.
    static let shared = MailServer()

    @Published private(set) var messages: [MailMessage] = []
    @Published var error: String?
    private var listener: NWListener?
    private let dir: URL
    private nonisolated let queue = DispatchQueue(label: "dev.corral.mail")

    init() {
        let corral = Corral()
        dir = URL(fileURLWithPath: corral.mailDir)
        reload()
        if corral.config.mail { start() }
    }

    var listening: Bool { listener != nil }

    func start() {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(Self.port))!)
        params.allowLocalEndpointReuse = true
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let listener = try NWListener(using: params)
            let (dir, queue) = (dir, queue)
            listener.newConnectionHandler = { [weak self] connection in
                SMTPSession(connection, queue: queue) { inbox, data in
                    let name = "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(8)).eml"
                    // Atomic: `corral mail:wait` must never read half a message.
                    try? (Data("X-Corral-Inbox: \(inbox)\r\n".utf8) + data).write(to: dir.appendingPathComponent(name), options: .atomic)
                    Task { @MainActor in self?.reload() }
                }.start()
            }
            listener.stateUpdateHandler = { [weak self] state in
                guard case .failed(let error) = state else { return }
                Task { @MainActor in
                    self?.error = error == .posix(.EADDRINUSE)
                        ? "Another app uses port \(Self.port), so Corral cannot catch mail. Quit that app (for example Mailpit), then turn on Catch mail again."
                        : "Corral cannot catch mail on port \(Self.port): \(error.localizedDescription)"
                    self?.stop()
                }
            }
            listener.start(queue: queue)
            self.listener = listener
            objectWillChange.send()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        objectWillChange.send()
    }

    /// Newest first. Deletes the oldest files above the limit.
    func reload() {
        let all = MailMessage.all(in: dir)
        for old in all.dropFirst(Self.limit) { try? FileManager.default.removeItem(at: old.url) }
        messages = Array(all.prefix(Self.limit))
    }

    /// To the Trash, not deleted, so a message that a test still needs can come back.
    func delete(_ message: MailMessage) {
        try? FileManager.default.trashItem(at: message.url, resultingItemURL: nil)
        reload()
    }

    func clear() {
        for m in messages { try? FileManager.default.trashItem(at: m.url, resultingItemURL: nil) }
        reload()
    }
}

/// One SMTP connection. Used only on MailServer's queue.
final class SMTPSession: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let save: @Sendable (String, Data) -> Void
    private var buffer = Data(), message = Data()
    private var inData = false
    private var authLines = 0       // lines that the AUTH command still expects
    private var authLogin = false
    private var inbox = ""

    init(_ connection: NWConnection, queue: DispatchQueue, save: @escaping @Sendable (String, Data) -> Void) {
        self.connection = connection
        self.queue = queue
        self.save = save
    }

    func start() {
        connection.start(queue: queue)
        reply("220 corral ESMTP")
        receive()
    }

    private func reply(_ line: String) { connection.send(content: Data((line + "\r\n").utf8), completion: .contentProcessed { _ in }) }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, done, error in
            if let data { self.buffer += data }
            while let newline = self.buffer.firstIndex(of: 10) {
                var line = Data(self.buffer[..<newline])
                self.buffer = Data(self.buffer[self.buffer.index(after: newline)...])
                if line.last == 13 { line.removeLast() }
                self.handle(line)
            }
            if done || error != nil { self.connection.cancel() } else { self.receive() }
        }
    }

    private func handle(_ line: Data) {
        if inData {
            if line == Data(".".utf8) {
                inData = false
                save(inbox, message)
                message = Data()
                reply("250 2.0.0 OK: queued")
            } else {
                message += (line.first == UInt8(ascii: ".") ? line.dropFirst() : line) + Data("\r\n".utf8) // undo dot-stuffing
            }
            return
        }
        let text = String(decoding: line, as: UTF8.self)
        if authLines > 0 {
            if authLogin && authLines == 2 { inbox = Self.base64(text) }
            if !authLogin { inbox = Self.plainUser(text) }
            authLines -= 1
            reply(authLines == 0 ? "235 2.7.0 Authentication successful" : "334 UGFzc3dvcmQ6")
            return
        }
        let words = text.split(separator: " ").map(String.init)
        switch words.first?.uppercased() ?? "" {
        case "EHLO": ["250-corral", "250-AUTH PLAIN LOGIN", "250-8BITMIME", "250 SMTPUTF8"].forEach(reply)
        case "HELO": reply("250 corral")
        case "MAIL", "RCPT", "NOOP": reply("250 2.0.0 OK")
        case "RSET": message = Data(); reply("250 2.0.0 OK")
        case "DATA": inData = true; reply("354 End data with <CR><LF>.<CR><LF>")
        case "AUTH" where words.count > 1 && words[1].uppercased() == "LOGIN":
            authLogin = true
            if words.count > 2 { inbox = Self.base64(words[2]); authLines = 1; reply("334 UGFzc3dvcmQ6") }
            else { authLines = 2; reply("334 VXNlcm5hbWU6") }
        case "AUTH":
            authLogin = false
            if words.count > 2 { inbox = Self.plainUser(words[2]); reply("235 2.7.0 Authentication successful") }
            else { authLines = 1; reply("334 ") }
        case "QUIT": reply("221 2.0.0 Bye"); connection.cancel()
        default: reply("502 5.5.2 Command not recognized")
        }
    }

    static func base64(_ s: String) -> String { Data(base64Encoded: s).map { String(decoding: $0, as: UTF8.self) } ?? "" }

    /// AUTH PLAIN sends base64 of "authzid\0user\0password".
    static func plainUser(_ s: String) -> String {
        let parts = base64(s).split(separator: "\0", omittingEmptySubsequences: false)
        return parts.count > 1 ? String(parts[1]) : ""
    }
}

struct MailView: View {
    @ObservedObject var model: Model
    @ObservedObject var mail: MailServer
    @StateObject private var preview = MailPreview()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                // The switch shows whether Corral listens, not only the setting: a taken port leaves it off.
                Toggle("Catch mail on 127.0.0.1:\(String(MailServer.port))", isOn: Binding(get: { mail.listening }, set: setMail)).toggleStyle(CorralToggleStyle(showsLabel: true)) // String: no "2,525"
                Spacer()
                Text("\(mail.messages.count) of \(MailServer.limit)").font(.caption).foregroundStyle(.secondary)
                Button("Move All to Trash", action: mail.clear).disabled(mail.messages.isEmpty)
            }
            .padding(10)
            if let error = mail.error {
                Banner(error: true, title: error, dismiss: { mail.error = nil }).padding(.horizontal, 10).padding(.bottom, 10)
            }
            Divider()
            if mail.messages.isEmpty {
                ContentUnavailableView("No mail yet", systemImage: "tray", description: Text(mail.listening
                    ? "Send mail with SMTP to 127.0.0.1 port \(String(MailServer.port)). For a Laravel or WordPress site, choose \"Send Mail to Corral\" in the site's menu in the panel."
                    : "Turn on \"Catch mail\" first. Then the mail that your sites send shows here."))
                    .frame(maxHeight: .infinity)
            } else {
                // Like Finder: click selects, arrows move, Space previews, Delete moves to the Trash,
                // and a double-click or Return opens the preview.
                List(mail.messages, selection: $preview.selection) { m in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(m.subject).font(.body.weight(.medium)).lineLimit(1)
                            Spacer()
                            Text(Self.when(m.date)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                .help(m.date.formatted(date: .complete, time: .standard))
                        }
                        HStack(spacing: 6) {
                            // The inbox is the site that sent it: a tag, so the eye finds it in a long list.
                            if !m.inbox.isEmpty {
                                Text(m.inbox).font(.caption2.weight(.semibold)).foregroundStyle(.tint)
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(Color.brand.opacity(0.14), in: .rect(cornerRadius: 4))
                            }
                            Text("\(m.from) → \(m.to)").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    .padding(.vertical, 2)
                    .tag(m.url)
                }
                .contextMenu(forSelectionType: URL.self) { urls in
                    if let url = urls.first {
                        Button("Preview") { preview.url = url }
                        Button("Open in Mail") { NSWorkspace.shared.open(url) }
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(Array(urls)) }
                        Divider()
                        Button("Move to Trash") { trash(urls) }
                    }
                } primaryAction: { urls in
                    preview.url = urls.first
                }
                .onKeyPress(.space) {
                    guard let url = preview.selection else { return .ignored }
                    preview.url = preview.url == nil ? url : nil
                    return .handled
                }
                .onDeleteCommand { if let url = preview.selection { trash([url]) } }
            }
        }
        .quickLookPreview($preview.url)
    }

    /// "2 min ago" for today's mail, a date for older mail: a test reads the newest mail, and minutes matter there.
    static func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
            : date.formatted(date: .abbreviated, time: .shortened)
    }

    private func trash(_ urls: Set<URL>) {
        for m in mail.messages where urls.contains(m.url) { mail.delete(m) }
        preview.selection = nil
    }

    private func setMail(_ on: Bool) {
        if on { mail.start() } else { mail.stop() }
        model.run(nil) { c in c.config.mail = on; try c.save() }
    }
}

/// The message that Quick Look shows. @State is a macro that the Command Line Tools cannot expand.
final class MailPreview: ObservableObject {
    @Published var url: URL?
    @Published var selection: URL?
}
