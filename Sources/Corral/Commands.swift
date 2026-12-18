import Foundation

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
    static let askFirst: Set<String> = ["uninstall", "handback", "stop", "forget", "unlink", "unproxy", "php:uninstall",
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
            .init(syntax: "parked | links | proxies", summary: "List the parked folders, the linked folders, or the proxy sites.", example: "corral parked"),
            .init(syntax: "proxy <name> <url>", summary: "Serve a dev server as <name>.<tld>.", example: "corral proxy shop http://127.0.0.1:3000"),
            .init(syntax: "unproxy <name>", summary: "Remove a proxy site.", example: "corral unproxy shop"),
            .init(syntax: "secure [site] | unsecure [site]", summary: "Serve a site over HTTPS, or stop. The site of the current folder by default.", example: "corral secure shop"),
            .init(syntax: "secured", summary: "List the secured sites with the expiry date of each certificate. Renews the certificates that expire soon.", example: "corral secured"),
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
            .init(syntax: "tools", summary: "The versions of composer, wp, and laravel.", example: "corral tools"),
            .init(syntax: "tools:update [name]", summary: "Update composer, wp, or laravel (all by default). laravel:update is the same for laravel.", example: "corral tools:update"),
            .init(syntax: "app [--login on|off] [--dock on|off] [--auto-update on|off]", summary: "Open Corral at login, show it in the Dock, and install updates automatically. Without options: show them.", example: "corral app --dock on"),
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
