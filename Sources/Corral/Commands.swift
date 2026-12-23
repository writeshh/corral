import AppKit
import SwiftUI

/// One command of `corral help` and one row of the Commands page. The list below is the only copy of the
/// command descriptions, so the help text and the page always agree.
struct CommandInfo: Identifiable, Sendable {
    /// Where the Commands page runs the command. `app`: in the app, with the output below the row. `terminal`: in a
    /// new Terminal window, for commands that ask questions, run until Ctrl-C, open an editor, or use the current folder.
    enum Place: Sendable { case app, terminal }

    let syntax: String      // after "corral", with placeholders: db:config [--host h] [--port p]
    let summary: String
    let example: String     // a full command line to copy or run
    var place = Place.app

    var id: String { syntax }
    /// The command names of the row: "start | stop | restart" gives start, stop and restart.
    var names: [String] {
        syntax.components(separatedBy: " | ").compactMap { $0.split(separator: " ").first.map(String.init) }.filter { !$0.hasPrefix("-") }
    }

    /// Commands that remove or stop something. The Commands page asks before it runs them.
    static let askFirst: Set<String> = ["uninstall", "handback", "stop", "forget", "unlink", "unproxy", "php:uninstall", "node:uninstall", "unisolate-node",
                                         "db:drop", "mail:delete", "mail:clear", "uninstall:herd"]

    /// The command name of a command line: "corral db:config --port 3307" gives db:config.
    static func name(of line: String) -> String? {
        let words = line.split(separator: " ")
        guard words.first == "corral" else { return nil }
        return words.dropFirst().first.map(String.init) ?? "help"
    }

    /// The row of a command line, for where it runs. Unknown commands run in Terminal.
    static func info(for line: String) -> CommandInfo? {
        guard let name = name(of: line) else { return nil }
        return all.first { $0.names.contains(name) }
    }
}

struct CommandSection: Identifiable, Sendable {
    let title: String
    let commands: [CommandInfo]
    var id: String { title }
}

extension CommandInfo {
    static let groups: [CommandSection] = [
        CommandSection(title: "Setup", commands: [
            .init(syntax: "install | uninstall", summary: "One-time system setup: the resolver, the loopback alias, and the pf redirect of ports 80 and 443. uninstall removes it.", example: "corral install"),
            .init(syntax: "takeover | handback", summary: "Send .test to Corral, or give it back to Herd.", example: "corral takeover"),
            .init(syntax: "tld [name] [--extra a,b]", summary: "The main TLD of the site URLs, and extra TLDs that every site also answers. Without options: show them. Corral asks for your password to update /etc/resolver.", example: "corral tld test --extra internal"),
            .init(syntax: "loopback [address]", summary: "The address of every site (default 127.0.0.2). A private address, for example 10.200.10.1, is also reachable from containers. Corral asks for your password.", example: "corral loopback"),
            .init(syntax: "trust", summary: "Trust the local CA in your login keychain.", example: "corral trust"),
            .init(syntax: "migrate:herd [--dry-run] [--yes]", summary: "Move from Herd in one step: copy its sites, PHP versions, php.ini values and proxies, quit Herd, take over .test, then check every site.", example: "corral migrate:herd --dry-run", place: .terminal),
            .init(syntax: "migrate:herd --undo", summary: "Give .test back to Herd. Herd's own files never change.", example: "corral migrate:herd --undo", place: .terminal),
            .init(syntax: "import:herd", summary: "Only copy the Herd settings (the first part of migrate:herd).", example: "corral import:herd"),
            .init(syntax: "uninstall:herd [--dry-run] [--yes] [--remove-ca] [--include-services]", summary: "Remove Herd after a move: its helper, sudoers file, shell lines and settings. Herd.app and its folder go to the Trash. Shows the list and asks first.", example: "corral uninstall:herd --dry-run", place: .terminal),
        ]),
        CommandSection(title: "Services", commands: [
            .init(syntax: "start | stop | restart", summary: "Start, stop, or restart nginx, dnsmasq and php-fpm.", example: "corral restart"),
            .init(syntax: "status", summary: "The state of each service, and whether .test goes to Corral.", example: "corral status"),
            .init(syntax: "check", summary: "Request every PHP site and name the cause of each error (database, composer, the pf redirect, …).", example: "corral check"),
        ]),
        CommandSection(title: "Sites", commands: [
            .init(syntax: "sites", summary: "List the sites, with URL, PHP version and document root. Also lists portless apps.", example: "corral sites"),
            .init(syntax: "park [dir] | forget [dir]", summary: "Serve every subfolder of dir as <folder>.<tld>, or stop. The current folder by default.", example: "corral park ~/Sites", place: .terminal),
            .init(syntax: "link [name] | unlink [name]", summary: "Serve the current folder as <name>.<tld>, with the PHP version, HTTPS, and database of its .corral.json.", example: "corral link", place: .terminal),
            .init(syntax: "clone <repository> [folder] [--no-setup]", summary: "Clone a Git repository into the parked folder, serve it, apply its .corral.json, and set up a Laravel or WordPress project.", example: "corral clone git@github.com:acme/blog.git", place: .terminal),
            .init(syntax: "delete [site] [--yes]", summary: "Move the folder of a site to the Trash and remove its settings. The database stays. Corral asks first, unless you add --yes.", example: "corral delete old-shop", place: .terminal),
            .init(syntax: "worktree <branch> [site] [--shared-database]", summary: "Make a Git worktree with its own address, its own copy of the MySQL database, and copies of .env, vendor and node_modules.", example: "corral worktree feature/login shop", place: .terminal),
            .init(syntax: "worktree:remove [site] [--keep-database] [--yes]", summary: "Remove a worktree and the database that Corral made for it. The branch stays. Git refuses when it has changes that are not committed.", example: "corral worktree:remove feature-login.shop", place: .terminal),
            .init(syntax: "favorite [site] | unfavorite [site]", summary: "Show a site first in the site list of the app, or not.", example: "corral favorite shop"),
            .init(syntax: "group [name] [site] | ungroup [site]", summary: "Put a site in your own group in the site list of the app. Without a name: list the groups.", example: "corral group Clients shop"),
            .init(syntax: "parked | links | proxies", summary: "List the parked folders, the linked folders, or the proxy sites.", example: "corral parked"),
            .init(syntax: "proxy <name> <url>", summary: "Serve a dev server as <name>.<tld>.", example: "corral proxy shop http://127.0.0.1:3000"),
            .init(syntax: "unproxy <name>", summary: "Remove a proxy site.", example: "corral unproxy shop"),
            .init(syntax: "secure [site] [--cert file] [--key file] | unsecure [site]", summary: "Serve a site over HTTPS, or stop. The site of the current folder by default. --cert uses your own PEM certificate, and --key its key if that is another file.", example: "corral secure shop"),
            .init(syntax: "secured", summary: "List the secured sites with the expiry date of each certificate. Renews the certificates that expire soon.", example: "corral secured"),
            .init(syntax: "drivers", summary: "The sites that use a custom Valet driver: LocalValetDriver.php in the site folder, or a <Name>ValetDriver.php in the Drivers folder of Corral.", example: "corral drivers"),
            .init(syntax: "directory-listing [on|off]", summary: "Show the files of a folder that has no index file (default off).", example: "corral directory-listing on"),
            .init(syntax: "init", summary: "Write the PHP version, HTTPS, and database of the site in the current folder to its .corral.json. On a clone, corral link applies it.", example: "corral init", place: .terminal),
            .init(syntax: "which [folder] | which-php [site]", summary: "The site that serves a folder, with its document root. which-php: the php binary of a site.", example: "corral which", place: .terminal),
            .init(syntax: "site:env [list|get <KEY>|set <KEY> <value>|unset <KEY>]", summary: "Read or change the .env file of the site in the current folder.", example: "corral site:env get APP_URL", place: .terminal),
            .init(syntax: "open [site]", summary: "Open a site in the browser.", example: "corral open shop"),
            .init(syntax: "edit [site]", summary: "Open the site folder in $VISUAL or $EDITOR.", example: "corral edit", place: .terminal),
            .init(syntax: "share [site] [--with cloudflared|ngrok|expose]", summary: "Share a site on a public URL through a tunnel tool that you install. Without --with, Corral uses the first of these in PATH.", example: "corral share shop", place: .terminal),
        ]),
        CommandSection(title: "Dev servers", commands: [
            .init(syntax: "run [--name n] [--port p] <command>", summary: "Run a dev server and serve it at https://<folder>.<tld> until it stops. Corral picks a free port and sets PORT. Use --port for servers that ignore PORT.", example: "corral run npm run dev", place: .terminal),
            .init(syntax: "dev [site] | dev:stop [site]", summary: "Start or stop the \"dev\" command of a site's .corral.json in the background.", example: "corral dev shop"),
            .init(syntax: "dev:list", summary: "List the sites with a dev command, when it starts, and if it runs.", example: "corral dev:list"),
            .init(syntax: "dev:when <corral|visit|manual> [site]", summary: "When dev commands start: with Corral, on the first request (then stop after 30 minutes without requests), or manually. Without a site: for all sites. corral dev:when default <site> removes a site's choice.", example: "corral dev:when visit"),
        ]),
        CommandSection(title: "PHP", commands: [
            .init(syntax: "php:list", summary: "The installed PHP versions (Corral builds only).", example: "corral php:list"),
            .init(syntax: "php:install <ver>", summary: "Download a static PHP build.", example: "corral php:install 8.4"),
            .init(syntax: "php:uninstall <ver>", summary: "Remove a PHP version that Corral installed.", example: "corral php:uninstall 8.3"),
            .init(syntax: "php:update [ver|all]", summary: "Install the newest build of a PHP version (all by default). Keeps php.ini.", example: "corral php:update"),
            .init(syntax: "use <ver>", summary: "Set the global PHP version.", example: "corral use 8.5"),
            .init(syntax: "isolate <ver> [site] | unisolate [site]", summary: "Give a site its own PHP version, or use the global version again.", example: "corral isolate 8.4 shop"),
            .init(syntax: "ini [ver]", summary: "Open the php.ini of a version (the PHP of the site in the current folder by default) in $VISUAL or $EDITOR, else in the default app.", example: "corral ini 8.5", place: .terminal),
            .init(syntax: "ini:get [key] [--php ver]", summary: "Show a php.ini value, or without a key the values of Settings > PHP. The global version by default.", example: "corral ini:get memory_limit"),
            .init(syntax: "ini:set <key> <value> [--php ver]", summary: "Change a php.ini value after PHP accepts it, then reload php-fpm.", example: "corral ini:set memory_limit 2048M"),
            .init(syntax: "fpm [--php ver] [--pm dynamic|ondemand|static] [--max-children n] [--timeout s] [--slowlog s]", summary: "The PHP-FPM pool of a version: process manager, maximum processes, request timeout and slow log (seconds, 0 = off). Without options: show them.", example: "corral fpm --max-children 10"),
        ]),
        CommandSection(title: "Node.js", commands: [
            .init(syntax: "node:list", summary: "The Node.js versions that Corral and nvm installed.", example: "corral node:list"),
            .init(syntax: "node:install [ver]", summary: "Download a Node.js version from nodejs.org: 22, 22.11.0, lts/* or lts/jod. Without a version: the .nvmrc of the current folder, else the newest LTS version.", example: "corral node:install 24"),
            .init(syntax: "node:uninstall <ver>", summary: "Remove a Node.js version that Corral installed, with its global npm packages.", example: "corral node:uninstall 22"),
            .init(syntax: "node:use <ver|system>", summary: "Set the global Node.js version. system: use your own Node.js again, for example from nvm or Homebrew (default).", example: "corral node:use 24"),
            .init(syntax: "isolate-node <ver> [site] | unisolate-node [site]", summary: "Give a site its own Node.js version: Corral writes it to the site's .nvmrc. unisolate-node removes the file.", example: "corral isolate-node 22 shop"),
            .init(syntax: "isolated-node", summary: "List the sites with a .nvmrc and the version that each one uses.", example: "corral isolated-node"),
            .init(syntax: "which-node [site]", summary: "The node binary of a site, or of the current folder.", example: "corral which-node shop"),
        ]),
        CommandSection(title: "Xdebug and profiling", commands: [
            .init(syntax: "xdebug [on|off] [--mode m] [--host h] [--port n] [--start yes|trigger] [--profile on|off] [--detect on|off]", summary: "The debug pool: a second php-fpm with Xdebug. A request goes to it only with an XDEBUG_SESSION or XDEBUG_TRIGGER cookie or query argument.", example: "corral xdebug on"),
            .init(syntax: "debug <script> [args]", summary: "Run a PHP script with Xdebug and the PHP version of the site in the current folder.", example: "corral debug artisan migrate", place: .terminal),
            .init(syntax: "coverage <script> [args]", summary: "Run a PHP script with xdebug.mode=coverage.", example: "corral coverage vendor/bin/pest --coverage", place: .terminal),
            .init(syntax: "profile <url>", summary: "Request a URL with an XDEBUG_PROFILE cookie and print the cachegrind file it wrote.", example: "corral profile https://shop.test"),
            .init(syntax: "profiles", summary: "List the profiler files. Corral deletes them after 7 days, and the oldest above 1 GB.", example: "corral profiles"),
        ]),
        CommandSection(title: "Insights", commands: [
            .init(syntax: "dumps [on|off]", summary: "Send dump() and dd() output to Insights > Dumps, not to the page.", example: "corral dumps on"),
            .init(syntax: "queries [on|off]", summary: "Record the SQL queries, HTTP calls, cache and queue events of Laravel and WordPress requests for Insights > Requests.", example: "corral queries on"),
            .init(syntax: "queries:list [n]", summary: "Print what the newest n requests recorded (default 1).", example: "corral queries:list 3"),
            .init(syntax: "queries:watch", summary: "Print each new request as it is recorded, until Ctrl-C. With --json: one JSON line each.", example: "corral queries:watch", place: .terminal),
            .init(syntax: "queries:analyze [n]", summary: "Name N+1 queries, duplicate queries, slow queries (100 ms) and slow HTTP calls (1 s) in the newest n requests (default 20).", example: "corral queries:analyze"),
        ]),
        CommandSection(title: "WordPress and Laravel", commands: [
            .init(syntax: "wp:setup [name]", summary: "Set up WordPress in the current folder: database, core, config, HTTPS, debug settings. Uses Corral's wp and php.", example: "corral wp:setup", place: .terminal),
            .init(syntax: "wp:defaults [--user u] [--password p] [--email e] [--locale l] [--prefix p]", summary: "The admin user, password, email, locale and table prefix of wp:setup. Without options: show them.", example: "corral wp:defaults --locale sv_SE"),
            .init(syntax: "wp:import <dump> [name]", summary: "Import a SQL dump (.sql or .sql.gz) into the site's database, then replace the old address with https://<name>.<tld>. Needs wp-config.php.", example: "corral wp:import ~/Downloads/dump.sql.gz", place: .terminal),
            .init(syntax: "laravel:setup [name] [--seed]", summary: "Set up a cloned Laravel project: composer, .env, key, database, migrations, npm build, HTTPS.", example: "corral laravel:setup", place: .terminal),
            .init(syntax: "new <name> [options]", summary: "Create a Laravel project with laravel new in the parked folder, then serve it at https://<name>.<tld>. Corral adds --no-boost unless you pass --boost.", example: "corral new shop", place: .terminal),
            .init(syntax: "tinker [site]", summary: "Run php artisan tinker with the site's PHP version.", example: "corral tinker", place: .terminal),
        ]),
        CommandSection(title: "Databases", commands: [
            .init(syntax: "db:config [--host h] [--port p] [--user u] [--password p]", summary: "The MySQL server of the db commands, wp:setup and laravel:setup (default 127.0.0.1, port 3306, user root, no password). Without options: show it.", example: "corral db:config --port 3307"),
            .init(syntax: "db:list", summary: "List the databases on the MySQL server of db:config.", example: "corral db:list"),
            .init(syntax: "db:create [name]", summary: "Create a database. Without a name: the database of the site in the current folder.", example: "corral db:create shop"),
            .init(syntax: "db:drop [name] [--yes]", summary: "Drop a database. Corral asks first, unless you add --yes.", example: "corral db:drop shop", place: .terminal),
            .init(syntax: "db [name]", summary: "Open a database in the app for mysql:// links, for example TablePlus. Without a name: the database of the site in the current folder.", example: "corral db shop"),
        ]),
        CommandSection(title: "Mail", commands: [
            .init(syntax: "mail:catch [on|off]", summary: "Catch mail on 127.0.0.1:2525 while the menu bar app runs.", example: "corral mail:catch on"),
            .init(syntax: "mail [inbox] [--to t] [--from f] [--subject s]", summary: "List caught mail, newest first. The filters match a part of the header, in any case.", example: "corral mail"),
            .init(syntax: "mail:show [n] [--format raw|text|html|json] | mail:links [n]", summary: "Print message n (1 = newest) as raw .eml, its text or HTML part, or JSON. mail:links: only its links.", example: "corral mail:show 1 --format text"),
            .init(syntax: "mail:latest [inbox] [filters] [--format f]", summary: "Print the newest message that matches, like mail:show.", example: "corral mail:latest"),
            .init(syntax: "mail:wait [inbox] [--timeout s]", summary: "Wait for the next mail (60 s by default) and print it as in mail.", example: "corral mail:wait", place: .terminal),
            .init(syntax: "mail:attachments [n] [folder]", summary: "Save the attachments of message n (1 = newest) to the folder (current by default).", example: "corral mail:attachments 1 ~/Downloads"),
            .init(syntax: "mail:use [name]", summary: "Send the site's mail to Corral (Laravel: .env, WordPress: a mu-plugin).", example: "corral mail:use shop"),
            .init(syntax: "mail:delete <n>", summary: "Delete message n.", example: "corral mail:delete 1"),
            .init(syntax: "mail:clear", summary: "Delete all caught mail.", example: "corral mail:clear"),
        ]),
        CommandSection(title: "Tools and app", commands: [
            .init(syntax: "tools", summary: "The versions of composer, wp, laravel, and cpx.", example: "corral tools"),
            .init(syntax: "tools:update [name]", summary: "Update composer, wp, laravel, or cpx (all by default). laravel:update is the same for laravel.", example: "corral tools:update"),
            .init(syntax: "app [--login on|off] [--dock on|off] [--auto-update on|off] [--editor name|default]", summary: "Open Corral at login, show it in the Dock, install updates automatically, and choose the editor that Insights opens files in. Without options: show them.", example: "corral app --dock on"),
            .init(syntax: "update", summary: "Install the newest release from GitHub.", example: "corral update"),
            .init(syntax: "mcp", summary: "Run an MCP server on stdin and stdout for coding agents.", example: "claude mcp add corral -- corral mcp", place: .terminal),
        ]),
    ]

    static var all: [CommandInfo] { groups.flatMap(\.commands) }

    /// `corral help`: the groups, each command with its summary wrapped beside it.
    static var usage: String {
        let width = 31, wrap = 110 - width
        var out = "Corral: local PHP sites on .<tld>, Herd-style.\n"
        for group in groups {
            out += "\n\(group.title)\n"
            for c in group.commands {
                let lines = wrapped(c.summary, wrap)
                let head = "  " + c.syntax
                if head.count < width - 1 {
                    out += head.padding(toLength: width, withPad: " ", startingAt: 0) + lines[0] + "\n"
                } else {
                    out += head + "\n" + String(repeating: " ", count: width) + lines[0] + "\n"
                }
                for line in lines.dropFirst() { out += String(repeating: " ", count: width) + line + "\n" }
            }
        }
        out += """

        Add --json to \(CLI.jsonCommands.sorted().joined(separator: ", ")) for output that scripts can read.
        Run with no arguments to launch the menu bar app.
        """
        return out
    }

    /// Words joined into lines of at most `width` characters.
    static func wrapped(_ text: String, _ width: Int) -> [String] {
        var lines = [""]
        for word in text.split(separator: " ") {
            if !lines[lines.count - 1].isEmpty && lines[lines.count - 1].count + 1 + word.count > width { lines.append("") }
            lines[lines.count - 1] += (lines[lines.count - 1].isEmpty ? "" : " ") + word
        }
        return lines
    }
}

// MARK: Commands page

/// Runs a command line of the Commands page. Corral's bin folder comes first in PATH, so `corral`, `php`, `composer`
/// and `wp` are Corral's. The command runs in the home folder.
enum CommandRunner {
    static var path: String { [Corral().binDir, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":") }

    /// Runs the line in sh and returns its exit code and output (stdout and stderr together).
    static func run(_ line: String) -> (status: Int32, output: String) {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("corral-command-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: out.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: out) }
        guard let handle = try? FileHandle(forWritingTo: out) else { return (1, "Cannot write the output file.") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", line]
        p.environment = ProcessInfo.processInfo.environment.merging(["PATH": path]) { $1 }
        p.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        (p.standardOutput, p.standardError, p.standardInput) = (handle, handle, FileHandle.nullDevice)
        do { try p.run() } catch { return (1, error.localizedDescription) }
        p.waitUntilExit()
        try? handle.close()
        return (p.terminationStatus, (try? String(contentsOf: out, encoding: .utf8)) ?? "")
    }

    /// Opens the line in a new Terminal window, in the home folder. The window keeps a shell after the command ends.
    /// A .command file needs no Apple Events permission. It deletes itself when it starts.
    static func openInTerminal(_ line: String) throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("corral-\(UUID().uuidString).command")
        let quotedPath = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        try "#!/bin/sh\nrm -f \"$0\"\ncd ~\nexport PATH=\(quotedPath)\n\(line)\nexec \"${SHELL:-/bin/zsh}\" -l\n"
            .write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        NSWorkspace.shared.open(file)
    }
}

/// Every corral command, in groups: what it does, and a command line to copy or run.
struct CommandsView: View {
    @ObservedObject var model: Model

    private var sections: [CommandSection] {
        let words = model.commandFilter.lowercased().split(separator: " ")
        guard !words.isEmpty else { return CommandInfo.groups }
        return CommandInfo.groups.compactMap { group in
            let list = group.commands.filter { c in
                let text = "\(group.title) \(c.syntax) \(c.summary) \(c.example)".lowercased()
                return words.allSatisfy { text.contains($0) }
            }
            return list.isEmpty ? nil : CommandSection(title: group.title, commands: list)
        }
    }

    var body: some View {
        SettingsPage {
            Footer("Edit a command line, then copy it or run it. Commands that ask questions, run until you stop them, or use the current folder open in Terminal. Run in Terminal opens it in your home folder: change to a site folder first where a command needs one.")
            if sections.isEmpty {
                Text("No command matches \u{201C}\(model.commandFilter)\u{201D}.").foregroundStyle(Color.inkMuted).padding(.horizontal, 12)
            }
            ForEach(sections) { group in
                Card(group.title) {
                    ForEach(group.commands) { CommandRow(info: $0, model: model) }
                }
            }
        }
    }
}

struct CommandRow: View {
    let info: CommandInfo
    @ObservedObject var model: Model
    @State private var line = ""
    @State private var running = false
    @State private var result: (status: Int32, output: String)?

    /// Where the line runs: the row of the typed command decides, so an edited line still runs in the right place.
    private var place: CommandInfo.Place { CommandInfo.info(for: line)?.place ?? .terminal }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(info.syntax).font(.system(size: 12, weight: .medium, design: .monospaced)).textSelection(.enabled)
            Text(info.summary).rowHelp().fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField("Command", text: $line).font(.system(size: 12, design: .monospaced)).labelsHidden().designField()
                    .onSubmit(run)
                Button(action: copy) { Label("Copy", systemImage: "doc.on.doc") }
                    .help("Copy the command line")
                Button(action: run) {
                    Label(place == .app ? "Run" : "Run in Terminal", systemImage: place == .app ? "play" : "terminal")
                        .frame(minWidth: 150) // the same width in every row, so the command fields line up
                }
                .disabled(running || line.trimmingCharacters(in: .whitespaces).isEmpty)
                .help(place == .app ? "Run it here and show the output" : "Open it in a new Terminal window")
            }
            if running {
                ProgressView().controlSize(.small)
            } else if let result {
                VStack(alignment: .leading, spacing: 4) {
                    Text(result.status == 0 ? "Done" : "Exit code \(result.status)")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(result.status == 0 ? Color.inkMuted : .red)
                    if !result.output.isEmpty {
                        ScrollView {
                            Text(result.output.trimmingCharacters(in: .newlines))
                                .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(8)
                        }
                        .frame(maxHeight: 220)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(Color.surface, in: .rect(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.border) }
                    }
                }
            }
        }
        .settingRow()
        .onAppear { if line.isEmpty { line = info.example } }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(line, forType: .string)
        model.notice = "Copied \(line)"
    }

    private func run() {
        let line = line.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty, !running else { return }
        if let name = CommandInfo.name(of: line), CommandInfo.askFirst.contains(name) {
            let alert = NSAlert()
            alert.messageText = "Run \(line)?"
            alert.informativeText = "This command removes or stops something."
            alert.addButton(withTitle: "Run").hasDestructiveAction = true
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        guard place == .app else {
            do { try CommandRunner.openInTerminal(line) } catch { model.error = error.localizedDescription }
            return
        }
        running = true
        Task.detached {
            let r = CommandRunner.run(line)
            await MainActor.run {
                result = r
                running = false
                model.refresh() // the command may have changed settings or sites
            }
        }
    }
}
