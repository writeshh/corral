import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Opens a file at a line in an editor on this Mac. macOS itself can open a file, but not at a line, so each family of editors
/// needs its own command. The command line tool inside the app is used, not a URL such as vscode://: VS Code asks before it opens one.
struct Editor: Equatable, Sendable {
    let id: String   // bundle id
    let name: String
    let app: URL

    /// The command that opens a file at a line, or nil for an app that Corral does not know.
    static func command(app: URL, id: String, file: String, line: Int) -> [String]? {
        let contents = app.path + "/Contents", place = "\(file):\(line)"
        func tool(_ path: String) -> String? { FileManager.default.isExecutableFile(atPath: contents + path) ? contents + path : nil }
        // VS Code and the editors made from it (Cursor, Windsurf, VSCodium, Antigravity): product.json names the tool. In Insiders the tool is "code".
        if let data = FileManager.default.contents(atPath: contents + "/Resources/app/product.json"),
           let product = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let own = product["applicationName"] as? String {
            return [own, "code"].lazy.compactMap { tool("/Resources/app/bin/" + $0) }.first.map { [$0, "--goto", place] }
        }
        if id.hasPrefix("com.jetbrains.") { return ["/usr/bin/open", "-na", app.path, "--args", "--line", String(line), file] }
        if id.hasPrefix("com.sublimetext.") { return tool("/SharedSupport/bin/subl").map { [$0, place] } }
        if id.hasPrefix("dev.zed.") { return tool("/MacOS/cli").map { [$0, place] } }
        if id == "com.apple.dt.Xcode" { return ["/usr/bin/xed", "-l", String(line), file] }
        return nil
    }

    /// The editors on this Mac that open PHP files and that Corral can send to a line.
    static var all: [Editor] {
        guard let php = UTType(filenameExtension: "php") else { return [] }
        var seen: Set<String> = []
        return NSWorkspace.shared.urlsForApplications(toOpen: php).compactMap(Editor.init).filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The choice in Settings: a bundle id, or empty for the app that macOS uses for the file.
    static var chosen: String { CLI.appDefaults.string(forKey: "editor") ?? "" }

    init?(_ app: URL) {
        guard let id = Bundle(url: app)?.bundleIdentifier, Self.command(app: app, id: id, file: "", line: 1) != nil else { return nil }
        (self.id, self.name, self.app) = (id, app.deletingPathExtension().lastPathComponent, app)
    }

    /// "/sites/shop/Cart.php:41" -> the file and the line. nil for a text without a position, such as WordPress function names.
    static func position(_ text: String) -> (file: String, line: Int)? {
        guard text.hasPrefix("/"), let colon = text.lastIndex(of: ":"), let line = Int(text[text.index(after: colon)...]) else { return nil }
        return (String(text[..<colon]), line)
    }

    /// Opens the file in the chosen editor, else in the default app of the file. An app without a known command opens the file without the line.
    static func open(_ file: String, line: Int, in chosen: String = chosen) throws {
        guard FileManager.default.fileExists(atPath: file) else { throw CorralError("\(file) does not exist.") }
        let url = URL(fileURLWithPath: file)
        guard let editor = all.first(where: { $0.id == chosen }) ?? NSWorkspace.shared.urlForApplication(toOpen: url).flatMap(Editor.init),
              let command = command(app: editor.app, id: editor.id, file: file, line: line)
        else { NSWorkspace.shared.open(url); return }
        _ = try Corral.sh(command[0], Array(command.dropFirst()))
        NSWorkspace.shared.open(editor.app) // to the front: the tool opens the file, but the window can stay behind Corral's
    }

    /// Source files with a line number: "app/Cart.php:41" in a message, "app/Cart.php(41)" in a stack frame.
    private static let places = try! NSRegularExpression(pattern: #"([^\s"'`()\[\]{}<>:,;]+\.(?:php|phtml|inc|module|twig|js|ts|jsx|tsx|vue))(?::|\()(\d+)\)?"#)

    /// The text with a link on each source file that exists, for `openPlaces`. A relative path starts at `root`.
    static func linked(_ text: String, root: String) -> AttributedString {
        var out = AttributedString(), end = text.startIndex
        for match in places.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let all = Range(match.range, in: text), let path = Range(match.range(at: 1), in: text), let line = Range(match.range(at: 2), in: text) else { continue }
            let file = text[path].hasPrefix("/") ? String(text[path]) : root.isEmpty ? "" : root + "/" + text[path]
            guard FileManager.default.fileExists(atPath: file) else { continue }
            var link = URLComponents()
            (link.scheme, link.path, link.fragment) = ("corral-file", file, String(text[line]))
            out += AttributedString(String(text[end..<all.lowerBound]))
            var piece = AttributedString(String(text[all]))
            piece.link = link.url
            piece.foregroundColor = .inkMuted
            piece.underlineStyle = .single
            out += piece
            end = all.upperBound
        }
        return out + AttributedString(String(text[end...]))
    }
}

extension Model {
    /// Opens a file at a line, off the main thread: the tool of an editor needs up to a second.
    func openFile(_ file: String, line: Int) {
        Task.detached {
            do { try Editor.open(file, line: line) } catch { let text = error.localizedDescription; await MainActor.run { self.error = text } }
        }
    }
}

extension View {
    /// The links of `Editor.linked` inside this view open in the editor.
    func openPlaces(_ model: Model) -> some View {
        environment(\.openURL, OpenURLAction { url in
            guard url.scheme == "corral-file", let line = url.fragment.flatMap({ Int($0) }) else { return .systemAction }
            model.openFile(url.path, line: line)
            return .handled
        })
    }
}
