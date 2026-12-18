import AppKit

enum CLI {
    static let usage = """
    Corral: local PHP sites on .<tld>, Herd-style.

      install | uninstall          one-time system setup (resolver, loopback alias, pf 80/443 redirect)
      takeover | handback          send .test to Corral, or give it back to Herd
      migrate:herd [--dry-run]     move from Herd in one step: copy its sites, PHP versions, php.ini values
                   [--yes]         and proxies, quit Herd, take over .test, then check every site
      migrate:herd --undo          give .test back to Herd. Herd's own files never change.
      import:herd                  only copy the Herd settings (the first part of migrate:herd)
      uninstall:herd [--dry-run] [--yes] [--remove-ca] [--include-services]
                                   remove Herd after a move: its helper, sudoers file, shell lines and settings.
                                   Herd.app and its folder go to the Trash. Shows the list and asks first.
      start | stop | restart       nginx, dnsmasq, php-fpm
      status                       service state
      park [dir] | forget [dir]    serve every subfolder of dir as <folder>.<tld>
      link [name] | unlink [name]  serve the current folder as <name>.<tld>, with the PHP version, HTTPS, and database of its .corral.json
      proxy <name> <url>           serve a dev server as <name>.<tld>, for example
                                   corral proxy shop http://shop.localhost:1355
      unproxy <name>               remove a proxy site
      run [--name n] [--port p] <command>
                                   run a dev server and serve it at https://<folder>.<tld> until it stops,
                                   for example corral run npm run dev. Corral picks a free port and sets PORT.
                                   Use --port for servers that ignore PORT, such as Vite.
      init                         write the PHP version, HTTPS, and database of the site in the current folder to
                                   its .corral.json. Commit the file. On a clone, `corral link` applies it.
      dev [site] | dev:stop [site] start or stop the "dev" command of a site's .corral.json in the background
      dev:list                     list the sites with a dev command, when it starts, and if it runs
      dev:when <corral|visit|manual> [site]
                                   when dev commands start: with Corral, on the first request (then stop after
                                   30 minutes without requests, while the menu bar app runs), or manually.
                                   Without a site: for all sites. corral dev:when default <site> removes a site's choice.
      sites                        list sites
      parked | links | proxies     list the parked folders, the linked folders, or the proxy sites
      which [folder]               the site that serves a folder (the current folder by default), with its document root
      which-php [site]             the php binary of a site
      site:env [list] | site:env get <KEY> | site:env set <KEY> <value> | site:env unset <KEY>
                                   read or change the .env file of the site in the current folder
      check                        request every PHP site and name the cause of each error (database, composer, …)
      secure [site] | unsecure [site]
      secured                      list secured sites with the expiry date of each certificate
      use <ver>                    set the global PHP version
      isolate <ver> [site] | unisolate [site]
      php:list                     installed PHP versions (Corral builds only)
      php:install <ver>            download a static PHP build, for example 8.4
      php:uninstall <ver>          remove a PHP version that Corral installed
      php:update [ver|all]         install the newest build of a PHP version (all by default)
      ini [ver]                    open php.ini of a version (the PHP of the site in the current folder by default)
                                   in $VISUAL or $EDITOR, else in the default app
      xdebug [on|off] [--mode m] [--host h] [--port n] [--start yes|trigger] [--profile on|off] [--detect on|off]
                                   debug pool: a second php-fpm with Xdebug. A request goes to it only
                                   with an XDEBUG_SESSION or XDEBUG_TRIGGER cookie or query argument.
      profile <url>                request a URL with an XDEBUG_PROFILE cookie and print the cachegrind file it wrote
      profiles                     list profiler files. Corral deletes them after 7 days, and the oldest above 1 GB.
      queries [on|off]             record the SQL queries, HTTP calls, cache and queue events of Laravel and
                                   WordPress requests for Insights > Requests
      queries:list [n]             print what the newest n requests recorded (default 1)
      queries:watch                print each new request as it is recorded, until Ctrl-C. With --json: one JSON line each.
      queries:analyze [n]          name N+1 queries, duplicate queries, slow queries (100 ms) and slow HTTP calls (1 s)
                                   in the newest n requests (default 20)
      wp:defaults [--user u] [--password p] [--email e] [--locale l] [--prefix p]
                                   the admin user, password, email, locale and table prefix of wp:setup
      wp:import <dump> [name]      import a SQL dump (.sql or .sql.gz) into the site's database, then replace
                                   the old address with https://<name>.<tld>. Needs wp-config.php.
      wp:setup [name]              set up WordPress in the current folder: database, core, config, HTTPS,
                                   debug settings. Uses Corral's wp and php.
      laravel:setup [name] [--seed]  set up a cloned Laravel project: composer, .env, key, database,
                                   migrations, npm build, HTTPS. Uses Corral's composer and php.
      new <name> [options]         create a Laravel project with `laravel new` in the parked folder (the current
                                   folder if it is parked), then serve it at https://<name>.<tld>. Options go to
                                   the installer. Corral adds --no-boost unless you pass --boost.
      mail [inbox] [--to t] [--from f] [--subject s]
                                   list caught mail, newest first (the menu bar app catches it on 127.0.0.1:2525).
                                   The filters match a part of the header, in any case. Numbers stay as in the full list.
      mail:show [n] [--format raw|text|html|json] | mail:links [n]
                                   print message n (1 = newest) as raw .eml, its text or HTML part, or JSON; or only its links
      mail:latest [inbox] [filters] [--format f]   print the newest message that matches, like mail:show
      mail:delete <n>              delete message n
      mail:wait [inbox] [--timeout s]  wait for the next mail (60 s by default) and print it as in `mail`
      mail:attachments [n] [folder]    save the attachments of message n (1 = newest) to the folder (current by default)
      mail:use [name]              send the site's mail to Corral (Laravel: .env, WordPress: a mu-plugin)
      mail:clear                   delete all caught mail
      tinker [site]                run php artisan tinker with the site's PHP version
      edit [site]                  open the site folder (the current folder by default) in $VISUAL or $EDITOR
      debug <script> [args]        run a PHP script with Xdebug and the PHP version of the site in the current
                                   folder, for example corral debug artisan migrate
      coverage <script> [args]     the same with xdebug.mode=coverage, for example corral coverage vendor/bin/pest --coverage
      share [site] [--with cloudflared|ngrok|expose]
                                   share a site on a public URL through a tunnel tool that you install.
                                   Without --with, Corral uses the first of these in PATH.
      db [name]                    open a database in the app for mysql:// links, for example TablePlus.
                                   Without a name: the database of the site in the current folder (.env or wp-config.php)
      db:list                      list the databases on the MySQL server of db:config
      db:config [--host h] [--port p] [--user u] [--password p]
                                   the MySQL server of the db commands, wp:setup and laravel:setup
                                   (default 127.0.0.1, port 3306, user root, no password)
      db:create [name] | db:drop [name] [--yes]
                                   create or drop a database. db:drop asks first.
      mcp                          run an MCP server on stdin and stdout for coding agents, for example
                                   claude mcp add corral -- corral mcp
      tools                        versions of composer, wp, and laravel
      tools:update [name]          update composer, wp, or laravel (all by default). laravel:update is the same for laravel.
      open [site]
      trust                        trust the local CA in your login keychain
      update                       install the newest release from GitHub

    Add --json to status, sites, secured, php:list, queries:watch or queries:analyze for output that scripts can read.
    Run with no arguments to launch the menu bar app.
    """

    static let jsonCommands: Set<String> = ["status", "start", "restart", "sites", "secured", "php:list", "queries:watch", "queries:analyze"]

    /// Sorted keys and no escaped slashes: stable output that diffs well and reads well.
    static func jsonText(_ value: Any) -> String {
        let data = try! JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    static func printJSON(_ value: Any) { print(jsonText(value)) }

    static func statusRecord(_ corral: Corral) -> [String: Any] {
        [
            "services": corral.status().map { ["name": $0.0, "running": $0.1] },
            "testGoesToCorral": corral.ownsTest,
            "missingResolvers": corral.missingResolvers(),
        ]
    }

    /// One record for each site: kind "php", "proxy" or "portless".
    static func siteRecords(_ corral: Corral, portless: [PortlessApp] = Corral.portlessApps()) -> [[String: Any]] {
        let installed = corral.phpVersions()
        return corral.sites().map { s in
            var r: [String: Any] = ["name": s.name, "url": corral.url(s).absoluteString, "secured": corral.isSecured(s)]
            if let proxy = s.proxy {
                r["kind"] = "proxy"
                r["proxy"] = proxy.absoluteString
            } else {
                r["kind"] = "php"
                r["path"] = s.path
                r["docroot"] = s.docroot
                r["php"] = corral.php(for: s, installed) ?? NSNull()
            }
            return r
        } + portless.map { ["name": $0.host, "url": $0.url.absoluteString, "kind": "portless", "port": $0.port] }
    }

    static func securedRecords(_ corral: Corral, renewed: [String]) -> [[String: Any]] {
        corral.sites().filter(corral.isSecured).map { s in
            [
                "host": corral.host(s),
                "expires": corral.certExpiry(corral.certPath(s)).map { $0.ISO8601Format() } ?? NSNull(),
                "renewed": renewed.contains(s.name),
            ] as [String: Any]
        }
    }

    static func run(_ args: [String]) -> Int32 {
        var args = args
        let json = args.contains("--json")
        args.removeAll { $0 == "--json" }
        if json, !jsonCommands.contains(args.first ?? "") {
            FileHandle.standardError.write(Data("corral: --json works with \(jsonCommands.sorted().joined(separator: ", ")).\n".utf8))
            return 1
        }
        let corral = Corral()
        let cwd = FileManager.default.currentDirectoryPath
        let arg1 = args.count > 1 ? args[1] : nil
        let arg2 = args.count > 2 ? args[2] : nil
        do {
            switch args[0] {
            case "install":
                try corral.install()
                if try corral.addToPath() { print("Put Corral's bin folder first in PATH in ~/.zshrc. Open a new terminal.") }
                let names = corral.dnsNames(corral.sites()).map { "*.\($0)" }.joined(separator: ", ")
                print("Installed. \(names) -> \(Corral.loopback), ports 80/443 -> \(Corral.httpPort)/\(Corral.httpsPort).")
            case "uninstall":
                corral.stop()
                try corral.runAsAdmin(corral.uninstallScript())
                if try corral.removeFromPath() { print("Removed Corral's PATH line from ~/.zshrc.") }
                print("System changes removed. Config left in \(corral.home).")
            case "start", "restart":
                if args[0] == "restart" { corral.stop(devServers: false) }
                try corral.start()
                fallthrough
            case "status":
                if json { printJSON(statusRecord(corral)); break }
                for (name, up) in corral.status() { print("\(up ? "●" : "○") \(name)") }
                print(".\(Corral.sharedTLD) goes to \(corral.ownsTest ? "Corral" : "Herd (or nothing)")")
                let missing = corral.missingResolvers()
                if missing == [Corral.sharedTLD] && Corral.herdIsRunning {
                    print("Herd serves .test, the main TLD. Quit Herd, then run `corral install`.")
                } else if !missing.isEmpty {
                    print("Not resolving yet: \(missing.map { "." + $0 }.joined(separator: ", ")). Run `corral install`.")
                }
            case "import:herd":
                try corral.importHerd().summary.forEach { print($0) }
            case "migrate:herd":
                let flags = Set(args.dropFirst())
                if flags.contains("--undo") {
                    try corral.runAsAdmin(corral.handbackScript())
                    if !Corral.herdLoginItem, confirm("Add Herd to your login items again?", flags) { try Corral.setHerdLoginItem(true) }
                    print(".\(Corral.sharedTLD) goes to Herd again. Start Herd to use it. Corral keeps its own settings.")
                    break
                }
                let plan = try corral.importHerd(dryRun: true)
                print("Corral will copy this from Herd:")
                plan.summary.forEach { print("  " + $0) }
                print("Then it quits Herd, serves .\(Corral.sharedTLD), and checks every site.")
                if flags.contains("--dry-run") { print("Dry run: nothing changed."); break }
                guard confirm("Continue?", flags) else { break }
                if Corral.herdLoginItem, confirm("Remove Herd from your login items, so it does not take .test back at login?", flags) {
                    try Corral.setHerdLoginItem(false)
                }
                _ = try corral.importHerd()
                let problems = try corral.finishHerdMove()
                print(problems.isEmpty ? "Done. Every site answers." : "Done. These sites need attention:")
                for p in problems { print("  \(p.site): \(p.problem)") }
                print("To go back: corral migrate:herd --undo")
            case "uninstall:herd":
                let flags = Set(args.dropFirst())
                let plan = Corral.herdUninstallPlan()
                guard !plan.isEmpty else { print("Herd is not installed. Nothing to remove."); break }
                var removeCA = flags.contains("--remove-ca")
                print("Corral will do this:")
                plan.summary(removeCA: removeCA).forEach { print("  " + $0) }
                if !plan.removesResolver && FileManager.default.fileExists(atPath: "/etc/resolver/test") { print("  /etc/resolver/test stays: it sends .test to Corral.") }
                if plan.valetCA && !removeCA { print("  The Laravel Valet CA stays in the System keychain. Corral asks about it, or pass --remove-ca.") }
                if flags.contains("--dry-run") { print("Dry run: nothing changed."); break }
                guard confirm("Uninstall Herd?", flags) else { break }
                if let services = plan.services {
                    // Herd Pro databases: never on --yes alone.
                    let size = ByteCountFormatter.string(fromByteCount: Int64(services.size), countStyle: .file)
                    guard flags.contains("--include-services") || confirm("\(services.path) holds Herd Pro databases and storage (\(size)). Export what you need first. Move them to the Trash with the folder?", flags.subtracting(["--yes"])) else {
                        print("Stopped. Nothing changed. Back up config/services, then run this again.")
                        break
                    }
                }
                if plan.valetCA && !removeCA {
                    removeCA = confirm("Also remove the Laravel Valet CA from the System keychain? Laravel Valet uses the same CA.", flags.subtracting(["--yes"]))
                }
                let problems = try corral.uninstallHerd(plan, removeCA: removeCA)
                print(problems.isEmpty ? "Herd is uninstalled. Herd.app and its folder are in the Trash until you empty it." : "Herd is uninstalled, with these problems:")
                problems.forEach { print("  " + $0) }
                if corral.config.tld == Corral.sharedTLD && !corral.ownsTest { print(".test does not go to Corral yet. Run: corral install") }
                print("Open a new terminal, so the shell no longer uses Herd's PATH.")
            case "takeover":
                try corral.takeover()
                print(".\(Corral.sharedTLD) now goes to Corral. Run `corral handback` before you start Herd again.")
            case "handback":
                try corral.runAsAdmin(corral.handbackScript())
                print(".\(Corral.sharedTLD) goes to Herd again. You can start Herd now.")
            case "stop":
                corral.stop()
            case "park":
                let dir = absolute(arg1 ?? cwd, cwd)
                if !corral.config.parked.contains(dir) { corral.config.parked.append(dir) }
                try corral.apply()
                print("Parked \(dir)")
            case "forget":
                let dir = absolute(arg1 ?? cwd, cwd)
                corral.config.parked.removeAll { $0 == dir }
                try corral.apply()
            case "link":
                let name = Corral.slug(arg1 ?? (cwd as NSString).lastPathComponent)
                corral.config.links[name] = cwd
                // The project values of .corral.json (see `init`): PHP version, HTTPS, database.
                let project = Site(name: name, path: cwd).overrides
                if let v = project.phpVersion {
                    if corral.phpVersions()[v] != nil { corral.config.isolated[name] = v }
                    else { print("PHP \(v) is not installed. Run: corral php:install \(v)") }
                }
                try corral.apply()
                let site = try corral.site(named: name)
                if let secure = project.secure, secure != corral.isSecured(site) { try corral.setSecure(site, secure) }
                print("\(corral.url(site).absoluteString) -> \(cwd)")
                if let db = project.database {
                    do { try runLive(database(corral.phpCommand(for: site), corral.config.mysql, "create", db)) } catch { print("Create the database later with: corral db:create \(db)") }
                }
            case "dev":
                let site = try siteArgument(corral, arg1, cwd)
                try corral.startDev(site)
                print("\(site.name): \(site.overrides.dev ?? "") runs in the background. Output: \(corral.devLog(site.name))")
            case "dev:stop":
                let site = try siteArgument(corral, arg1, cwd)
                guard corral.isDevRunning(site.name) else { print("The dev server of \(site.name) does not run."); break }
                corral.stopDev(site.name)
            case "dev:list":
                for site in corral.sites() where site.proxy == nil && site.overrides.dev != nil {
                    let own = corral.config.devStartSites[site.name] == nil ? "" : " (this site)"
                    print("\(corral.isDevRunning(site.name) ? "●" : "○") \(site.name)\t\(corral.devStart(site).rawValue)\(own)\t\(site.overrides.dev!)")
                }
            case "dev:when":
                let modes = DevStart.allCases.map(\.rawValue)
                guard let word = arg1, let mode = DevStart(rawValue: word) ?? (word == "default" && arg2 != nil ? .manual : nil) else {
                    throw CorralError("Usage: corral dev:when <\(modes.joined(separator: "|"))> [site], or corral dev:when default <site>")
                }
                if let arg2 {
                    let site = try corral.site(named: arg2)
                    corral.config.devStartSites[site.name] = word == "default" ? nil : mode
                } else {
                    corral.config.devStart = mode
                }
                try corral.apply()
            case "init":
                guard let site = corral.site(containing: cwd) else { throw CorralError("No site for \(cwd). Park its parent or run `corral link`.") }
                let text = try projectFile(corral, site)
                try text.write(toFile: site.path + "/.corral.json", atomically: true, encoding: .utf8)
                print("Wrote \(site.path)/.corral.json. On a new clone, `corral link` applies it.")
                print(text, terminator: "")
            case "unlink":
                let site = try corral.site(named: arg1)
                corral.config.links[site.name] = nil
                try corral.apply()
            case "proxy":
                guard let arg1, let arg2, let url = URL(string: arg2), ["http", "https"].contains(url.scheme), url.host != nil else {
                    throw CorralError("Usage: corral proxy <name> <http(s)://host:port>")
                }
                let name = Corral.slug(arg1)
                corral.config.proxies[name] = arg2
                try corral.apply()
                print("http://\(name).\(corral.config.tld) -> \(arg2)")
            case "unproxy":
                guard let arg1, corral.config.proxies.removeValue(forKey: Corral.slug(arg1)) != nil else {
                    throw CorralError("No proxy named '\(arg1 ?? "")'.")
                }
                try corral.apply()
            case "run":
                let (name, port, command) = try runOptions(Array(args.dropFirst()), cwd: cwd)
                return try runDevServer(corral, name: name, port: port, command: command)
            case "check":
                guard corral.isRunning else { throw CorralError("Corral is not running. Run corral start first.") }
                if Corral.redirectIsOff() {
                    throw CorralError("""
                    Nothing answers on \(Corral.loopback). The pf redirect from ports 80 and 443 to nginx is off.
                    A VPN or Docker app (for example OrbStack) can turn it off with `set skip on lo0`.
                    Run: sudo pfctl -f /etc/pf.conf
                    If the sites still do not open, run: corral install
                    """)
                }
                let problems = corral.checkSites { done, total in
                    FileHandle.standardError.write(Data("\rChecking sites: \(done) of \(total)".utf8))
                }
                FileHandle.standardError.write(Data("\n".utf8))
                if problems.isEmpty { print("Every PHP site answers.") }
                for p in problems { print("\(p.site)\t\(p.problem)") }
                return problems.isEmpty ? 0 : 1
            case "sites":
                if json { printJSON(siteRecords(corral)); break }
                let installed = corral.phpVersions()
                for s in corral.sites() {
                    let detail = s.proxy == nil ? "php \(corral.php(for: s, installed) ?? "-")\t\(s.docroot)" : "proxy\t\(s.path)"
                    print("\(corral.url(s).absoluteString)\t\(detail)")
                }
                for app in Corral.portlessApps() { print("\(app.url.absoluteString)\tportless\tlocalhost:\(app.port)") }
            case "parked":
                corral.config.parked.forEach { print($0) }
            case "links":
                for (name, path) in corral.config.links.sorted(by: { $0.key < $1.key }) { print("\(name).\(corral.config.tld)\t\(path)") }
            case "proxies":
                for (name, url) in corral.config.proxies.sorted(by: { $0.key < $1.key }) { print("\(name).\(corral.config.tld)\t\(url)") }
            case "which":
                let dir = absolute(arg1 ?? cwd, cwd)
                guard let site = corral.site(containing: dir) else { throw CorralError("No site serves \(dir).") }
                print("\(corral.url(site).absoluteString)\t\(site.docroot)")
            case "which-php":
                let site = try arg1.map { try corral.site(named: $0) } ?? corral.site(containing: cwd)
                print(try corral.phpCommand(for: site)[0])
            case "site:env":
                guard let site = corral.site(containing: cwd) else { throw CorralError("No site for \(cwd). Run the command in a site folder.") }
                let file = site.path + "/.env"
                let env = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
                switch (arg1 ?? "list", arg2, args.count > 3 ? args[3] : nil) {
                case ("list", _, _):
                    Corral.envValues(env).forEach { print("\($0.key)=\($0.value)") }
                case ("get", let key?, _):
                    guard let value = Corral.envValues(env).last(where: { $0.key == key })?.value else { throw CorralError("No \(key) in \(file).") }
                    print(value)
                case ("set", let key?, let value?):
                    try Corral.setEnv(env, key, Corral.envQuote(value)).write(toFile: file, atomically: true, encoding: .utf8)
                case ("unset", let key?, _):
                    try Corral.unsetEnv(env, key).write(toFile: file, atomically: true, encoding: .utf8)
                default:
                    throw CorralError("Usage: corral site:env [list] | get <KEY> | set <KEY> <value> | unset <KEY>")
                }
            case "ini":
                let installed = corral.phpVersions()
                let v = arg1 ?? corral.site(containing: cwd).flatMap { corral.php(for: $0, installed) } ?? corral.globalPHP(installed)
                guard let v, let fpm = installed[v] else { throw CorralError("PHP \(arg1 ?? "") is not installed. Run corral php:list.") }
                let ini = corral.iniPath(v, fpm)
                print(ini)
                let env = ProcessInfo.processInfo.environment
                if [env["VISUAL"], env["EDITOR"]].contains(where: { $0?.isEmpty == false }) {
                    return try exec(["/bin/sh", "-c", "exec ${VISUAL:-$EDITOR} \"$1\"", "sh", ini])
                }
                NSWorkspace.shared.open(URL(fileURLWithPath: ini))
            case "php:update":
                let installed = corral.phpVersions(), manifest = try corral.phpManifest()
                let wanted = arg1 == nil || arg1 == "all" ? Corral.sortVersions(installed.keys) : [arg1!]
                for v in wanted {
                    guard installed[v] != nil else { throw CorralError("PHP \(v) is not installed. Run corral php:list.") }
                    let have = corral.phpFullVersion(v) ?? v
                    guard let latest = manifest[v]?["version"], latest.compare(have, options: .numeric) == .orderedDescending else {
                        print("PHP \(have) is up to date.")
                        continue
                    }
                    try corral.installPHP(v)
                    print("Updated PHP \(have) to \(latest).")
                }
            case "secured":
                let renewed = try corral.renewCertificates()
                if json { printJSON(securedRecords(corral, renewed: renewed)); break }
                if !renewed.isEmpty { print("Renewed: \(renewed.joined(separator: ", "))") }
                for s in corral.sites() where corral.isSecured(s) {
                    let expiry = corral.certExpiry(corral.certPath(s)).map { $0.formatted(date: .abbreviated, time: .omitted) }
                    print("\(corral.host(s))\texpires \(expiry ?? "unknown")")
                }
            case "secure", "unsecure":
                let site = try corral.site(named: arg1)
                try corral.setSecure(site, args[0] == "secure")
                print(corral.url(site).absoluteString)
            case "use":
                guard let v = arg1, corral.phpVersions()[v] != nil else { throw CorralError("Usage: corral use <installed version>") }
                corral.config.php = v
                try corral.apply()
            case "isolate":
                guard let v = arg1, corral.phpVersions()[v] != nil else { throw CorralError("Usage: corral isolate <installed version> [site]") }
                corral.config.isolated[try corral.site(named: arg2).name] = v
                try corral.apply()
            case "unisolate":
                corral.config.isolated[try corral.site(named: arg1).name] = nil
                try corral.apply()
            case "php:list":
                let installed = corral.phpVersions()
                let global = corral.globalPHP(installed)
                if json {
                    printJSON(Corral.sortVersions(installed.keys).map {
                        ["version": $0, "full": corral.phpFullVersion($0) ?? $0, "path": installed[$0]!, "global": $0 == global] as [String: Any]
                    })
                    break
                }
                for v in Corral.sortVersions(installed.keys) { print("\(v == global ? "*" : " ") \(corral.phpFullVersion(v) ?? v)\t\(installed[v]!)") }
            case "php:install":
                guard let v = arg1 else { throw CorralError("Usage: corral php:install <\(Corral.phpChoices.joined(separator: "|"))>") }
                try corral.installPHP(v)
                print("Installed PHP \(v). Add \"\(corral.binDir)\" to your PATH to use php\(v.replacingOccurrences(of: ".", with: "")).")
            case "php:uninstall":
                guard let v = arg1 else { throw CorralError("Usage: corral php:uninstall <version>") }
                try corral.uninstallPHP(v)
            case "xdebug":
                var x = corral.config.xdebug, rest = Array(args.dropFirst())
                if let word = rest.first, word == "on" || word == "off" { x.enabled = word == "on"; rest.removeFirst() }
                guard rest.count % 2 == 0 else { throw CorralError("Each option needs a value. Run corral without arguments to see them.") }
                for pair in stride(from: 0, to: rest.count, by: 2) {
                    let value = rest[pair + 1]
                    switch rest[pair] {
                    case "--mode": x.mode = value
                    case "--host": x.clientHost = value
                    case "--port": x.clientPort = Int(value) ?? 0
                    case "--start": x.startWithRequest = value
                    case "--detect":
                        guard value == "on" || value == "off" else { throw CorralError("Use --detect on or --detect off.") }
                        x.detectEditor = value == "on"
                    case "--profile":
                        guard value == "on" || value == "off" else { throw CorralError("Use --profile on or --profile off.") }
                        x.profile = value == "on"
                    default: throw CorralError("Unknown option \(rest[pair]). Use --mode, --host, --port, --start, --profile or --detect.")
                    }
                }
                if x != corral.config.xdebug { try corral.saveXdebug(x) }
                let versions = corral.debugVersions(corral.phpVersions())
                print("Xdebug \(x.enabled ? "on" : "off"): mode \(x.mode), client \(x.clientHost):\(x.clientPort), start with request \(x.startWithRequest), profiler \(x.profile ? "on" : "off"), editor detection \(x.detectEditor ? "on" : "off")")
                if x.enabled && x.detectEditor {
                    print(corral.editorListens ? "An editor listens on port \(x.clientPort): the menu bar app sends every request to the debug pool." : "No editor listens on port \(x.clientPort) now.")
                }
                if x.enabled {
                    print(versions.isEmpty
                        ? "No PHP build in use has Xdebug. Run `corral php:install <version>` to get the newest build, which has it."
                        : "Debug pool for PHP \(versions.joined(separator: ", ")).")
                }
            case "queries":
                if let word = arg1 {
                    guard word == "on" || word == "off" else { throw CorralError("Usage: corral queries [on|off]") }
                    corral.config.queries = word == "on"
                    try corral.apply()
                }
                print("Query recording \(corral.config.queries ? "on" : "off"). Log: \(corral.queryLog)")
            case "queries:list":
                let requests = Corral.queryRequests(Corral.tail(corral.queryLog, bytes: 2 << 20)).prefix(Int(arg1 ?? "1") ?? 1)
                if requests.isEmpty { print("No queries yet.") }
                for r in requests.reversed() {
                    print("\(r.method) \(r.url)  \(r.counts)\(r.repeated > 0 ? ", \(r.repeated) repeated" : "")")
                    for h in r.http ?? [] { print("  HTTP \(h.method) \(h.url) \(h.status.map(String.init) ?? h.error ?? "failed")\(h.ms.map { " \(Int($0)) ms" } ?? "")") }
                    for (key, ops) in Dictionary(grouping: r.cache ?? [], by: \.key).sorted(by: { $0.key < $1.key }) {
                        print("  cache \(key): " + Dictionary(grouping: ops, by: \.op).sorted { $0.key < $1.key }.map { "\($0.value.count) \($0.key)" }.joined(separator: ", "))
                    }
                    for j in r.jobs ?? [] { print("  job \(j.event) \(j.job)\(j.error.map { ": \($0)" } ?? "")") }
                    for q in r.queries { print("  \(q.ms.formatted(.number.precision(.fractionLength(2)))) ms  \(q.filled)\(q.caller.map { "  [\($0)]" } ?? "")") }
                }
            case "queries:watch":
                if !corral.config.queries { FileHandle.standardError.write(Data("Query recording is off. Run: corral queries on\n".utf8)) }
                watchQueries(corral.queryLog, json: json)
            case "queries:analyze":
                let requests = Array(Corral.queryRequests(Corral.tail(corral.queryLog, bytes: 8 << 20)).prefix(Int(arg1 ?? "20") ?? 20))
                if json {
                    printJSON(requests.map { r in
                        ["time": r.time, "method": r.method, "url": r.url, "status": r.status ?? NSNull(), "queries": r.queries.count,
                         "findings": r.findings().map(\.json)] as [String: Any]
                    })
                    break
                }
                var found = 0
                for r in requests.reversed() {
                    let list = r.findings()
                    guard !list.isEmpty else { continue }
                    found += 1
                    print("\(r.method) \(r.url)  \(r.counts)")
                    for f in list {
                        let ms = f.ms.formatted(.number.precision(.fractionLength(1)))
                        print("  \(f.kind)\(f.count > 1 ? " ×\(f.count)" : "")  \(ms) ms  \(f.text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(160))\(f.caller.map { "  [\($0)]" } ?? "")")
                    }
                }
                print("\(requests.count) requests checked, \(found) with problems.")
            case "profile":
                guard let arg1 else { throw CorralError("Usage: corral profile <url>") }
                let p = try corral.profile(arg1)
                print("\(p.url.path)  (\(ByteCountFormatter.string(fromByteCount: Int64(p.size), countStyle: .file)))")
            case "profiles":
                corral.cleanProfiles()
                let list = corral.profiles()
                if list.isEmpty { print("No profiles in \(corral.profilesDir).") }
                for p in list { print("\(p.date.formatted(date: .numeric, time: .standard))\t\(ByteCountFormatter.string(fromByteCount: Int64(p.size), countStyle: .file))\t\(p.url.path)") }
            case "open":
                NSWorkspace.shared.open(corral.url(try corral.site(named: arg1)))
            case "wp:setup":
                putBinFirst(corral)
                let (name, host) = try linkAndSecure(corral, arg1, cwd)
                let wp = corral.config.wordpress
                for step in wpSetupSteps(name: name, host: host, dir: cwd, wp: wp, mysql: corral.config.mysql) { try runLive(step) }
                print("https://\(host)/wp-admin  (user \(wp.adminUser), password \(wp.adminPassword))")
                NSWorkspace.shared.open(URL(string: "https://\(host)/wp-admin")!)
            case "wp:import":
                guard let arg1 else { throw CorralError("Usage: corral wp:import <dump.sql or dump.sql.gz> [name]") }
                let dump = absolute(arg1, cwd)
                guard FileManager.default.fileExists(atPath: dump) else { throw CorralError("No file \(dump).") }
                guard FileManager.default.fileExists(atPath: cwd + "/wp-config.php") else {
                    throw CorralError("No wp-config.php in \(cwd). Run corral wp:setup first.")
                }
                putBinFirst(corral)
                let (_, host) = try linkAndSecure(corral, arg2, cwd)
                print("Importing \(dump)…")
                print(try Corral.wpImport(dump: dump, host: host) { try Corral.sh("/usr/bin/env", $0) })
                print("https://\(host)")
            case "wp:defaults":
                var wp = corral.config.wordpress, rest = Array(args.dropFirst())
                guard rest.count % 2 == 0 else { throw CorralError("Each option needs a value, for example --locale sv_SE.") }
                for pair in stride(from: 0, to: rest.count, by: 2) {
                    let value = rest[pair + 1]
                    switch rest[pair] {
                    case "--user": wp.adminUser = value
                    case "--password": wp.adminPassword = value
                    case "--email": wp.adminEmail = value
                    case "--locale": wp.locale = value
                    case "--prefix": wp.tablePrefix = value
                    default: throw CorralError("Unknown option \(rest[pair]). Use --user, --password, --email, --locale or --prefix.")
                    }
                }
                if let problem = wp.problem { throw CorralError(problem) }
                if wp != corral.config.wordpress { corral.config.wordpress = wp; try corral.save() }
                print("user \(wp.adminUser), password \(wp.adminPassword), email \(wp.adminEmail.isEmpty ? "admin@<site>.\(corral.config.tld)" : wp.adminEmail), locale \(wp.locale), table prefix \(wp.tablePrefix)")
            case "db:config":
                var mysql = corral.config.mysql, rest = Array(args.dropFirst())
                guard rest.count % 2 == 0 else { throw CorralError("Each option needs a value, for example --port 3307. Use --password '' for no password.") }
                for pair in stride(from: 0, to: rest.count, by: 2) {
                    let value = rest[pair + 1]
                    switch rest[pair] {
                    case "--host": mysql.host = value
                    case "--port":
                        guard let port = Int(value), (1...65535).contains(port) else { throw CorralError("\(value) is not a port.") }
                        mysql.port = port
                    case "--user": mysql.user = value
                    case "--password": mysql.password = value
                    default: throw CorralError("Unknown option \(rest[pair]). Use --host, --port, --user or --password.")
                    }
                }
                if mysql != corral.config.mysql { corral.config.mysql = mysql; try corral.save() }
                print("host \(mysql.host), port \(mysql.port), user \(mysql.user), \(mysql.password.isEmpty ? "no password" : "password set")")
            case "debug", "coverage":
                var rest = Array(args.dropFirst())
                if rest.first == "php" { rest.removeFirst() }
                guard !rest.isEmpty else { throw CorralError("Usage: corral \(args[0]) <script> [arguments], for example corral \(args[0]) vendor/bin/pest") }
                let x = corral.config.xdebug
                let options = args[0] == "coverage" ? ["xdebug.mode=coverage"]
                    : ["xdebug.mode=\(x.mode)", "xdebug.start_with_request=yes", "xdebug.client_host=\(x.clientHost)", "xdebug.client_port=\(x.clientPort)"]
                return try exec(corral.phpCommand(for: corral.site(containing: cwd), xdebug: options) + rest)
            case "tinker":
                guard let site = try arg1.map({ try corral.site(named: $0) }) ?? corral.site(containing: cwd) else {
                    throw CorralError("No site for \(cwd). Run corral tinker <site>, or run it in a site folder.")
                }
                guard FileManager.default.fileExists(atPath: site.path + "/artisan") else { throw CorralError("\(site.name) is not a Laravel site: it has no artisan file.") }
                FileManager.default.changeCurrentDirectoryPath(site.path)
                return try exec(corral.phpCommand(for: site) + ["artisan", "tinker"])
            case "edit":
                let site = try arg1.map { try corral.site(named: $0) }
                if let site, site.proxy != nil { throw CorralError("\(site.name) is a proxy site. It has no folder.") }
                let env = ProcessInfo.processInfo.environment
                guard [env["VISUAL"], env["EDITOR"]].contains(where: { $0?.isEmpty == false }) else {
                    throw CorralError("Set VISUAL or EDITOR, for example: export VISUAL=code in ~/.zshrc.")
                }
                // The shell splits the variable, so a value with options like "code -w" works.
                return try exec(["/bin/sh", "-c", "exec ${VISUAL:-$EDITOR} \"$1\"", "sh", site?.path ?? cwd])
            case "share":
                var rest = Array(args.dropFirst()), tool: String?
                if let i = rest.firstIndex(of: "--with") {
                    guard i + 1 < rest.count, shareTools.contains(rest[i + 1]) else { throw CorralError("Use --with \(shareTools.joined(separator: ", --with ")).") }
                    tool = rest[i + 1]
                    rest.removeSubrange(i...i + 1)
                }
                guard corral.isRunning else { throw CorralError("Corral is not running. Run corral start first.") }
                let site = try corral.site(named: rest.first)
                let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
                let found = shareTools.filter { t in path.contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(t)") } }
                guard let use = tool ?? found.first, found.contains(use) else {
                    throw CorralError("\(tool.map { "\($0) is not in PATH" } ?? "No tunnel tool is in PATH"). Install one: brew install cloudflared (no account needed), brew install ngrok, or composer global require exposedev/expose.")
                }
                print("Sharing \(corral.url(site).absoluteString) with \(use). Press Ctrl-C to stop.")
                return try exec(["/usr/bin/env"] + shareCommand(use, host: corral.host(site), secured: corral.isSecured(site)))
            case "mcp":
                return serveMCP()
            case "db:list":
                return try exec(["/usr/bin/env"] + database(corral.phpCommand(for: nil), corral.config.mysql, "list"))
            case "db:create":
                return try exec(["/usr/bin/env"] + database(corral.phpCommand(for: nil), corral.config.mysql, "create", databaseName(corral, arg1, cwd)))
            case "db:drop":
                let name = try databaseName(corral, args.dropFirst().first { !$0.hasPrefix("--") }, cwd)
                guard !systemDatabases.contains(name) else { throw CorralError("\(name) is a MySQL system database.") }
                guard confirm("Drop the database \(name) and all its tables? This cannot be undone.", Set(args)) else { print("Nothing changed."); return 1 }
                return try exec(["/usr/bin/env"] + database(corral.phpCommand(for: nil), corral.config.mysql, "drop", name))
            case "db":
                let name = try databaseName(corral, arg1, cwd)
                let mysql = corral.config.mysql
                var url = URLComponents()
                (url.scheme, url.host, url.port, url.user, url.path) = ("mysql", mysql.host, mysql.port, mysql.user, "/" + name)
                if !mysql.password.isEmpty { url.password = mysql.password }
                guard NSWorkspace.shared.urlForApplication(toOpen: url.url!) != nil else {
                    throw CorralError("No app opens mysql:// links. Install a database app such as TablePlus.")
                }
                NSWorkspace.shared.open(url.url!)
                url.password = nil // not in the terminal history
                print(url.string!)
            case "tools":
                for tool in Corral.tools {
                    let have = corral.installedTool(tool)
                    print("\(tool.name)\t\(have?.version ?? "not installed")\t\(have.map { $0.updated ? "updated copy" : "bundled" } ?? "run: corral tools:update \(tool.name)")")
                }
            case "tools:update", "laravel:update":
                let wanted = args[0] == "laravel:update" ? "laravel" : arg1
                let list = Corral.tools.filter { wanted == nil || $0.name == wanted }
                guard !list.isEmpty else { throw CorralError("Unknown tool \(wanted ?? ""). Use composer, wp, or laravel.") }
                for tool in list {
                    if let v = try corral.updateTool(tool) { print("Updated \(tool.title) to \(v).") }
                    else { print("\(tool.title) is up to date (\(corral.installedTool(tool)?.version ?? "")).") }
                }
            case "new":
                guard let name = arg1, !name.hasPrefix("-") else { throw CorralError("Usage: corral new <name> [laravel new options]") }
                putBinFirst(corral)
                let dir = corral.config.parked.contains(cwd) ? cwd : corral.config.parked.first ?? cwd
                FileManager.default.changeCurrentDirectoryPath(dir)
                try runLive(newCommand(Array(args.dropFirst())))
                let host = try serveNewProject(corral, name: name, dir: dir)
                print("https://\(host)")
                NSWorkspace.shared.open(URL(string: "https://\(host)")!)
            case "mail", "mail:latest":
                let (rest, opts) = try options(Array(args.dropFirst()), ["to", "from", "subject", "format"])
                let list = MailMessage.all(in: URL(fileURLWithPath: corral.mailDir)).enumerated()
                    .filter { (rest.first == nil || $0.element.inbox == rest.first) && $0.element.matches(opts) }
                if args[0] == "mail:latest" {
                    guard let m = list.first?.element else { throw CorralError("No mail matches.") }
                    print(try mailText(m, format: opts["format"] ?? "raw"))
                    break
                }
                if list.isEmpty { print(corral.config.mail ? "No mail." : "No mail. Turn on mail in Insights > Mail in the menu bar app.") }
                for (i, m) in list { print(mailLine(i + 1, m)) }
            case "mail:delete":
                let list = MailMessage.all(in: URL(fileURLWithPath: corral.mailDir))
                guard let n = arg1.flatMap(Int.init), list.indices.contains(n - 1) else { throw CorralError("Usage: corral mail:delete <n>. Run corral mail to see the list.") }
                try FileManager.default.removeItem(at: list[n - 1].url)
                print("Deleted message \(n): \(list[n - 1].subject)")
            case "mail:wait":
                var rest = Array(args.dropFirst()), timeout = 60.0
                if let i = rest.firstIndex(of: "--timeout") {
                    guard i + 1 < rest.count, let t = Double(rest[i + 1]), t > 0 else { throw CorralError("--timeout needs a number of seconds.") }
                    timeout = t
                    rest.removeSubrange(i...i + 1)
                }
                guard corral.config.mail else { throw CorralError("Corral does not catch mail now. Turn it on in Insights > Mail in the menu bar app.") }
                let message = try waitForMail(in: URL(fileURLWithPath: corral.mailDir), inbox: rest.first, timeout: timeout)
                print(mailLine(1, message))
            case "mail:attachments":
                let list = MailMessage.all(in: URL(fileURLWithPath: corral.mailDir))
                guard let n = Int(arg1 ?? "1"), list.indices.contains(n - 1) else { throw CorralError("No message \(arg1 ?? "1"). Run corral mail to see the list.") }
                let files = MailMessage.attachments(try Data(contentsOf: list[n - 1].url))
                if files.isEmpty { print("Message \(n) has no attachments.") }
                for file in files { print(try saveAttachment(file.name, file.data, in: absolute(arg2 ?? ".", cwd))) }
            case "mail:show", "mail:links":
                let (rest, opts) = try options(Array(args.dropFirst()), ["format"])
                let list = MailMessage.all(in: URL(fileURLWithPath: corral.mailDir))
                guard let n = Int(rest.first ?? "1"), list.indices.contains(n - 1) else { throw CorralError("No message \(rest.first ?? "1"). Run corral mail to see the list.") }
                if args[0] == "mail:show" { print(try mailText(list[n - 1], format: opts["format"] ?? "raw")) }
                else { MailMessage.links(String(decoding: try Data(contentsOf: list[n - 1].url), as: UTF8.self)).forEach { print($0) } }
            case "mail:use":
                let site = try corral.site(named: arg1)
                guard site.proxy == nil, FileManager.default.fileExists(atPath: site.path + "/artisan") || Corral.wordPressContent(site.path) != nil else {
                    throw CorralError("\(site.name) is not a Laravel or WordPress site.")
                }
                print("Changed \(try corral.useCorralMail(site)). Mail from \(site.name) goes to the inbox \(site.name).")
                if !corral.config.mail { print("Turn on mail in Insights > Mail in the menu bar app.") }
            case "mail:clear":
                let list = MailMessage.all(in: URL(fileURLWithPath: corral.mailDir))
                for m in list { try FileManager.default.removeItem(at: m.url) }
                print("Deleted \(list.count) messages.")
            case "laravel:setup":
                putBinFirst(corral)
                let (name, host) = try linkAndSecure(corral, args.dropFirst().first { !$0.hasPrefix("--") }, cwd)
                try laravelSetup(name: name, host: host, dir: cwd, seed: args.contains("--seed"), mysql: corral.config.mysql)
                print("https://\(host)")
                NSWorkspace.shared.open(URL(string: "https://\(host)")!)
            case "update":
                guard let update = try corral.availableUpdate() else { print("Corral is up to date."); return 0 }
                try corral.installUpdate(update)
                print("Installed Corral \(update.version). Quit and open Corral to use it.")
            case "trust":
                try corral.ensureCA()
                try corral.trustCA()
            default:
                print(usage)
                return args[0] == "help" ? 0 : 1
            }
            return 0
        } catch {
            FileHandle.standardError.write(Data("corral: \(error.localizedDescription)\n".utf8))
            return 1
        }
    }

    /// Asks on the terminal. --yes answers yes. No terminal (a script) answers no.
    static func confirm(_ question: String, _ flags: Set<String>) -> Bool {
        if flags.contains("--yes") { return true }
        guard isatty(STDIN_FILENO) != 0 else { return false }
        print("\(question) [y/N] ", terminator: "")
        return ["y", "yes"].contains(readLine()?.lowercased() ?? "")
    }

    /// Setup commands run `php`, `composer`, and `wp` from PATH. Corral's own bin/ goes first, so they are the copies Corral manages.
    static func putBinFirst(_ corral: Corral) {
        setenv("PATH", corral.binDir + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"), 1)
    }

    /// Serves the current folder as <name>.<tld> over HTTPS. The name defaults to the folder name.
    static func linkAndSecure(_ corral: Corral, _ name: String?, _ cwd: String) throws -> (name: String, host: String) {
        let name = Corral.slug(name ?? (cwd as NSString).lastPathComponent)
        corral.config.links[name] = cwd
        try corral.apply()
        try corral.setSecure(try corral.site(named: name), true)
        return (name, "\(name).\(corral.config.tld)")
    }

    /// Site name -> database name: wp_crm.pigment becomes wp_crm_pigment. No dots or dashes, so no quoting problems.
    static func dbName(_ prefix: String, _ name: String) -> String {
        prefix + String(name.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" })
    }

    /// The commands of `corral wp:setup`, in order. Each one runs through `env`, so `wp` and `php` come from PATH.
    /// Core and config are skipped when the folder already has them, so a rerun never overwrites a wp-config.php.
    static func wpSetupSteps(name: String, host: String, dir: String, wp: WordPressDefaults = WordPressDefaults(),
                             mysql: MySQLSettings = MySQLSettings()) -> [[String]] {
        let db = dbName("wp_", name)
        let has = { FileManager.default.fileExists(atPath: dir + "/" + $0) }
        var steps = [createDatabase(db, mysql)]
        if !has("wp-load.php") { steps.append(["wp", "core", "download", "--skip-content", "--locale=\(wp.locale)"]) }
        if !has("wp-config.php") {
            steps.append(["wp", "config", "create", "--dbname=\(db)", "--dbuser=\(mysql.user)", "--dbpass=\(mysql.password)", "--dbhost=\(mysql.hostAndPort)", "--dbprefix=\(wp.tablePrefix)", "--locale=\(wp.locale)"])
        }
        steps.append(["wp", "core", "install", "--url=https://\(host)", "--title=\(name)", "--admin_user=\(wp.adminUser)",
                      "--admin_password=\(wp.adminPassword)", "--admin_email=\(wp.email(host))", "--locale=\(wp.locale)", "--skip-email"])
        for key in ["WP_DEBUG", "WP_DEBUG_LOG", "WP_DEBUG_DISPLAY", "SCRIPT_DEBUG", "DISABLE_WP_CRON"] {
            steps.append(["wp", "config", "set", key, "true", "--raw"])
        }
        steps.append(["wp", "config", "set", "ENVIRONMENT", "DEV"])
        return steps
    }

    /// The tunnel tools of `corral share`, in the order it picks them. cloudflared needs no account.
    static let shareTools = ["cloudflared", "ngrok", "expose"]

    /// The command that shares a site on a public URL. The tunnel connects to the address that browsers use and sends
    /// the site's name in the Host header, so nginx picks the site. Not nginx's own ports: some pf rules (for example
    /// from Herd) drop direct connections to them. A secured site uses HTTPS: plain HTTP only redirects.
    /// The tunnels skip the check of the local certificate, which only this Mac trusts.
    static func shareCommand(_ tool: String, host: String, secured: Bool) -> [String] {
        let local = secured ? "https://\(Corral.loopback):443" : "http://\(Corral.loopback):80"
        switch tool {
        case "cloudflared": return ["cloudflared", "tunnel", "--url", local, "--http-host-header", host] + (secured ? ["--origin-server-name", host, "--no-tls-verify"] : [])
        case "ngrok": return ["ngrok", "http", local, "--host-header", host]
        default: return ["expose", "share", (secured ? "https://" : "http://") + host] // Expose sends the Host of the URL it gets
        }
    }

    /// Creates a MySQL database with the `php` in PATH. See `database`.
    static func createDatabase(_ db: String, _ mysql: MySQLSettings = MySQLSettings()) -> [String] { database(["php"], mysql, "create", db) }

    /// MySQL's own databases: db:list hides them and db:drop refuses them.
    static let systemDatabases: Set<String> = ["information_schema", "mysql", "performance_schema", "sys"]

    /// Lists, creates, or drops a MySQL database with PHP (mysqli), so no `mysql` client is needed. It uses the same server
    /// as the configs that the setup writes (`corral db:config`). The connection goes in php's environment, not in its
    /// arguments. The name goes in as an argument, not as code. Run the result through /usr/bin/env.
    static func database(_ php: [String], _ mysql: MySQLSettings, _ action: String, _ name: String = "") -> [String] {
        mysql.env + php + ["-r", """
        mysqli_report(MYSQLI_REPORT_ERROR | MYSQLI_REPORT_STRICT);
        [, $action, $name] = $argv;
        $host = getenv('DB_HOST'); $port = 3306;
        if (str_contains($host, ':')) { [$host, $port] = explode(':', $host, 2); }
        try {
            $db = new mysqli($host, getenv('DB_USER'), getenv('DB_PASSWORD'), '', (int) $port);
            if ($action === 'list') {
                foreach ($db->query('SHOW DATABASES') as $row) {
                    if (!in_array($row['Database'], ['\(systemDatabases.sorted().joined(separator: "', '"))'])) echo $row['Database'], PHP_EOL;
                }
                exit;
            }
            $exists = $db->query("SHOW DATABASES LIKE '" . $db->real_escape_string(addcslashes($name, '%_\\\\')) . "'")->num_rows > 0;
            $quoted = '`' . str_replace('`', '``', $name) . '`';
            if ($action === 'create') {
                if ($exists) { echo "Database $name exists.", PHP_EOL; exit; }
                $db->query("CREATE DATABASE $quoted");
                echo "Created database $name.", PHP_EOL;
            } else {
                if (!$exists) { fwrite(STDERR, "No database $name." . PHP_EOL); exit(1); }
                $db->query("DROP DATABASE $quoted");
                echo "Dropped database $name.", PHP_EOL;
            }
        } catch (Throwable $e) {
            fwrite(STDERR, 'MySQL on ' . getenv('DB_HOST') . ' (user ' . getenv('DB_USER') . '): ' . $e->getMessage() . PHP_EOL);
            fwrite(STDERR, 'Set the server, the port, the user and the password with: corral db:config' . PHP_EOL);
            exit(1);
        }
        """, "--", action, name]
    }

    /// The database of a site: DB_DATABASE in .env, DB_NAME in wp-config.php, or the name that laravel:setup or wp:setup gives it.
    static func siteDatabase(_ site: Site) -> String {
        configuredDatabase(site) ?? dbName(Corral.wordPressContent(site.path) == nil ? "" : "wp_", site.name)
    }

    /// DB_DATABASE in .env or DB_NAME in wp-config.php, if the site has one.
    static func configuredDatabase(_ site: Site) -> String? {
        let read = { try? String(contentsOfFile: site.path + "/" + $0, encoding: .utf8) }
        let patterns = [(".env", #"(?m)^DB_DATABASE=["']?([^"'\s#]+)"#), ("wp-config.php", #"define\(\s*['"]DB_NAME['"]\s*,\s*['"]([^'"]+)['"]"#)]
        for (file, pattern) in patterns {
            if let text = read(file), let m = text.firstMatch(of: try! Regex<(Substring, Substring)>(pattern)) { return String(m.1) }
        }
        return nil
    }

    /// The site named, else the site of the current folder (also from a subfolder).
    static func siteArgument(_ corral: Corral, _ name: String?, _ cwd: String) throws -> Site {
        if let name { return try corral.site(named: name) }
        guard let site = corral.site(containing: cwd) else { throw CorralError("No site for \(cwd). Name one, or run the command in a site folder.") }
        return site
    }

    /// The .corral.json of `corral init`: the file as it is, plus the site's PHP version, HTTPS, and MySQL database.
    /// Other keys stay. A SQLite path in DB_DATABASE is not a MySQL database, so it is left out.
    static func projectFile(_ corral: Corral, _ site: Site) throws -> String {
        if let error = site.overridesError { throw CorralError("Invalid \(site.path)/.corral.json: \(error)") }
        let data = FileManager.default.contents(atPath: site.path + "/.corral.json") ?? Data("{}".utf8)
        var json = (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let v = corral.php(for: site, corral.phpVersions()) { json["phpVersion"] = v }
        json["secure"] = corral.isSecured(site)
        // A clone has no .env yet: then the value in the file stays.
        if let db = configuredDatabase(site), db.wholeMatch(of: /[A-Za-z0-9_$-]+/) != nil { json["database"] = db }
        let out = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: out, as: UTF8.self) + "\n"
    }

    /// The database that a db command acts on: the one named, else the database of the site in the current folder.
    static func databaseName(_ corral: Corral, _ name: String?, _ cwd: String) throws -> String {
        if let name { return name }
        guard let site = corral.site(containing: cwd) else { throw CorralError("Give a database name, or run the command in a site folder.") }
        return siteDatabase(site)
    }

    /// The .env of a fresh clone: .env.example with the URL and a local MySQL database. Commented DB_ lines count.
    static func laravelEnv(_ example: String, host: String, db: String, mysql: MySQLSettings = MySQLSettings()) -> String {
        let values = [("APP_URL", "https://\(host)"), ("DB_CONNECTION", "mysql"), ("DB_HOST", mysql.host), ("DB_PORT", String(mysql.port)),
                      ("DB_DATABASE", db), ("DB_USERNAME", Corral.envQuote(mysql.user)), ("DB_PASSWORD", Corral.envQuote(mysql.password))]
        var text = example
        for (key, value) in values {
            text = text.replacingOccurrences(of: "\n# \(key)=", with: "\n\(key)=")
            text = Corral.setEnv(text, key, value)
        }
        return text
    }

    /// Set up a cloned Laravel project. An existing .env is never touched, so a project that already has a database
    /// (maybe a remote one) gets only `composer install` and the npm build, and no migrations.
    static func laravelSetup(name: String, host: String, dir: String, seed: Bool, mysql: MySQLSettings = MySQLSettings(),
                             runLive: ([String]) throws -> Void = CLI.runLive) throws {
        let fm = FileManager.default
        let has = { fm.fileExists(atPath: dir + "/" + $0) }
        if !has("vendor/autoload.php") { try runLive(["composer", "install"]) }
        if has(".env") {
            print("Kept the existing .env. Skipped the key, the database, and the migrations.")
        } else {
            guard let example = try? String(contentsOfFile: dir + "/.env.example", encoding: .utf8) else {
                throw CorralError("No .env and no .env.example in \(dir).")
            }
            let db = dbName("", name)
            try laravelEnv(example, host: host, db: db, mysql: mysql).write(toFile: dir + "/.env", atomically: true, encoding: .utf8)
            try runLive(["php", "artisan", "key:generate"])
            try runLive(createDatabase(db, mysql))
            try runLive(["php", "artisan", "migrate"] + (seed ? ["--seed"] : []))
        }
        if has("package.json") {
            try runLive(["npm", "install"])
            try runLive(["npm", "run", "build"])
        }
    }

    /// The installer command for `corral new`. Laravel Boost is an AI add-on, so it stays out unless asked for.
    static func newCommand(_ args: [String]) -> [String] {
        ["laravel", "new"] + args + (args.contains("--boost") || args.contains("--no-boost") ? [] : ["--no-boost"])
    }

    /// Serves a project that `laravel new` made in dir: HTTPS, and APP_URL in .env. A parked folder needs no link.
    static func serveNewProject(_ corral: Corral, name: String, dir: String) throws -> String {
        let path = dir + "/" + name
        let host: String
        if corral.config.parked.contains(dir) {
            let site = try corral.site(named: name)
            try corral.setSecure(site, true)
            host = corral.host(site)
        } else {
            host = try linkAndSecure(corral, name, path).host
        }
        if let env = try? String(contentsOfFile: path + "/.env", encoding: .utf8) {
            try Corral.setEnv(env, "APP_URL", "https://\(host)").write(toFile: path + "/.env", atomically: true, encoding: .utf8)
        }
        return host
    }

    /// `corral run [--name n] [--port p] <command…>`. The options end at the first word that is not an option.
    static func runOptions(_ args: [String], cwd: String) throws -> (name: String, port: Int?, command: [String]) {
        var rest = args[...], name = (cwd as NSString).lastPathComponent, port: Int?
        while let flag = rest.first, flag == "--name" || flag == "--port" {
            guard rest.count > 1 else { throw CorralError("\(flag) needs a value.") }
            let value = rest[rest.startIndex + 1]
            if flag == "--name" {
                name = value
            } else {
                guard let p = Int(value), (1...65535).contains(p) else { throw CorralError("Bad port: \(value)") }
                port = p
            }
            rest = rest.dropFirst(2)
        }
        guard !rest.isEmpty, !Corral.slug(name).isEmpty else { throw CorralError("Usage: corral run [--name <name>] [--port <port>] <command>") }
        return (Corral.slug(name), port, Array(rest))
    }

    /// A port on 127.0.0.1 that nothing listens on now. The kernel picks it.
    static func freePort() throws -> Int {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, len) == 0 && getsockname(fd, $0, &len) == 0 }
        }
        guard fd >= 0, ok else { throw CorralError("Could not find a free port.") }
        return Int(UInt16(bigEndian: addr.sin_port))
    }

    /// The command that `corral run` started. A SIGTERM to Corral goes on to it.
    nonisolated(unsafe) static var child: pid_t = 0

    /// Vite and Astro ignore PORT. These flags give them the port, for a direct call (`vite`, `npx astro dev`) or a
    /// package.json script (`npm run dev`). 127.0.0.1, because both listen on ::1 only by default.
    static func portFlags(_ command: [String], port: Int, cwd: String) -> [String] {
        guard !command.contains(where: { $0 == "--port" || $0.hasPrefix("--port=") }) else { return [] }
        func flags(_ words: [String]) -> [String]? {
            let words = Array(words.drop { $0.contains("=") || ["npx", "bunx", "pnpx"].contains($0) }) // NODE_ENV=… npx vite
            switch (words.first, words.dropFirst().first) {
            case ("vite", _): return ["--port", "\(port)", "--strictPort", "--host", "127.0.0.1"]
            case ("astro", "dev"): return ["--port", "\(port)", "--host", "127.0.0.1"]
            default: return nil
            }
        }
        if let direct = flags(command) { return direct }
        guard let manager = command.first, ["npm", "pnpm", "yarn", "bun"].contains(manager) else { return [] }
        var rest = command.dropFirst()
        if rest.first == "run" || rest.first == "run-script" { rest = rest.dropFirst() }
        guard let script = rest.first,
              let data = FileManager.default.contents(atPath: cwd + "/package.json"),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let line = (json["scripts"] as? [String: String])?[script],
              let extra = flags(line.split(separator: " ").map(String.init)) else { return [] }
        // npm passes arguments to the script only after "--". pnpm, yarn and bun pass them as they are.
        return manager == "npm" && !rest.contains("--") ? ["--"] + extra : extra
    }

    /// Serves the command's port as https://<name>.<tld> while the command runs, then removes the proxy again.
    /// An existing proxy or site with the same name comes back when the command stops. A record file lets
    /// `start` and the app undo this after a SIGKILL, which skips the cleanup here.
    static func runDevServer(_ corral: Corral, name: String, port: Int?, command: [String]) throws -> Int32 {
        if !corral.cleanStaleRuns().isEmpty { try corral.save() } // a killed run of this name must not be "before"
        let port = try port ?? freePort()
        let added = portFlags(command, port: port, cwd: FileManager.default.currentDirectoryPath)
        let command = command + added
        let upstream = URL(string: "http://127.0.0.1:\(port)")!
        let before = (proxy: corral.config.proxies[name], secured: corral.config.secured.contains(name))
        corral.config.proxies[name] = upstream.absoluteString
        let record = corral.runRecordPath(name)
        try corral.mkdirs(corral.run)
        try JSONEncoder().encode(Corral.RunRecord(pid: getpid(), proxy: before.proxy, secured: before.secured))
            .write(to: URL(fileURLWithPath: record))
        defer {
            try? FileManager.default.removeItem(atPath: record)
            // Read config.json again: other commands may have changed it while the server ran.
            let now = Corral()
            now.config.proxies[name] = before.proxy
            if !before.secured { now.config.secured.remove(name) }
            do { try now.apply() } catch {
                FileHandle.standardError.write(Data("corral: could not remove the proxy \(name): \(error.localizedDescription)\n".utf8))
            }
        }
        let site = Site(name: name, proxy: upstream)
        try corral.setSecure(site, true)
        if !corral.isRunning { try corral.start() }
        print("\(corral.url(site).absoluteString) -> \(upstream.absoluteString)")
        print(added.isEmpty ? "" : "Added to the command: \(added.joined(separator: " "))\n")
        fflush(stdout) // before the command writes: a pipe would hold these lines until Corral exits

        // Ctrl-C and a closed terminal reach the command too. Corral waits for it to stop, then cleans up.
        signal(SIGINT) { _ in }
        signal(SIGHUP) { _ in }
        signal(SIGTERM) { _ in if CLI.child > 0 { kill(CLI.child, SIGTERM) } }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = command
        p.environment = ProcessInfo.processInfo.environment.merging(["PORT": String(port)]) { $1 }
        var status: Int32 = 127
        do {
            try p.run()
            child = p.processIdentifier
            p.waitUntilExit()
            status = p.terminationReason == .uncaughtSignal ? 128 + p.terminationStatus : p.terminationStatus
        } catch {
            FileHandle.standardError.write(Data("corral: could not run \(command[0]): \(error.localizedDescription)\n".utf8))
        }
        return status
    }

    /// One line of `corral mail`: number, date, inbox, sender, subject.
    /// Takes `--key value` and `--key=value` options out of args. Other words stay, in order.
    static func options(_ args: [String], _ keys: Set<String>) throws -> (rest: [String], values: [String: String]) {
        var rest: [String] = [], values: [String: String] = [:], i = 0
        while i < args.count {
            let word = args[i]
            if word.hasPrefix("--"), word.count > 2, case let parts = word.dropFirst(2).split(separator: "=", maxSplits: 1), keys.contains(String(parts[0])) {
                if parts.count == 2 { values[String(parts[0])] = String(parts[1]) }
                else if i + 1 < args.count { values[String(parts[0])] = args[i + 1]; i += 1 }
                else { throw CorralError("\(word) needs a value.") }
            } else if word.hasPrefix("--") {
                throw CorralError("Unknown option \(word). Use \(keys.sorted().map { "--" + $0 }.joined(separator: ", ")).")
            } else { rest.append(word) }
            i += 1
        }
        return (rest, values)
    }

    /// One message for mail:show and mail:latest: the raw .eml, its text or HTML part, or JSON with all of it.
    static func mailText(_ m: MailMessage, format: String) throws -> String {
        let raw = try Data(contentsOf: m.url)
        switch format {
        case "raw": return String(decoding: raw, as: UTF8.self)
        case "text", "html":
            guard let body = MailMessage.body(raw, type: "text/" + (format == "text" ? "plain" : "html")) else { throw CorralError("The message has no \(format) part.") }
            return body
        case "json":
            let record: [String: Any] = [
                "subject": m.subject, "from": m.from, "to": m.to, "inbox": m.inbox, "date": m.date.ISO8601Format(),
                "text": MailMessage.body(raw, type: "text/plain") ?? NSNull(), "html": MailMessage.body(raw, type: "text/html") ?? NSNull(),
                "links": MailMessage.links(String(decoding: raw, as: UTF8.self)),
                "attachments": MailMessage.attachments(raw).map { ["name": $0.name, "size": $0.data.count] },
            ]
            return jsonText(record)
        default: throw CorralError("Use --format raw, text, html, or json.")
        }
    }

    /// Follows the query log like tail -f: prints each request that PHP appends, until Ctrl-C.
    /// The app's Clear can make the file shorter, so a shorter file starts again at the top.
    static func watchQueries(_ path: String, json: Bool) -> Never {
        var offset = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? UInt64) ?? 0, partial = Data()
        while true {
            usleep(300_000)
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? UInt64) ?? 0
            if size < offset { offset = 0; partial = Data() }
            guard size > offset, let h = FileHandle(forReadingAtPath: path) else { continue }
            try? h.seek(toOffset: offset)
            partial += h.readData(ofLength: Int(size - offset))
            try? h.close()
            offset = size
            while let newline = partial.firstIndex(of: UInt8(ascii: "\n")) {
                let line = partial[partial.startIndex..<newline]
                partial = Data(partial[partial.index(after: newline)...])
                guard let r = try? JSONDecoder().decode(QueryRequest.self, from: line) else { continue }
                let problems = r.findings()
                let text = json ? String(decoding: line, as: UTF8.self)
                    : "\(r.method) \(r.url)  \(r.counts)" + (problems.isEmpty ? "" : "  (" + problems.map(\.kind).joined(separator: ", ") + ")")
                FileHandle.standardOutput.write(Data((text + "\n").utf8))
            }
        }
    }

    static func mailLine(_ n: Int, _ m: MailMessage) -> String {
        "\(n)\t\(m.date.formatted(date: .numeric, time: .shortened))\t\(m.inbox.isEmpty ? "-" : m.inbox)\t\(m.from)\t\(m.subject)"
    }

    /// Waits for an .eml file that was not in dir at the start, optionally for one inbox. Reads only file names
    /// while it waits. The server writes each file atomically, so a new name is a complete message.
    static func waitForMail(in dir: URL, inbox: String?, timeout: TimeInterval) throws -> MailMessage {
        func names() -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path))?.filter { $0.hasSuffix(".eml") } ?? []) }
        var seen = names()
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            for name in names().subtracting(seen).sorted() {
                let message = MailMessage(url: dir.appendingPathComponent(name))
                if inbox == nil || message.inbox == inbox { return message }
                seen.insert(name)
            }
            usleep(200_000)
        }
        throw CorralError("No new mail\(inbox.map { " for \($0)" } ?? "") in \(Int(timeout)) seconds.")
    }

    /// Writes one attachment into folder and returns its path. A name that exists gets " 2", " 3", … before the extension.
    static func saveAttachment(_ name: String, _ data: Data, in folder: String) throws -> String {
        let clean = (name.replacingOccurrences(of: ":", with: "-") as NSString).lastPathComponent
        let base = clean.isEmpty || clean.hasPrefix(".") ? "attachment" + clean : clean
        let stem = (base as NSString).deletingPathExtension, ext = (base as NSString).pathExtension
        var path = folder + "/" + base, n = 2
        while FileManager.default.fileExists(atPath: path) {
            path = folder + "/" + stem + " \(n)" + (ext.isEmpty ? "" : "." + ext); n += 1
        }
        try data.write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
        return path
    }

    /// Replaces Corral with the command, so the command owns the terminal: Ctrl-C, the exit code,
    /// and an interactive shell like tinker work as if the user ran the command directly.
    static func exec(_ argv: [String]) throws -> Int32 {
        fflush(stdout)
        execv(argv[0], argv.map { strdup($0) } + [nil])
        throw CorralError("Cannot run \(argv[0]): \(String(cString: strerror(errno)))")
    }

    /// Runs a command in the current folder with the terminal attached, so the user sees its output.
    static func runLive(_ argv: [String]) throws {
        fflush(stdout) // print() buffers: without this, the child's output comes before the text printed earlier
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = argv
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw CorralError("\(argv.prefix(3).joined(separator: " ")) failed (exit \(p.terminationStatus))") }
    }

    static func absolute(_ path: String, _ cwd: String) -> String {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath, relativeTo: URL(fileURLWithPath: cwd)).standardizedFileURL.path
    }
}
