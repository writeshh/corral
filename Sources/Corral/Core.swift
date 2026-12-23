import AppKit
import os

struct Config: Codable, Equatable {
    var tld = "test"                     // main TLD: URLs and certificate file names use it
    var aliases: [String] = []           // extra TLDs, for example "internal": every site also answers <site>.internal
    var php: String?                     // global PHP version; nil = newest installed
    var node: String?                    // global Node.js version, for example "24" or "lts/*"; nil = the user's own Node.js. See Node.swift.
    var parked: [String] = []
    var links: [String: String] = [:]    // site name -> directory
    var secured: Set<String> = []
    var ownCerts: Set<String> = []       // secured sites with a certificate that the user gave. Corral does not renew these.
    var favorites: Set<String> = []      // site names, first in the site list
    var groups: [String: String] = [:]   // site name -> the user's own group in the site list
    var directoryListing = false         // list the files of a folder without an index file
    var loopback = Corral.defaultLoopback // the address of every site. See setLoopback.
    var isolated: [String: String] = [:] // site name -> PHP version
    var proxies: [String: String] = [:]  // site name -> upstream URL
    var fpm: [String: FpmPool] = [:]     // PHP version -> pool settings, when not the defaults
    var dumps = false                    // send dump() and dd() output to the Insights window
    var queries = false                  // record the SQL queries of each request for the Insights window
    var wordpress = WordPressDefaults()  // the values that `corral wp:setup` and "Set Up WordPress" use
    var mysql = MySQLSettings()          // the MySQL server of the db commands and the setups
    var mail = false                     // catch mail on 127.0.0.1:2525 while the app runs
    var xdebug = XdebugSettings()        // second PHP-FPM pool with Xdebug, for requests that ask for a debug session
    var devStart = DevStart.manual       // when the dev command of a site starts. See DevServers.swift.
    var devStartSites: [String: DevStart] = [:] // site name -> its own choice

    init() {}

    // Missing keys keep their defaults, so a config.json from an older Corral still loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        tld = try c.decodeIfPresent(String.self, forKey: .tld) ?? d.tld
        // Before aliases existed, every site also answered .test. Keep that for old configs.
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? (tld == Corral.sharedTLD ? [] : [Corral.sharedTLD])
        aliases.removeAll { $0 == tld } // left over when the main TLD changed to an old extra TLD
        php = try c.decodeIfPresent(String.self, forKey: .php)
        node = try c.decodeIfPresent(String.self, forKey: .node)
        parked = try c.decodeIfPresent([String].self, forKey: .parked) ?? d.parked
        links = try c.decodeIfPresent([String: String].self, forKey: .links) ?? d.links
        secured = try c.decodeIfPresent(Set<String>.self, forKey: .secured) ?? d.secured
        ownCerts = try c.decodeIfPresent(Set<String>.self, forKey: .ownCerts) ?? d.ownCerts
        favorites = try c.decodeIfPresent(Set<String>.self, forKey: .favorites) ?? d.favorites
        groups = try c.decodeIfPresent([String: String].self, forKey: .groups) ?? d.groups
        directoryListing = try c.decodeIfPresent(Bool.self, forKey: .directoryListing) ?? d.directoryListing
        // The address goes into scripts that run as root, so a bad value in config.json never gets there.
        loopback = try c.decodeIfPresent(String.self, forKey: .loopback).flatMap { Corral.loopbackProblem($0) == nil ? $0 : nil } ?? d.loopback
        isolated = try c.decodeIfPresent([String: String].self, forKey: .isolated) ?? d.isolated
        proxies = try c.decodeIfPresent([String: String].self, forKey: .proxies) ?? d.proxies
        fpm = try c.decodeIfPresent([String: FpmPool].self, forKey: .fpm) ?? d.fpm
        dumps = try c.decodeIfPresent(Bool.self, forKey: .dumps) ?? d.dumps
        queries = try c.decodeIfPresent(Bool.self, forKey: .queries) ?? d.queries
        wordpress = try c.decodeIfPresent(WordPressDefaults.self, forKey: .wordpress) ?? d.wordpress
        mysql = try c.decodeIfPresent(MySQLSettings.self, forKey: .mysql) ?? d.mysql
        mail = try c.decodeIfPresent(Bool.self, forKey: .mail) ?? d.mail
        // An unknown value (a typo in config.json) keeps the default, so the rest of the file still loads.
        devStart = (try? c.decodeIfPresent(DevStart.self, forKey: .devStart)) ?? d.devStart
        devStartSites = (try? c.decodeIfPresent([String: DevStart].self, forKey: .devStartSites)) ?? d.devStartSites
        xdebug = try c.decodeIfPresent(XdebugSettings.self, forKey: .xdebug) ?? d.xdebug
    }
}

/// The debug pool. Corral starts one extra php-fpm for each PHP version that has xdebug.so.
/// A request goes to it only with an XDEBUG_SESSION, XDEBUG_TRIGGER or XDEBUG_PROFILE cookie or query argument.
struct XdebugSettings: Codable, Equatable, Sendable {
    var enabled = false
    var mode = "debug,develop"
    var clientHost = "127.0.0.1"
    var clientPort = 9003
    var startWithRequest = "yes"          // yes: every request in the debug pool starts a session. trigger: only with XDEBUG_TRIGGER.
    var profile = false                   // the profiler: XDEBUG_PROFILE writes a cachegrind file to <home>/profiles
    var detectEditor = true               // while an editor listens on the client port, every request uses the debug pool

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = XdebugSettings()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? d.mode
        clientHost = try c.decodeIfPresent(String.self, forKey: .clientHost) ?? d.clientHost
        clientPort = try c.decodeIfPresent(Int.self, forKey: .clientPort) ?? d.clientPort
        startWithRequest = try c.decodeIfPresent(String.self, forKey: .startWithRequest) ?? d.startWithRequest
        profile = try c.decodeIfPresent(Bool.self, forKey: .profile) ?? d.profile
        detectEditor = try c.decodeIfPresent(Bool.self, forKey: .detectEditor) ?? d.detectEditor
    }

    static let modes: Set<String> = ["off", "develop", "coverage", "debug", "gcstats", "profile", "trace"]

    /// Why the values cannot go into the PHP-FPM command line, or nil.
    var problem: String? {
        let list = mode.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        if !list.allSatisfy({ Self.modes.contains($0) }) { return "The Xdebug mode must be a list of: \(Self.modes.sorted().joined(separator: ", "))." }
        if clientHost.wholeMatch(of: /[A-Za-z0-9._:-]+/) == nil { return "The client host must be a host name or an IP address." }
        if !(1...65535).contains(clientPort) { return "The client port must be between 1 and 65535." }
        if !["yes", "trigger"].contains(startWithRequest) { return "Start with request must be yes or trigger." }
        return nil
    }
}

/// The values of a new local WordPress install. The password is not secret: the site runs only on this Mac.
struct WordPressDefaults: Codable, Equatable, Sendable {
    var adminUser = "admin"
    var adminPassword = "admin"
    var adminEmail = ""                   // empty: admin@<site>.<tld>
    var locale = "en_US"
    var tablePrefix = "wp_"

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WordPressDefaults()
        adminUser = try c.decodeIfPresent(String.self, forKey: .adminUser) ?? d.adminUser
        adminPassword = try c.decodeIfPresent(String.self, forKey: .adminPassword) ?? d.adminPassword
        adminEmail = try c.decodeIfPresent(String.self, forKey: .adminEmail) ?? d.adminEmail
        locale = try c.decodeIfPresent(String.self, forKey: .locale) ?? d.locale
        tablePrefix = try c.decodeIfPresent(String.self, forKey: .tablePrefix) ?? d.tablePrefix
    }

    func email(_ host: String) -> String { adminEmail.isEmpty ? "admin@\(host)" : adminEmail }

    /// Why WordPress would refuse the values, or nil.
    var problem: String? {
        if adminUser.isEmpty || adminPassword.isEmpty { return "The admin user and the password cannot be empty." }
        if !adminEmail.isEmpty && adminEmail.wholeMatch(of: /[^@\s]+@[^@\s]+\.[^@\s]+/) == nil { return "\(adminEmail) is not an email address." }
        if locale.wholeMatch(of: /[a-z]{2,3}(_[A-Z]{2})?(_[a-z]+)?/) == nil { return "The locale must look like en_US or sv_SE." }
        if tablePrefix.wholeMatch(of: /[A-Za-z0-9_]+/) == nil { return "The table prefix can have only letters, digits and _." }
        return nil
    }
}

/// The MySQL server of the db commands and of wp:setup and laravel:setup. Not every Mac runs MySQL on 3306 as root with no password.
struct MySQLSettings: Codable, Equatable, Sendable {
    var host = "127.0.0.1"
    var port = 3306
    var user = "root"
    var password = ""

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = MySQLSettings()
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? d.host
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? d.port
        user = try c.decodeIfPresent(String.self, forKey: .user) ?? d.user
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? d.password
    }

    /// DB_HOST as WordPress and the importer read it: host, or host:port when the port is not 3306.
    var hostAndPort: String { port == 3306 ? host : "\(host):\(port)" }

    /// The environment of the PHP database script. See `CLI.database`.
    var env: [String] { ["DB_HOST=\(hostAndPort)", "DB_USER=\(user)", "DB_PASSWORD=\(password)"] }
}

/// PHP-FPM process settings for one PHP version.
struct FpmPool: Codable, Equatable, Sendable {
    var pm = "dynamic"                    // dynamic, ondemand or static
    var maxChildren = 5
    var requestTerminateTimeout = 0       // seconds, 0 = no limit
    var slowlogTimeout = 0                // seconds, 0 = no slow log
}

/// Optional `.corral.json` in a site folder.
struct SiteOverrides: Codable, Equatable {
    var root: String?   // document root, relative to the site folder
    var nginx: String?  // extra directives inside the site's server block
    var domains: [String]? // extra host names, for example ["shop.local"]
    var php: [String: String]? // php.ini values for this site only, for example ["memory_limit": "2048M"]
    // Project values that `corral init` writes and `corral link` applies, so a clone gets the same setup.
    var phpVersion: String? // isolate this PHP version
    var secure: Bool?       // serve over HTTPS
    var database: String?   // create this MySQL database
    var dev: String?        // the dev server command, for example "npm run dev". See DevServers.swift.
}

struct Site: Identifiable, Equatable {
    let name: String
    let path: String
    var overrides = SiteOverrides()
    var overridesError: String?
    var proxy: URL?
    var parent: String? // a Git worktree of this site: it follows the site's HTTPS and PHP settings
    var id: String { name }

    /// A proxy site: nginx forwards requests to `proxy`, for example a Next.js dev server.
    init(name: String, proxy: URL) {
        self.name = name
        self.path = proxy.absoluteString
        self.proxy = proxy
    }

    init(name: String, path: String) {
        self.name = name
        self.path = path
        if let data = FileManager.default.contents(atPath: path + "/.corral.json") {
            do { overrides = try JSONDecoder().decode(SiteOverrides.self, from: data) } catch { overridesError = "\(error)" }
        }
    }

    /// `.corral.json` root, else `pub/` (Magento 2), `public/` (Laravel, Symfony, Statamic), `web/` (Craft, Drupal, Bedrock),
    /// else the folder (Joomla, older Drupal).
    var docroot: String {
        if let root = overrides.root { return URL(fileURLWithPath: root, relativeTo: URL(fileURLWithPath: path + "/")).standardizedFileURL.path }
        for sub in (isMagento ? ["pub"] : []) + ["public", "web"] {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: "\(path)/\(sub)", isDirectory: &isDir), isDir.boolValue { return "\(path)/\(sub)" }
        }
        return path
    }

    /// Magento 2: bin/magento, served from pub/ with its own rules for /static and /media.
    var isMagento: Bool { proxy == nil && FileManager.default.fileExists(atPath: path + "/bin/magento") }

    /// Statamic: its `please` command in the folder. Full static caching writes pages to public/static.
    var isStatamic: Bool { proxy == nil && FileManager.default.fileExists(atPath: path + "/please") }

    var isWordPress: Bool {
        proxy == nil && ["wp-load.php", "wp-config.php"].contains { FileManager.default.fileExists(atPath: "\(docroot)/\($0)") }
    }
}

struct CorralError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Mirrors Herd's layout: unprivileged nginx + dnsmasq + one php-fpm pool per PHP version.
/// Root is only used once by `install()` (resolver file + loopback alias + pf redirect).
// @unchecked: the menu bar app calls Corral only from Model's serial work queue. The CLI is single-threaded.
final class Corral: @unchecked Sendable {
    static let defaultLoopback = "127.0.0.2", httpPort = 8180, httpsPort = 8543, dnsPort = 53535
    static let dumpPort = 9912 // Symfony VarDumper's server port, the default of `php artisan dump-server`
    static let daemonLabel = "dev.corral.network"

    let home: String
    let brew: String
    var config = Config()
    var drivers: [String: String] = [:] // site name -> Valet driver file. writeConfigs fills it.
    private(set) var loadError: String?
    private var loadedDate: Date? // modification date of config.json when this instance last read or wrote it

    init(home: String? = nil) {
        let env = ProcessInfo.processInfo.environment
        self.home = home ?? env["CORRAL_HOME"] ?? Self.defaultHome
        self.brew = env["HOMEBREW_PREFIX"] ?? "/opt/homebrew"
        let data = try? Data(contentsOf: URL(fileURLWithPath: self.home + "/config.json"))
        if let data {
            do { config = try JSONDecoder().decode(Config.self, from: data) } catch { loadError = "\(error)" }
        } else { // first run: park ~/Corral, like Herd parks ~/Herd
            config.parked = [NSHomeDirectory() + "/Corral"]
            if home == nil { try? FileManager.default.createDirectory(atPath: config.parked[0], withIntermediateDirectories: true) }
        }
        loadedDate = configDate
    }

    private var configDate: Date? {
        (try? FileManager.default.attributesOfItem(atPath: home + "/config.json"))?[.modificationDate] as? Date
    }

    /// The app keeps one Corral while it runs. The CLI can change config.json in the meantime, so the app reads
    /// it again before its work. Without this, the app writes its old copy back and drops the change.
    func reloadIfChanged() {
        guard let date = configDate, date != loadedDate,
              let data = try? Data(contentsOf: URL(fileURLWithPath: home + "/config.json")) else { return }
        do { config = try JSONDecoder().decode(Config.self, from: data); loadError = nil } catch { loadError = "\(error)" }
        loadedDate = date
    }

    static let defaultHome = NSHomeDirectory() + "/Library/Application Support/Corral"

    var conf: String { home + "/conf" }
    var run: String { home + "/run" }
    var logs: String { home + "/logs" }
    var certs: String { home + "/certs" }

    func save() throws {
        // Never replace a config.json that failed to load: the user's settings would be lost.
        if let loadError { throw CorralError("\(home)/config.json is not valid. Repair or delete it. \(loadError)") }
        try mkdirs(home)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(config).write(to: URL(fileURLWithPath: home + "/config.json"))
        loadedDate = configDate
    }

    // MARK: Sites

    /// Folder name -> host label. Keeps dots like Herd and Valet, so "crm.pigment" serves crm.pigment.<tld>.
    /// Other letters get the encoding that browsers use for them: "blåbär" becomes xn--blbr-noae.
    static func slug(_ s: String) -> String {
        func label(_ keep: (Character) -> Bool) -> String {
            String(s.precomposedStringWithCanonicalMapping.lowercased().map { ($0.isLetter || $0.isNumber) && keep($0) || $0 == "." ? $0 : "-" })
                .trimmingCharacters(in: CharacterSet(charactersIn: "-."))
        }
        let name = label { _ in true }
        if name.allSatisfy(\.isASCII) { return name }
        return URL(string: "http://\(name)")?.host ?? label(\.isASCII) // nil: a character that no host name can have
    }

    /// A host name for display: xn--blbr-noae.test as blåbär.test.
    static func readableHost(_ host: String) -> String {
        host.contains("xn--") ? URLComponents(string: "http://" + host)?.host ?? host : host
    }

    func sites() -> [Site] {
        let fm = FileManager.default
        var byName: [String: Site] = [:]
        for dir in config.parked {
            for entry in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where !entry.hasPrefix(".") {
                var isDir: ObjCBool = false
                let path = dir + "/" + entry
                guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { continue }
                let name = Self.slug(entry)
                if !name.isEmpty { byName[name] = Site(name: name, path: path) }
            }
        }
        for (name, path) in config.links { byName[name] = Site(name: name, path: path) } // links win over parked
        for site in byName.values {
            for wt in Self.worktrees(of: site.path) where byName["\(wt.label).\(site.name)"] == nil {
                var tree = Site(name: "\(wt.label).\(site.name)", path: wt.path)
                tree.parent = site.name
                byName[tree.name] = tree
            }
        }
        for (name, url) in config.proxies { if let url = URL(string: url) { byName[name] = Site(name: name, proxy: url) } }
        return byName.values.sorted { $0.name < $1.name }
    }

    /// The linked Git worktrees of a repository, with a host label from the branch (the folder name when detached).
    /// It reads .git/worktrees and starts no git process: sites() runs often. Dots become dashes, so the
    /// label stays one level below the site and the site's *.<site> certificate pattern fits.
    static func worktrees(of repo: String) -> [(label: String, path: String)] {
        let fm = FileManager.default, dir = repo + "/.git/worktrees"
        return ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted().compactMap { id in
            guard let gitdir = try? String(contentsOfFile: "\(dir)/\(id)/gitdir", encoding: .utf8) else { return nil }
            // gitdir is the worktree's .git file. Git 2.48 can write it relative to this folder (worktree.useRelativePaths).
            let path = URL(fileURLWithPath: gitdir.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: URL(fileURLWithPath: "\(dir)/\(id)/"))
                .standardizedFileURL.deletingLastPathComponent().path
            guard fm.fileExists(atPath: path) else { return nil } // deleted without `git worktree remove`
            let head = (try? String(contentsOfFile: "\(dir)/\(id)/HEAD", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let branch = head.hasPrefix("ref: refs/heads/") ? String(head.dropFirst("ref: refs/heads/".count)) : (path as NSString).lastPathComponent
            let label = worktreeLabel(branch)
            return label.isEmpty ? nil : (label, path)
        }
    }

    static func worktreeLabel(_ branch: String) -> String { slug(branch).replacingOccurrences(of: ".", with: "-") }

    /// HTTPS is on for the site, or for the site that a worktree belongs to.
    func isSecured(_ site: Site) -> Bool {
        config.secured.contains(site.name) || site.parent.map(config.secured.contains) == true
    }

    /// The site whose folder holds `dir`, also from a subfolder. The deepest site wins.
    /// Both paths without symlinks: the current folder is the real path (/private/var/…), a parked folder maybe not (/var/…).
    func site(containing dir: String) -> Site? {
        let real = { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
        let dir = real(dir)
        return sites().filter { s in s.proxy == nil && { dir == $0 || dir.hasPrefix($0 + "/") }(real(s.path)) }.max { $0.path.count < $1.path.count }
    }

    func site(named name: String?) throws -> Site {
        let cwd = FileManager.default.currentDirectoryPath
        let all = sites()
        let match = if let name { all.first { $0.name == Self.slug(name) } } else { all.first { $0.path == cwd } }
        if let match { return match }
        throw CorralError("No site \(name.map { "'\($0)'" } ?? "for \(cwd)"). Park its parent or run `corral link`.")
    }

    func host(_ site: Site) -> String { "\(site.name).\(config.tld)" }

    /// The TLD that Herd also uses. `corral takeover` and `handback` move it between the two.
    static let sharedTLD = "test"
    var tlds: [String] { ([config.tld] + config.aliases).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }

    /// Main name first: certificate files use it.
    func hostnames(_ site: Site) -> [String] {
        (tlds.map { "\(site.name).\($0)" } + (site.overrides.domains ?? []).map { $0.lowercased() })
            .reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Every name that dnsmasq answers: the TLDs plus the extra domains of each site.
    func dnsNames(_ sites: [Site]) -> [String] {
        tlds + Set(sites.flatMap { $0.overrides.domains ?? [] }.map { $0.lowercased() }).subtracting(tlds).sorted()
    }

    /// The TLDs that need a file in /etc/resolver. .test needs one only when it is the main TLD:
    /// as an alias, `corral takeover` decides who gets it.
    func resolverTLDs(_ sites: [Site]) -> [String] {
        let all = tlds + dnsNames(sites).compactMap { $0.split(separator: ".").last.map(String.init) }
        return Set(all).filter { $0 != Self.sharedTLD || config.tld == Self.sharedTLD }.sorted()
    }

    /// TLDs in use that do not resolve to Corral yet. `corral install` fixes them.
    func missingResolvers() -> [String] {
        resolverTLDs(sites()).filter { !Self.resolverIsCorral("/etc/resolver/" + $0) }
    }

    func url(_ site: Site) -> URL {
        URL(string: (isSecured(site) ? "https://" : "http://") + host(site))!
    }

    // MARK: PHP

    var phpDir: String { home + "/php" }
    var binDir: String { home + "/bin" }

    // ponytail: keep in step with the matrix in .github/workflows/php.yml.
    static let phpChoices = ["8.6", "8.5", "8.4", "8.3", "8.2", "8.1"]
    /// Named in "install PHP first" messages. Not 8.6 yet: its Xdebug and phpredis are pre-releases.
    static let recommendedPHP = "8.5"

    /// version ("8.5") -> php-fpm path. Only Corral's own builds count: Homebrew, Herd and other PHP installs are
    /// ignored, so every site runs a build with the same extensions and php.ini.
    func phpVersions() -> [String: String] {
        let fm = FileManager.default
        var out: [String: String] = [:]
        for v in (try? fm.contentsOfDirectory(atPath: phpDir)) ?? [] where fm.isExecutableFile(atPath: "\(phpDir)/\(v)/php-fpm") {
            out[v] = "\(phpDir)/\(v)/php-fpm"
        }
        return out
    }

    func cliPath(_ fpm: String) -> String { (fpm as NSString).deletingLastPathComponent + "/php" }

    /// Corral's builds keep php.ini next to the binaries.
    /// php.ini, then the shared extensions of the build, for example imagick.so and mongodb.so.
    /// xdebug.so is not one of them: it loads only in the debug pool.
    func iniArgs(_ fpm: String) -> [String] {
        let dir = (fpm as NSString).deletingLastPathComponent
        let shared = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".so") && $0 != "xdebug.so" }.sorted()
        return ["-c", iniPath("", fpm)] + shared.flatMap { ["-d", "extension=\(dir)/\($0)"] }
    }

    /// The php.ini file that a version reads.
    func iniPath(_ version: String, _ fpm: String) -> String { (fpm as NSString).deletingLastPathComponent + "/php.ini" }

    /// The full version of an installed build, for example "8.4.27". Installs write it to VERSION.
    /// An older install has no such file, so PHP reports its version once and the file keeps it.
    func phpFullVersion(_ minor: String) -> String? {
        let file = "\(phpDir)/\(minor)/VERSION"
        if let v = try? String(contentsOfFile: file, encoding: .utf8) { return v.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let v = try? sh("\(phpDir)/\(minor)/php", ["-n", "-r", "echo PHP_VERSION;"]), v.hasPrefix(minor + ".") else { return nil }
        try? v.write(toFile: file, atomically: true, encoding: .utf8)
        return v
    }

    // Same values as Herd's php.ini, so sites behave the same after a move. output_buffering keeps
    // early notices (for example PHP 8.4 deprecations) from breaking redirects and cookies.
    static let defaultPhpIni = """
    memory_limit = 1024M
    upload_max_filesize = 512M
    post_max_size = 512M
    max_execution_time = 600
    output_buffering = 4096
    date.timezone = UTC
    ; Static builds have no CA bundle. Use the macOS bundle.
    curl.cainfo = /etc/ssl/cert.pem
    openssl.cafile = /etc/ssl/cert.pem

    """

    /// Corral's own PHP builds: the "php-builds" release that .github/workflows/php.yml publishes.
    /// CORRAL_PHP_SOURCE points elsewhere, for example a file:// folder with a local build.
    var phpSource = ProcessInfo.processInfo.environment["CORRAL_PHP_SOURCE"]
        ?? "https://github.com/writeshh/corral/releases/download/php-builds"

    /// Official Node.js builds. CORRAL_NODE_SOURCE points to a mirror with the same layout.
    var nodeSource = ProcessInfo.processInfo.environment["CORRAL_NODE_SOURCE"] ?? "https://nodejs.org/dist"
    /// Where nvm keeps its versions: its own folder, and the nvm inside Herd. See Node.swift.
    var nvmDirs = [ProcessInfo.processInfo.environment["NVM_DIR"] ?? NSHomeDirectory() + "/.nvm", Corral.herdHome + "/config/nvm"].map { $0 + "/versions/node" }

    /// Downloads the newest build for a minor version, checks its SHA-256 from manifest.json, then installs it.
    /// minor version -> {version, file, sha256} from the build list.
    func phpManifest() throws -> [String: [String: String]] {
        // The tarball names carry the version, so a cached copy is always right. manifest.json changes in place, and
        // GitHub's release CDN serves an old copy for a while after an update. A query string skips that cache.
        let fresh = phpSource.hasPrefix("http") ? "?t=\(Int(Date().timeIntervalSince1970))" : ""
        guard let text = try? sh("/usr/bin/curl", ["-fsSL", "-H", "Cache-Control: no-cache", phpSource + "/manifest.json" + fresh]) else {
            throw CorralError("Corral could not read the PHP build list at \(phpSource)/manifest.json.")
        }
        return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: [String: String]] ?? [:]
    }

    func installPHP(_ minor: String) throws {
        let fm = FileManager.default
        #if !arch(arm64)
        throw CorralError("Corral's PHP builds are for Apple silicon only.")
        #endif
        let manifest = try phpManifest()
        guard let entry = manifest[minor], let file = entry["file"], let sha256 = entry["sha256"], !file.contains("/") else {
            let available = Self.sortVersions(manifest.keys).joined(separator: ", ")
            throw CorralError("No Corral PHP build for \(minor). Available: \(available.isEmpty ? "none" : available).")
        }

        let dir = "\(phpDir)/\(minor)", tmp = dir + ".download", tarball = tmp + "/php.tar.gz"
        try? fm.removeItem(atPath: tmp)
        // Without a choice, the highest version is the global one. A new version must not move all sites to it.
        let global = globalPHP(phpVersions())
        try mkdirs(tmp)
        try sh("/usr/bin/curl", ["-fsSL", "\(phpSource)/\(file)", "-o", tarball])
        let actual = try sh("/usr/bin/shasum", ["-a", "256", tarball]).split(separator: " ").first.map(String.init)
        guard actual == sha256 else {
            try? fm.removeItem(atPath: tmp)
            throw CorralError("Checksum mismatch for \(file). Corral did not install it.")
        }
        try sh("/usr/bin/tar", ["xzf", tarball, "-C", tmp])
        try fm.removeItem(atPath: tarball)
        try entry["version"]?.write(toFile: tmp + "/VERSION", atomically: true, encoding: .utf8)
        let shared = try fm.contentsOfDirectory(atPath: tmp).filter { $0.hasSuffix(".so") } // xdebug.so, imagick.so, … (older builds have none)
        for bin in ["php", "php-fpm"] + shared {
            try sh("/usr/bin/codesign", ["--force", "--sign", "-", "\(tmp)/\(bin)"])
        }
        if fm.fileExists(atPath: dir + "/php.ini") {
            try fm.moveItem(atPath: dir + "/php.ini", toPath: tmp + "/php.ini") // keep the user's edits on update
        } else {
            try Self.defaultPhpIni.write(toFile: tmp + "/php.ini", atomically: true, encoding: .utf8)
        }
        config.php = config.php ?? global
        stopPHP(minor)
        try? fm.removeItem(atPath: dir)
        try fm.moveItem(atPath: tmp, toPath: dir)
        try apply()
    }

    func uninstallPHP(_ minor: String) throws {
        guard FileManager.default.fileExists(atPath: "\(phpDir)/\(minor)") else { throw CorralError("PHP \(minor) is not installed by Corral.") }
        stopPHP(minor)
        try FileManager.default.removeItem(atPath: "\(phpDir)/\(minor)")
        if config.php == minor { config.php = nil }
        try apply()
    }

    /// Stops the normal pool and the debug pool of a version.
    func stopPHP(_ version: String) {
        stopPID("\(run)/php\(version)-fpm.pid")
        stopPID(debugPid(version))
    }

    func stopPID(_ pidFile: String) {
        if alive(pidFile), let pid = readPid(pidFile) { kill(pid, SIGTERM) }
        for _ in 0..<30 where alive(pidFile) { usleep(100_000) }
    }

    static func sortVersions(_ v: some Sequence<String>) -> [String] {
        v.sorted { $0.compare($1, options: .numeric) == .orderedAscending }
    }

    func globalPHP(_ installed: [String: String]) -> String? {
        config.php.flatMap { installed[$0] != nil ? $0 : nil } ?? Self.sortVersions(installed.keys).last
    }

    func php(for site: Site, _ installed: [String: String]) -> String? {
        (config.isolated[site.name] ?? site.parent.flatMap { config.isolated[$0] }).flatMap { installed[$0] != nil ? $0 : nil } ?? globalPHP(installed)
    }

    func sock(_ version: String, debug: Bool = false) -> String { "\(run)/php\(version)\(debug ? "-debug" : "").sock" }

    /// A site with its own php.ini values gets its own FPM pool. PHP_VALUE from nginx would stay
    /// set in the worker and leak into the next request of another site.
    /// The socket name is a hash of the site name: macOS limits socket paths to 104 bytes.
    func sock(_ version: String, for site: Site, debug: Bool = false) -> String {
        guard site.overrides.php?.isEmpty == false else { return sock(version, debug: debug) }
        let hash = site.name.utf8.reduce(UInt32(5381)) { $0 &* 33 &+ UInt32($1) } // djb2: stable between runs
        return "\(run)/php\(version)\(debug ? "-debug" : "")-\(String(hash, radix: 16)).sock"
    }

    // MARK: Debug pool

    /// Corral's PHP builds keep the Xdebug extension next to php-fpm. Older builds have none.
    func xdebugPath(_ fpm: String) -> String? {
        let path = (fpm as NSString).deletingLastPathComponent + "/xdebug.so"
        return FileManager.default.fileExists(atPath: path) ? path : nil
    }

    /// Versions that run a debug pool: the ones in use whose build has Xdebug. Empty while the setting is off.
    func debugVersions(_ installed: [String: String]) -> [String] {
        guard config.xdebug.enabled else { return [] }
        return neededPHP(installed).filter { installed[$0].flatMap(xdebugPath) != nil }
    }

    /// The php command line for a site: its PHP version, php.ini, and own php.ini values. Without a site: the global PHP.
    /// `xdebug` loads the bundled xdebug.so with these settings, for example ["xdebug.mode=coverage"].
    func phpCommand(for site: Site?, xdebug: [String]? = nil) throws -> [String] {
        let installed = phpVersions()
        guard let v = site.flatMap({ php(for: $0, installed) }) ?? globalPHP(installed), let fpm = installed[v] else {
            throw CorralError("No PHP is installed. Run corral php:install \(Self.recommendedPHP).")
        }
        var options = phpOverrides().map { "\($0.0)=\($0.1)" } + (site?.overrides.php ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
        if let xdebug {
            guard let so = xdebugPath(fpm) else { throw CorralError("The PHP \(v) build has no Xdebug. Run corral php:install \(v) to get the newest build.") }
            options += ["zend_extension=\(so)"] + xdebug
        }
        return [cliPath(fpm)] + iniArgs(fpm) + options.flatMap { ["-d", $0] }
    }

    /// The debug pool reads the same php.ini. Xdebug loads only here, so normal requests have no Xdebug cost.
    /// The settings are command line options: they are read once, so a change needs a restart of this pool.
    func debugArgs(_ fpm: String) -> [String] {
        let x = config.xdebug
        var options = ["zend_extension=\(xdebugPath(fpm) ?? "xdebug.so")", "xdebug.client_host=\(x.clientHost)", "xdebug.client_port=\(x.clientPort)"]
        if x.profile {
            // Each trigger starts only its own mode: XDEBUG_SESSION debugs, XDEBUG_PROFILE profiles, XDEBUG_TRIGGER does both.
            // "yes" would profile every debug request. Files stay uncompressed, so qcachegrind can read them too.
            let modes = x.mode.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0 != "off" }
            options += ["xdebug.mode=\((modes.contains("profile") ? modes : modes + ["profile"]).joined(separator: ","))",
                        "xdebug.start_with_request=trigger", "xdebug.output_dir=\(profilesDir)",
                        "xdebug.profiler_output_name=cachegrind.out.%u.%H%R", "xdebug.use_compression=0"]
        } else {
            options += ["xdebug.mode=\(x.mode)", "xdebug.start_with_request=\(x.startWithRequest)"]
        }
        return iniArgs(fpm) + options.flatMap { ["-d", $0] }
    }

    /// Exists while an editor listens for Xdebug. Then nginx sends every PHP request to the debug pool.
    var editorFlag: String { run + "/editor-listening" }

    /// True when a process listens on the Xdebug client port on this Mac. A remote client host is never detected.
    var editorListens: Bool {
        let x = config.xdebug
        guard ["127.0.0.1", "localhost", "::1"].contains(x.clientHost) else { return false }
        return (try? Self.sh("/usr/sbin/lsof", ["-nP", "-iTCP:\(x.clientPort)", "-sTCP:LISTEN", "-t"])) != nil // exit 1: nothing listens
    }

    /// Creates or removes the flag. Returns true when it changed.
    @discardableResult
    func updateEditorFlag() -> Bool {
        let on = config.xdebug.enabled && config.xdebug.detectEditor && editorListens
        let fm = FileManager.default
        guard on != fm.fileExists(atPath: editorFlag) else { return false }
        if on { fm.createFile(atPath: editorFlag, contents: nil) } else { try? fm.removeItem(atPath: editorFlag) }
        return true
    }

    func debugPid(_ version: String) -> String { "\(run)/php\(version)-debug-fpm.pid" }

    /// Saves the debug pool settings after php-fpm accepts them, then restarts the debug pools.
    func saveXdebug(_ settings: XdebugSettings) throws {
        if let problem = settings.problem { throw CorralError(problem) }
        let previous = config.xdebug
        config.xdebug = settings
        let installed = phpVersions()
        let versions = debugVersions(installed)
        if settings.enabled && versions.isEmpty {
            config.xdebug = previous
            throw CorralError("No PHP build in use has Xdebug. Update PHP in Settings > PHP.")
        }
        let tmp = "\(conf)/php-debug.test.conf"
        defer { try? FileManager.default.removeItem(atPath: tmp) }
        do {
            for d in [conf, logs] { try mkdirs(d) }
            for v in versions {
                try fpmConf(v, sites: sites().filter { php(for: $0, installed) == v }, debug: true).write(toFile: tmp, atomically: true, encoding: .utf8)
                try sh(installed[v]!, ["-t", "--fpm-config", tmp] + debugArgs(installed[v]!))
            }
        } catch {
            config.xdebug = previous
            throw CorralError("The Xdebug settings are not valid. Nothing was changed. \(error.localizedDescription)")
        }
        for v in installed.keys { stopPID(debugPid(v)) } // start() starts the pools again with the new options
        try apply()
    }

    // MARK: PHP settings

    /// The value that PHP uses: the last line that sets the key.
    static func iniValue(_ ini: String, _ key: String) -> String? {
        for line in ini.components(separatedBy: "\n").reversed() {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == key else { continue }
            return parts[1].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        return nil
    }

    /// The php.ini keys of Settings > PHP and `corral ini:get`.
    static let iniKeys = ["memory_limit", "upload_max_filesize", "max_execution_time", "max_input_vars", "display_errors",
                          "error_reporting", "date.timezone", "opcache.enable", "output_buffering"]

    /// The php.ini lines to change for one value. upload_max_filesize also sets post_max_size: a smaller one would cap uploads.
    static func iniChange(_ key: String, _ value: String) -> [String: String] {
        key == "upload_max_filesize" ? [key: value, "post_max_size": value] : [key: value]
    }

    /// Extra TLDs from text such as "internal, Local": lowercase, no spaces, no empty names.
    static func tldList(_ text: String) -> [String] {
        text.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Why the TLDs cannot be used, or nil.
    static func domainProblem(_ tld: String, _ extra: [String]) -> String? {
        ([tld] + extra).allSatisfy { $0.wholeMatch(of: /[a-z0-9-]+/) != nil } ? nil
            : "A TLD can have only letters, digits and hyphens, for example test or internal."
    }

    /// Changes the line that PHP uses for the key, or adds one. Comments and other lines stay as they are.
    static func setIni(_ ini: String, _ key: String, _ value: String) -> String {
        var lines = ini.components(separatedBy: "\n")
        let line = "\(key) = \(value)"
        if let i = lines.lastIndex(where: { $0.contains("=") && $0.split(separator: "=", maxSplits: 1)[0].trimmingCharacters(in: .whitespaces) == key }) {
            lines[i] = line
        } else if lines.last == "" {
            lines.insert(line, at: lines.count - 1)
        } else {
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    /// PHP accepts a bad php.ini with exit code 0 and prints warnings. Any output is an error.
    func checkIni(_ ini: String, cli: String) throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-\(UUID().uuidString).ini").path
        try ini.write(toFile: tmp, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: tmp) }
        let out = try sh(cli, ["-c", tmp, "-d", "display_startup_errors=1", "-d", "error_reporting=-1", "-r", ""])
            .replacingOccurrences(of: tmp, with: "php.ini").trimmingCharacters(in: .whitespacesAndNewlines)
        if !out.isEmpty { throw CorralError("php.ini is not valid. Nothing was changed. \(out)") }
    }

    /// Writes php.ini values and the FPM pool of one version, after PHP accepts both. Then reloads php-fpm.
    func savePHPSettings(_ version: String, ini values: [String: String], pool: FpmPool) throws {
        guard let fpm = phpVersions()[version] else { throw CorralError("PHP \(version) is not installed.") }
        let path = iniPath(version, fpm)
        let old = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        let ini = values.sorted { $0.key < $1.key }.reduce(old) { Self.iniValue($0, $1.key) == $1.value ? $0 : Self.setIni($0, $1.key, $1.value) }
        try checkIni(ini, cli: cliPath(fpm))

        let previous = config.fpm[version]
        config.fpm[version] = pool == FpmPool() ? nil : pool
        let tmp = "\(conf)/php\(version)-fpm.test.conf"
        defer { try? FileManager.default.removeItem(atPath: tmp) }
        do {
            for d in [conf, logs] { try mkdirs(d) } // php-fpm -t opens the error log
            let installed = phpVersions()
            try fpmConf(version, sites: sites().filter { php(for: $0, installed) == version }).write(toFile: tmp, atomically: true, encoding: .utf8)
            try sh(fpm, ["-t", "--fpm-config", tmp] + iniArgs(fpm))
        } catch {
            config.fpm[version] = previous
            throw CorralError("The PHP-FPM settings are not valid. Nothing was changed. \(error.localizedDescription)")
        }

        if ini != old { try ini.write(toFile: path, atomically: true, encoding: .utf8) }
        try save()
        if !(try writeConfigs()).contains(version) { reloadPHP(version) } // a changed pool reloads already
    }

    /// Graceful reload: php-fpm finishes the running requests, then reads php.ini and its pool again.
    func reloadPHP(_ version: String, debug: Bool = false) {
        let pidFile = debug ? debugPid(version) : "\(run)/php\(version)-fpm.pid"
        if alive(pidFile), let pid = readPid(pidFile) { kill(pid, SIGUSR2) }
    }

    // MARK: Config rendering

    func nginxConf(sites: [Site], installed: [String: String]) -> String {
        let debugging = debugVersions(installed) // once: it reads the sites folder
        var out = """
        worker_processes 1;
        pid "\(run)/nginx.pid";
        error_log "\(logs)/nginx-error.log";
        events { worker_connections 1024; }
        http {
            types {
                text/html html htm; text/css css; text/plain txt; application/javascript js mjs;
                application/json json map; application/wasm wasm; application/pdf pdf; image/svg+xml svg;
                image/png png; image/jpeg jpg jpeg; image/gif gif; image/webp webp; image/avif avif;
                image/x-icon ico; font/woff woff; font/woff2 woff2;
            }
            default_type application/octet-stream;
            port_in_redirect off; # pf maps 80/443 to the high ports, so nginx must not leak them in redirects
            access_log off;
            log_format corral_visit '$msec'; # one short line for each request of a site whose dev server starts on a visit
            sendfile on;
            client_max_body_size 512M;
            client_body_temp_path "\(run)/tmp/body";
            proxy_temp_path "\(run)/tmp/proxy";
            fastcgi_temp_path "\(run)/tmp/fastcgi";

            map $http_upgrade $connection_upgrade { default upgrade; "" close; }
            # Next.js dev servers serve /_next and /__nextjs only to localhost origins. A page on its own Corral name
            # sends Origin https://<site>.<tld>, so a proxy sends a localhost origin for those paths. Other origins stay.
            map "$scheme://$host $http_origin $uri" $corral_origin { default $http_origin; "~^(\\S+) \\1 \\S*/(_next|__nextjs)" "http://localhost"; }
            \(debugging.isEmpty ? "" : "# A request that asks for a debug session goes to the pool with Xdebug.\n            map \"$cookie_XDEBUG_SESSION$cookie_XDEBUG_TRIGGER$arg_XDEBUG_SESSION$arg_XDEBUG_SESSION_START$arg_XDEBUG_TRIGGER\(config.xdebug.profile ? "$cookie_XDEBUG_PROFILE$arg_XDEBUG_PROFILE" : "")\" $corral_debug { default 1; \"\" 0; }")

            server { listen 127.0.0.1:\(Self.httpPort) default_server; return 404 "No Corral site here.\\n"; }

        """
        for site in sites {
            let names = hostnames(site).map { "\($0) *.\($0)" }.joined(separator: " ")
            let version = php(for: site, installed)
            let sock = version.map { self.sock($0, for: site) } ?? "\(run)/no-php.sock"
            let debugSock = version.flatMap { debugging.contains($0) ? self.sock($0, for: site, debug: true) : nil }
            let body = { (https: Bool) in site.proxy.map { self.proxyBody($0, name: site.name) } ?? self.siteBody(site, sock: sock, debugSock: debugSock, https: https) }
            if let proxy = site.proxy { out += proxyUpstream(site.name, proxy) }
            if isSecured(site) {
                out += """
                    server { listen 127.0.0.1:\(Self.httpPort); server_name \(names); return 301 https://$host$request_uri; }
                    server {
                        listen 127.0.0.1:\(Self.httpsPort) ssl;
                        http2 on;
                        server_name \(names);
                        ssl_certificate "\(certs)/\(host(site)).crt";
                        ssl_certificate_key "\(certs)/\(host(site)).key";
                \(body(true))
                    }

                """
            } else {
                out += """
                    server {
                        listen 127.0.0.1:\(Self.httpPort);
                        server_name \(names);
                \(body(false))
                    }

                """
            }
        }
        return out + "}\n"
    }

    // Dev servers (Next.js, Vite, portless, …). `.localhost` names may not resolve outside a browser, so nginx connects
    // to the loopback address and keeps the name in the Host header and TLS SNI for name-based routers.
    static func isLoopback(_ host: String) -> Bool {
        ["127.0.0.1", "::1", "localhost"].contains(host) || host.hasSuffix(".localhost")
    }

    /// A server on this Mac can listen on 127.0.0.1 or only on ::1 (Node uses ::1 for "localhost"), so nginx tries both.
    /// max_fails=0: a server that restarts is never marked down. ::1 gets only the requests that 127.0.0.1 refuses.
    func proxyUpstream(_ name: String, _ url: URL) -> String {
        guard let host = url.host, Self.isLoopback(host) else { return "" }
        let port = url.port ?? (url.scheme == "https" ? 443 : 80)
        return "    upstream corral-\(name) { server 127.0.0.1:\(port) max_fails=0; server [::1]:\(port) max_fails=0 backup; }\n"
    }

    func proxyBody(_ url: URL, name: String) -> String {
        let host = url.host ?? "127.0.0.1"
        let port = url.port.map { ":\($0)" } ?? ""
        let target = Self.isLoopback(host) ? "corral-\(name)" : host + port
        let tls = url.scheme == "https" ? "proxy_ssl_server_name on;\n            proxy_ssl_name \(host);" : ""
        return """
                location / {
                    proxy_pass \(url.scheme ?? "http")://\(target);
                    proxy_http_version 1.1;
                    proxy_set_header Host "\(host)\(port)";
                    proxy_set_header Upgrade $http_upgrade;
                    proxy_set_header Connection $connection_upgrade;
                    proxy_set_header Origin $corral_origin;
                    proxy_set_header X-Forwarded-Host $host;
                    proxy_set_header X-Forwarded-Proto $scheme;
                    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
                    proxy_buffering off;
                    proxy_read_timeout 1h;
                    \(tls)
                }
        """
    }

    // WordPress multisite in subdirectories: map /site/wp-admin/... and /site/*.php back to the core files.
    // Harmless for a single-site install: the rules only apply to paths that do not exist.
    static let wordPressRules = """
            if (!-e $request_filename) {
                rewrite /wp-admin$ $scheme://$host$uri/ permanent;
                rewrite ^(/[^/]+)?(/wp-.*) $2 last;
                rewrite ^(/[^/]+)?(/.*\\.php) $2 last;
            }
    """

    /// Magento's nginx.conf.sample: versioned static URLs, static files that Magento writes on the first request,
    /// and media through get.php.
    static let magentoRules = """
            location /static/ {
                location ~ ^/static/version\\d*/ { rewrite ^/static/version\\d*/(.*)$ /static/$1 last; }
                if (!-f $request_filename) { rewrite ^/static/(.*)$ /static.php?resource=$1 last; }
            }
            location /media/ { try_files $uri $uri/ /get.php$is_args$args; }
    """

    // Front-controller routing (Laravel, Symfony, Statamic, …) plus per-framework rules.
    // Herd instead routes everything through Valet's server.php + PHP drivers.
    private func siteBody(_ site: Site, sock: String, debugSock: String? = nil, https: Bool) -> String {
        // `set` inside `if` is the safe use of `if` in nginx. fastcgi_pass reads the variable for each request.
        let indent = "\n                    "
        let pass = debugSock.map {
            ["set $php_sock \"\(sock)\";", "if ($corral_debug) { set $php_sock \"\($0)\"; }"]
                // The app creates the file while an editor listens. nginx checks it for each request, so a change needs no reload.
                + (config.xdebug.detectEditor ? ["if (-f \"\(editorFlag)\") { set $php_sock \"\($0)\"; }"] : [])
                + ["fastcgi_pass \"unix:$php_sock\";"]
            }.map { $0.joined(separator: indent)
        } ?? "fastcgi_pass \"unix:\(sock)\";"
        let driver = drivers[site.name]
        // With a driver, PHP picks the file for every request. Without one, nginx does.
        let route = driver == nil ? """
                location / { try_files \(site.isStatamic ? "/static${uri}_$args.html " : "")$uri $uri/ /index.php?$query_string; }
                location ~ /\\.(?!well-known) { deny all; }
                # Also /update.php/selection (Drupal) and /index.php/admin (Craft, Joomla, Magento): the rest is PATH_INFO.
                # try_files clears $fastcgi_path_info, so $path_info keeps it.
                location ~ [^/]\\.php(/|$) {
                    fastcgi_split_path_info ^(.+?\\.php)(/.*)$;
                    set $path_info $fastcgi_path_info;
                    try_files $fastcgi_script_name =404;
                    fastcgi_param PATH_INFO $path_info;
        """ : """
                location ~ /\\.(?!well-known) { deny all; }
                location ^~ /corral-static/ { internal; alias "/"; } # the driver names the file in X-Accel-Redirect
                location / {
                    fastcgi_param CORRAL_DRIVER "\(driver!)";
                    fastcgi_param CORRAL_PATH "\(site.path)";
                    fastcgi_param CORRAL_NAME "\(site.name)";
                    fastcgi_param CORRAL_URI $uri;
        """
        return """
                root "\(site.docroot)";
                index index.php index.html;
                charset utf-8;
                \(config.directoryListing ? "autoindex on;" : "")
        \(site.isWordPress && driver == nil ? Self.wordPressRules : "")
        \(site.isMagento && driver == nil ? Self.magentoRules : "")
                \(site.overrides.nginx ?? "")
                \(watchesVisits(site) ? "access_log \"\(devVisits(site.name))\" corral_visit;" : "")
        \(route)
                    \(pass)
                    fastcgi_index index.php;
                    fastcgi_param SCRIPT_FILENAME \(driver == nil ? "$document_root$fastcgi_script_name" : "\"\(driverRouter)\"");
                    fastcgi_param DOCUMENT_ROOT $document_root;
                    fastcgi_param QUERY_STRING $query_string;
                    fastcgi_param REQUEST_METHOD $request_method;
                    fastcgi_param CONTENT_TYPE $content_type;
                    fastcgi_param CONTENT_LENGTH $content_length;
                    fastcgi_param SCRIPT_NAME $fastcgi_script_name;
                    fastcgi_param REQUEST_URI $request_uri;
                    fastcgi_param DOCUMENT_URI $document_uri;
                    fastcgi_param SERVER_PROTOCOL $server_protocol;
                    fastcgi_param GATEWAY_INTERFACE CGI/1.1;
                    fastcgi_param SERVER_SOFTWARE nginx;
                    fastcgi_param REMOTE_ADDR $remote_addr;
                    fastcgi_param REMOTE_PORT $remote_port;
                    fastcgi_param SERVER_ADDR $server_addr;
                    fastcgi_param SERVER_NAME $host;
                    fastcgi_param SERVER_PORT \(https ? 443 : 80);
                    \(https ? "fastcgi_param HTTPS on;" : "")
                    fastcgi_param REDIRECT_STATUS 200;
                    \(config.dumps ? "fastcgi_param VAR_DUMPER_FORMAT server;\n            fastcgi_param VAR_DUMPER_SERVER 127.0.0.1:\(Self.dumpPort);" : "")
                    fastcgi_param HTTP_PROXY "";
                    fastcgi_buffers 16 64k;
                    fastcgi_buffer_size 64k;
                }
        """
    }

    /// The socket for `DB_HOST=localhost`. PHP looks for /tmp/mysql.sock, but DBngin and Herd create
    /// /tmp/mysql_3306.sock or /tmp/mysql-3306.sock. nil when PHP's default already works or no MySQL runs.
    /// ponytail: picks one server (3306 first) when several run. Add a config key if that is not enough.
    static func mysqlSocket(in dir: String = "/tmp") -> String? {
        let fm = FileManager.default
        if fm.fileExists(atPath: dir + "/mysql.sock") { return nil }
        let socks = ((try? fm.contentsOfDirectory(atPath: dir)) ?? [])
            .filter { $0.hasPrefix("mysql") && !$0.hasPrefix("mysqlx") && $0.hasSuffix(".sock") }
            .sorted { ($0.contains("3306") ? 0 : 1, $0) < ($1.contains("3306") ? 0 : 1, $1) }
        return socks.first.map { dir + "/" + $0 }
    }

    /// php.ini values that Corral sets for every PHP version, in FPM and in the bin/ shims.
    func phpOverrides() -> [(String, String)] {
        Self.mysqlSocket().map { [("mysqli.default_socket", $0), ("pdo_mysql.default_socket", $0)] } ?? []
    }

    /// One pool for the version, plus one small pool for each of its sites with own php.ini values.
    /// With `debug`, the same pools get their own pid file, log and sockets. They run on demand, and a request has no time limit,
    /// because a debug session waits at a breakpoint.
    func fpmConf(_ version: String, sites: [Site] = [], debug: Bool = false) -> String {
        let values = { (extra: [String: String]) in
            // The queries file comes before the site values, so a site can still set its own auto_prepend_file.
            let queries = self.config.queries ? [("auto_prepend_file", self.queriesScript)] : []
            return (self.phpOverrides() + queries + extra.sorted { $0.key < $1.key }).map { "php_value[\($0.0)] = \"\($0.1)\"\n" }.joined()
        }
        let pool = config.fpm[version] ?? FpmPool()
        let pm = switch debug ? "ondemand" : pool.pm {
        case "static": ""
        case "ondemand": "pm.process_idle_timeout = 10s"
        default: "pm.start_servers = \(min(2, pool.maxChildren))\npm.min_spare_servers = 1\npm.max_spare_servers = \(min(3, pool.maxChildren))"
        }
        let limits = debug ? "" : (pool.requestTerminateTimeout > 0 ? "request_terminate_timeout = \(pool.requestTerminateTimeout)s\n" : "")
            + (pool.slowlogTimeout > 0 ? "request_slowlog_timeout = \(pool.slowlogTimeout)s\nslowlog = \"\(logs)/php\(version)-slow.log\"\n" : "")
        var out = """
        [global]
        pid = "\(debug ? debugPid(version) : "\(run)/php\(version)-fpm.pid")"
        error_log = "\(logs)/php\(version)\(debug ? "-debug" : "")-fpm.log"
        daemonize = yes

        [corral\(debug ? "-debug" : "")]
        listen = "\(sock(version, debug: debug))"
        listen.mode = 0600
        pm = \(debug ? "ondemand" : pool.pm)
        pm.max_children = \(pool.maxChildren)
        \(pm)
        catch_workers_output = yes
        \(limits)\(values([:]))
        """
        for site in sites where site.overrides.php?.isEmpty == false {
            out += """

            [site-\(site.name)]
            listen = "\(sock(version, for: site, debug: debug))"
            listen.mode = 0600
            pm = ondemand
            pm.max_children = \(pool.maxChildren)
            pm.process_idle_timeout = 10s
            catch_workers_output = yes
            \(limits)\(values(site.overrides.php ?? [:]))
            """
        }
        return out
    }

    /// Returns the PHP versions whose FPM configuration changed. A running php-fpm of those reloads.
    @discardableResult
    func writeConfigs() throws -> Set<String> {
        for d in [conf, logs, certs, run + "/tmp", profilesDir, devDir] { try mkdirs(d) }
        let installed = phpVersions()
        let sites = sites()
        if let bad = sites.first(where: { $0.overridesError != nil }) {
            throw CorralError("Invalid \(bad.path)/.corral.json: \(bad.overridesError!)")
        }
        try Self.driverRouterPHP.write(toFile: driverRouter, atomically: true, encoding: .utf8)
        drivers = findDrivers(sites, installed).drivers
        try nginxConf(sites: sites, installed: installed).write(toFile: conf + "/nginx.conf", atomically: true, encoding: .utf8)
        try queriesPHP.write(toFile: queriesScript, atomically: true, encoding: .utf8)
        var changed = Set<String>()
        for v in installed.keys {
            let file = "\(conf)/php\(v)-fpm.conf", text = fpmConf(v, sites: sites.filter { php(for: $0, installed) == v })
            guard (try? String(contentsOfFile: file, encoding: .utf8)) != text else { continue }
            try text.write(toFile: file, atomically: true, encoding: .utf8)
            reloadPHP(v)
            changed.insert(v)
        }
        // Debug pools: a config file for each version that has one, and none for the others.
        let debugging = debugVersions(installed)
        for v in installed.keys {
            let file = "\(conf)/php\(v)-debug-fpm.conf"
            guard debugging.contains(v) else { try? FileManager.default.removeItem(atPath: file); continue }
            let text = fpmConf(v, sites: sites.filter { php(for: $0, installed) == v }, debug: true)
            guard (try? String(contentsOfFile: file, encoding: .utf8)) != text else { continue }
            try text.write(toFile: file, atomically: true, encoding: .utf8)
            reloadPHP(v, debug: true)
        }
        try writeShims(installed)
        return changed
    }

    /// Folder with the phars of the bundled tools and versions.json. Corral.app has it as Resources/phar. CORRAL_PHAR_DIR overrides it.
    static var pharDir: String? {
        let dir = ProcessInfo.processInfo.environment["CORRAL_PHAR_DIR"]
            ?? executable.map { ($0 as NSString).deletingLastPathComponent + "/../Resources/phar" }
        return dir.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }
    }

    /// bin/corral, bin/php (global version) and bin/php84 etc. Add bin/ to PATH to use them.
    /// With a global PHP it also writes bin/composer, bin/wp, bin/laravel, and bin/cpx. They run on that PHP.
    func writeShims(_ installed: [String: String], pharDir: String? = Corral.pharDir) throws {
        let exe = Self.executable // resolve before removing bin/, it holds the symlink we may run through
        try? FileManager.default.removeItem(atPath: binDir)
        try mkdirs(binDir)
        if let exe {
            try FileManager.default.createSymbolicLink(atPath: binDir + "/corral", withDestinationPath: exe)
        }
        let global = globalPHP(installed)
        // Query recording: the CLI records too, through an ini file that child processes also read.
        try? FileManager.default.removeItem(atPath: cliIni)
        var env = ""
        if config.queries {
            try mkdirs(cliIni)
            try "auto_prepend_file = \"\(queriesScript)\"\n".write(toFile: cliIni + "/corral-queries.ini", atomically: true, encoding: .utf8)
            env = "export PHP_INI_SCAN_DIR=\"${PHP_INI_SCAN_DIR}:\(cliIni)\"\n"
        }
        for (v, fpm) in installed {
            let ini = iniArgs(fpm) + phpOverrides().flatMap { ["-d", "\($0.0)=\($0.1)"] }
            let args = ([cliPath(fpm)] + ini).map { "\"\($0)\"" }.joined(separator: " ")
            for name in ["php" + v.replacingOccurrences(of: ".", with: "")] + (v == global ? ["php"] : []) {
                let path = "\(binDir)/\(name)"
                try "#!/bin/sh\n\(env)exec \(args) \"$@\"\n".write(toFile: path, atomically: true, encoding: .utf8)
                chmod(path, 0o755)
            }
            guard v == global else { continue }
            // WP-CLI 2.12 prints deprecation notices from its own code on PHP 8.5, so the wp shim hides them (8191 = E_ALL without deprecations).
            for tool in Self.tools {
                let flags = tool.name == "wp" ? "\"-d\" \"error_reporting=8191\" " : ""
                // An updated copy in tools/ wins over the copy inside Corral.app. The shim checks at run time, so an update needs no rewrite.
                var lines = ["p=\"\(toolsDir)/\(tool.file)\""]
                if let pharDir { lines.append("[ -f \"$p\" ] || p=\"\(pharDir)/\(tool.file)\"") }
                lines.append("[ -f \"$p\" ] || { echo \"\(tool.title) is not installed. Run: corral tools:update \(tool.name)\" >&2; exit 1; }")
                let path = "\(binDir)/\(tool.name)"
                try "#!/bin/sh\n\(env)\(lines.joined(separator: "\n"))\nexec \(args) \(flags)\"$p\" \"$@\"\n".write(toFile: path, atomically: true, encoding: .utf8)
                chmod(path, 0o755)
            }
        }
        try writeNodeShims()
    }

    // MARK: Updates

    /// Corral.app that holds the running binary. Bundle.main is wrong when the CLI runs through the bin/corral symlink.
    static let appBundle: Bundle? = executable.flatMap {
        let app = URL(fileURLWithPath: $0).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return app.pathExtension == "app" ? Bundle(url: app) : nil
    }
    static var appVersion: String? { appBundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String }

    struct Update: Sendable { let version: String, url: String, sha256: String }

    /// The newest GitHub release of Corral when it is newer than this app. A build that is not an app bundle (swift run) never updates.
    func availableUpdate() throws -> Update? {
        guard let current = Self.appVersion else { return nil }
        let api = ProcessInfo.processInfo.environment["CORRAL_RELEASES_URL"] ?? "https://api.github.com/repos/writeshh/corral/releases?per_page=10"
        let text = try sh("/usr/bin/curl", ["-fsSL", "-H", "Accept: application/vnd.github+json", api])
        return Self.newest(in: (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [[String: Any]] ?? [], than: current)
    }

    /// `releases` is newest first. Only v1.2.3 tags count: "php-builds" is a release too.
    static func newest(in releases: [[String: Any]], than current: String) -> Update? {
        for r in releases where r["draft"] as? Bool != true && r["prerelease"] as? Bool != true {
            guard let tag = r["tag_name"] as? String, tag.range(of: #"^v\d+\.\d+\.\d+$"#, options: .regularExpression) != nil else { continue }
            let version = String(tag.dropFirst())
            guard version.compare(current, options: .numeric) == .orderedDescending else { return nil }
            guard let asset = (r["assets"] as? [[String: Any]])?.first(where: { $0["name"] as? String == "Corral.zip" }),
                  let url = asset["browser_download_url"] as? String,
                  let digest = asset["digest"] as? String, digest.hasPrefix("sha256:") else { continue }
            return Update(version: version, url: url, sha256: String(digest.dropFirst(7)))
        }
        return nil
    }

    /// Downloads Corral.zip, checks its SHA-256 from the release, and swaps it in for the installed app.
    /// The running copy keeps working. The new one runs after a relaunch.
    func installUpdate(_ update: Update) throws {
        let fm = FileManager.default
        guard let app = Self.appBundle?.bundleURL else { throw CorralError("Corral can update only the installed app.") }
        let tmp = fm.temporaryDirectory.appendingPathComponent("corral-update-\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        let zip = tmp.appendingPathComponent("Corral.zip").path
        try sh("/usr/bin/curl", ["-fsSL", update.url, "-o", zip])
        let actual = try sh("/usr/bin/shasum", ["-a", "256", zip]).split(separator: " ").first.map(String.init)
        guard actual == update.sha256 else { throw CorralError("Checksum mismatch for Corral \(update.version). Corral did not install it.") }
        try sh("/usr/bin/ditto", ["-x", "-k", zip, tmp.path])
        let fresh = tmp.appendingPathComponent("Corral.app")
        guard Bundle(url: fresh)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String == update.version else {
            throw CorralError("The download is not Corral \(update.version). Corral did not install it.")
        }
        _ = try fm.replaceItemAt(app, withItemAt: fresh)
    }

    // MARK: Processes

    /// The real binary. The CLI runs through the bin/corral symlink, and Bundle.main does not follow it.
    static let executable = Bundle.main.executableURL?.resolvingSymlinksInPath().path

    /// Order: CORRAL_<NAME> override, the copy inside Corral.app, then Homebrew.
    func tool(_ name: String) throws -> String {
        if let p = ProcessInfo.processInfo.environment["CORRAL_\(name.uppercased())"] { return p }
        if let bundled = Self.executable.map({ ($0 as NSString).deletingLastPathComponent + "/../Resources/bin/\(name)" }),
           FileManager.default.isExecutableFile(atPath: bundled) { return bundled }
        for dir in ["bin", "sbin"] where FileManager.default.isExecutableFile(atPath: "\(brew)/\(dir)/\(name)") {
            return "\(brew)/\(dir)/\(name)"
        }
        throw CorralError("\(name) not found. Run Corral from Corral.app (build it with ./bundle.sh), or run: brew install \(name)")
    }

    private var nginxArgs: [String] { ["-p", home + "/", "-c", conf + "/nginx.conf", "-e", logs + "/nginx-error.log"] }

    /// Versions that need a running FPM pool: the global one plus every isolated one that's installed.
    func neededPHP(_ installed: [String: String]) -> [String] {
        Self.sortVersions(Set(sites().compactMap { php(for: $0, installed) } + [globalPHP(installed)].compactMap { $0 }))
    }

    func status() -> [(String, Bool)] {
        [("nginx", alive(run + "/nginx.pid")), ("dnsmasq", alive(run + "/dnsmasq.pid"))]
            + neededPHP(phpVersions()).map { ("php \($0)", alive("\(run)/php\($0)-fpm.pid")) }
            + debugVersions(phpVersions()).map { ("php \($0) debug", alive(debugPid($0))) }
    }

    var isRunning: Bool { alive(run + "/nginx.pid") }

    /// `start` creates this file and `stop` removes it. The app starts the services again
    /// after a login or a crash only while the file exists.
    var wantsRunning: Bool { FileManager.default.fileExists(atPath: run + "/autostart") }

    /// Idempotent: writes configs, starts whatever is down, reloads nginx if it's already up.
    func start() throws {
        if !cleanStaleRuns().isEmpty { try save() }
        try writeConfigs()
        cleanProfiles()
        updateEditorFlag()
        try renewCertificates()
        let installed = phpVersions()
        if installed.isEmpty { throw CorralError("No PHP found. Install it with: corral php:install \(Self.recommendedPHP)") }
        for v in neededPHP(installed) where !alive("\(run)/php\(v)-fpm.pid") {
            stopOrphanWorkers(v)
            try sh(installed[v]!, ["--fpm-config", "\(conf)/php\(v)-fpm.conf"] + iniArgs(installed[v]!))
        }
        let debugging = debugVersions(installed)
        for v in installed.keys where !debugging.contains(v) { stopPID(debugPid(v)) } // the setting is off, or the build has no Xdebug
        for v in debugging where !alive(debugPid(v)) {
            stopOrphanWorkers(v, debug: true)
            try sh(installed[v]!, ["--fpm-config", "\(conf)/php\(v)-debug-fpm.conf"] + debugArgs(installed[v]!))
        }
        // dnsmasq reads its names only at start. Restart it when a TLD or a site domain changes.
        let dns = dnsmasqConf(sites()), dnsFile = conf + "/dnsmasq.conf"
        if (try? String(contentsOfFile: dnsFile, encoding: .utf8)) != dns {
            try dns.write(toFile: dnsFile, atomically: true, encoding: .utf8)
            if let pid = readPid(run + "/dnsmasq.pid"), alive(run + "/dnsmasq.pid") {
                kill(pid, SIGTERM)
                for _ in 0..<30 where alive(run + "/dnsmasq.pid") { usleep(100_000) }
            }
        }
        if !alive(run + "/dnsmasq.pid") { try sh(tool("dnsmasq"), ["--conf-file=" + dnsFile]) }
        let nginx = try tool("nginx")
        try sh(nginx, nginxArgs + ["-t", "-q"])
        if isRunning {
            try sh(nginx, nginxArgs + ["-s", "reload"])
            usleep(250_000) // ponytail: reload is async (<100ms observed); poll worker PIDs if this ever races
        } else {
            try sh(nginx, nginxArgs)
        }
        FileManager.default.createFile(atPath: run + "/autostart", contents: nil)
        startDevWithCorral(sites())
    }

    /// Workers of a php-fpm master that died keep its sockets open. A new php-fpm then fails with
    /// "Another FPM instance seems to already listen". Stop the processes that hold the sockets.
    func stopOrphanWorkers(_ version: String, debug: Bool = false) {
        // Debug pool sockets are php8.4-debug.sock and php8.4-debug-<hash>.sock. The other pool must leave them alone.
        let socks = ((try? FileManager.default.contentsOfDirectory(atPath: run)) ?? [])
            .filter { $0.hasPrefix("php\(version)") && $0.hasSuffix(".sock") && $0.hasPrefix("php\(version)-debug") == debug }
        for sock in socks {
            for pid in ((try? sh("/usr/sbin/lsof", ["-t", "\(run)/\(sock)"])) ?? "").split(separator: "\n").compactMap({ pid_t($0) }) {
                kill(pid, SIGTERM)
            }
        }
        if !socks.isEmpty { usleep(200_000) }
    }

    func dnsmasqConf(_ sites: [Site]) -> String {
        """
        port=\(Self.dnsPort)
        listen-address=127.0.0.1
        bind-interfaces
        no-resolv
        no-hosts
        address=/\(dnsNames(sites).joined(separator: "/"))/\(config.loopback)
        pid-file=\(run)/dnsmasq.pid

        """
    }

    /// A restart passes `devServers: false`, so the dev servers keep running.
    func stop(devServers: Bool = true) {
        if devServers { stopAllDev() }
        try? FileManager.default.removeItem(atPath: run + "/autostart")
        let pids = ((try? FileManager.default.contentsOfDirectory(atPath: run)) ?? []).filter { $0.hasSuffix(".pid") }
        for f in pids { if let pid = readPid(run + "/" + f) { kill(pid, SIGTERM) } }
        for _ in 0..<30 where pids.contains(where: { alive(run + "/" + $0) }) { usleep(100_000) }
    }

    /// Re-render and reload if running; just re-render otherwise.
    func apply() throws {
        try save()
        if isRunning { try start() } else { try writeConfigs() }
    }

    // MARK: corral run

    /// What `corral run` changed, kept in a file while it runs. A SIGKILL skips its cleanup, so the next
    /// `start` (or the app, every 15 s) puts the old proxy back when the process is gone.
    struct RunRecord: Codable { var pid: Int32; var proxy: String?; var secured: Bool }

    func runRecordPath(_ name: String) -> String { "\(run)/corral-run-\(name).json" }

    /// Restores the config for each `corral run` whose process is gone, and returns the names. Does not save.
    // ponytail: a new process with the reused pid keeps the proxy until it ends too.
    func cleanStaleRuns() -> [String] {
        let fm = FileManager.default
        var names: [String] = []
        for file in (try? fm.contentsOfDirectory(atPath: run)) ?? [] where file.hasPrefix("corral-run-") && file.hasSuffix(".json") {
            let path = "\(run)/\(file)"
            guard let data = fm.contents(atPath: path), let record = try? JSONDecoder().decode(RunRecord.self, from: data) else { continue }
            if kill(record.pid, 0) == 0 || errno == EPERM { continue } // still running
            let name = String(file.dropFirst("corral-run-".count).dropLast(".json".count))
            config.proxies[name] = record.proxy
            if !record.secured { config.secured.remove(name) }
            try? fm.removeItem(atPath: path)
            names.append(name)
        }
        return names
    }

    // MARK: TLS (same approach as Valet's Site.php: local CA + per-site leaf, trusted in the login keychain)

    var caPem: String { certs + "/CorralCA.pem" }

    @discardableResult
    func ensureCA() throws -> Bool {
        if FileManager.default.fileExists(atPath: caPem) { return false }
        try mkdirs(certs)
        let cfg = certs + "/ca.cnf"
        try """
        [req]
        distinguished_name = dn
        prompt = no
        [dn]
        CN = Corral Local CA
        O = Corral
        [v3_ca]
        basicConstraints = critical,CA:TRUE
        keyUsage = critical,keyCertSign,cRLSign
        subjectKeyIdentifier = hash
        """.write(toFile: cfg, atomically: true, encoding: .utf8)
        try sh("/usr/bin/openssl", ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "3650", "-config", cfg,
                                    "-extensions", "v3_ca", "-keyout", certs + "/CorralCA.key", "-out", caPem])
        chmod(certs + "/CorralCA.key", 0o600)
        return true
    }

    func trustCA() throws {
        try sh("/usr/bin/security", ["add-trusted-cert", "-r", "trustRoot", "-k",
                                     NSHomeDirectory() + "/Library/Keychains/login.keychain-db", caPem])
    }

    /// One certificate for all of a site's names. Files use the first name.
    func makeCert(_ hosts: [String], days: Int = 397) throws {
        let host = hosts[0], base = "\(certs)/\(host)"
        try """
        basicConstraints = CA:FALSE
        keyUsage = critical,digitalSignature,keyEncipherment
        extendedKeyUsage = serverAuth
        subjectAltName = \(Self.sanList(hosts))
        """.write(toFile: base + ".ext", atomically: true, encoding: .utf8)
        try sh("/usr/bin/openssl", ["req", "-new", "-newkey", "rsa:2048", "-nodes", "-subj", "/CN=\(host)",
                                    "-keyout", base + ".key", "-out", base + ".csr"])
        // 397 days: Apple rejects longer-lived leaf certificates (Valet's Site.php has the same cap).
        try sh("/usr/bin/openssl", ["x509", "-req", "-sha256", "-days", "\(days)", "-in", base + ".csr",
                                    "-CA", caPem, "-CAkey", certs + "/CorralCA.key",
                                    "-set_serial", "0x" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16),
                                    "-extfile", base + ".ext", "-out", base + ".crt"])
    }

    /// Certificate file of a secured site. Files use the first name (`<site>.<tld>`).
    func certPath(_ site: Site) -> String { "\(certs)/\(host(site)).crt" }

    /// The expiry date of a PEM certificate. Read in-process: one openssl call per site made `start` seconds slower.
    func certExpiry(_ path: String) -> Date? {
        guard let pem = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let parts = pem.components(separatedBy: "-----")
        guard parts.count > 2,
              let der = Data(base64Encoded: parts[2], options: .ignoreUnknownCharacters),
              let cert = SecCertificateCreateWithData(nil, der as CFData),
              let values = SecCertificateCopyValues(cert, [kSecOIDX509V1ValidityNotAfter] as CFArray, nil) as? [String: Any],
              let field = values[kSecOIDX509V1ValidityNotAfter as String] as? [String: Any],
              let seconds = field[kSecPropertyKeyValue as String] as? NSNumber else { return nil }
        return Date(timeIntervalSinceReferenceDate: seconds.doubleValue)
    }

    /// True when the certificate is missing, unreadable, or expires within `days`.
    func certNeedsRenewal(_ path: String, days: Int = 30) -> Bool {
        guard let expiry = certExpiry(path) else { return true }
        return expiry < Date().addingTimeInterval(TimeInterval(days * 86400))
    }

    /// True when the certificate was made for other names, for example before a TLD or domain change.
    /// makeCert writes the names to the .ext file next to the certificate.
    func certNamesChanged(_ site: Site) -> Bool {
        let ext = (try? String(contentsOfFile: "\(certs)/\(host(site)).ext", encoding: .utf8)) ?? ""
        return !ext.components(separatedBy: "\n").contains("subjectAltName = \(Self.sanList(hostnames(site)))")
    }

    static func sanList(_ hosts: [String]) -> String { hosts.map { "DNS:\($0),DNS:*.\($0)" }.joined(separator: ",") }

    /// Re-issues each secured site's certificate that is missing, expires within 30 days, or lacks a name.
    /// Herd and Valet never do this, so their sites break after a year. No prompt: the CA is already trusted.
    /// ponytail: runs on `corral start` only. Add a daily timer if Corral ever runs for months without a restart.
    @discardableResult
    func renewCertificates(within days: Int = 30) throws -> [String] {
        let due = sites().filter { !hasOwnCert($0) && isSecured($0) && (certNeedsRenewal(certPath($0), days: days) || certNamesChanged($0)) }
        guard !due.isEmpty else { return [] }
        try ensureCA()
        for site in due { try makeCert(hostnames(site)) }
        return due.map(\.name)
    }

    func setSecure(_ site: Site, _ on: Bool) throws {
        if on {
            if try ensureCA() { try trustCA() }
            try makeCert(hostnames(site))
            config.secured.insert(site.name)
            config.ownCerts.remove(site.name)
        } else {
            config.secured.remove(site.name)
            config.ownCerts.remove(site.name)
            for ext in ["crt", "key", "csr", "ext"] { try? FileManager.default.removeItem(atPath: "\(certs)/\(host(site)).\(ext)") }
        }
        try apply()
    }

    /// The site uses a certificate that the user gave. After a TLD change its file is gone, and the site gets one from Corral.
    func hasOwnCert(_ site: Site) -> Bool {
        config.ownCerts.contains(site.name) && FileManager.default.fileExists(atPath: certPath(site))
    }

    /// Serves a site with the user's own certificate, for example from mkcert or a company CA. Corral copies the PEM files.
    /// `key` can be the same file as `cert`. Returns a warning when the certificate is not for the site's name.
    func useCertificate(_ site: Site, cert: String, key: String) throws -> String? {
        let openssl = "/usr/bin/openssl", empty = ["-passin", "pass:"] // no prompt for a key with a password
        guard let of = try? sh(openssl, ["x509", "-in", cert, "-noout", "-pubkey"]) else { throw CorralError("\(cert) is not a PEM certificate.") }
        guard let from = try? sh(openssl, ["pkey", "-in", key, "-pubout"] + empty) else { throw CorralError("\(key) is not a PEM key without a password.") }
        guard of == from else { throw CorralError("The key \(key) does not belong to the certificate \(cert).") }
        try mkdirs(certs)
        // Read both before the first write: a file of the site itself can be the source.
        let files = try [("crt", Data(contentsOf: URL(fileURLWithPath: cert))), ("key", Data(contentsOf: URL(fileURLWithPath: key)))]
        for (ext, data) in files {
            let file = "\(certs)/\(host(site)).\(ext)"
            try data.write(to: URL(fileURLWithPath: file), options: .atomic)
            chmod(file, 0o600)
        }
        config.secured.insert(site.name)
        config.ownCerts.insert(site.name)
        try apply()
        let text = (try? sh(openssl, ["x509", "-in", certPath(site), "-noout", "-text"])) ?? ""
        return Self.certificate(text, covers: host(site)) ? nil : "The certificate is not for \(host(site)). Browsers show a warning."
    }

    /// Browsers read only the DNS names in the certificate, not its CN. "*" stands for one label. `text` is from openssl x509 -text.
    static func certificate(_ text: String, covers host: String) -> Bool {
        let names = text.matches(of: /DNS:([^\s,]+)/).map { $0.1.lowercased() }
        return names.contains(host) || names.contains("*" + host.drop { $0 != "." })
    }

    // MARK: One-time system setup (the only part that needs root)

    /// Why Corral cannot use the address, or nil. Only private addresses: the setup adds the address to lo0, and a public one
    /// would hide a real server. 127.0.0.1 is out, because `uninstall` removes the address again.
    static func loopbackProblem(_ address: String) -> String? {
        let parts = address.split(separator: ".", omittingEmptySubsequences: false).compactMap { part in UInt8(part).flatMap { String($0) == part ? $0 : nil } }
        guard parts.count == 4, address.filter({ $0 == "." }).count == 3 else { return "\(address) is not an IPv4 address." }
        if address == "127.0.0.1" { return "127.0.0.1 belongs to macOS. Use another address, for example \(defaultLoopback) or 10.200.10.1." }
        let ok = parts[0] == 127 || parts[0] == 10 || (parts[0] == 172 && (16...31).contains(parts[1])) || (parts[0] == 192 && parts[1] == 168)
        return ok && !(parts[3] == 0 || parts[3] == 255) ? nil : "Use a private address, for example \(defaultLoopback) or 10.200.10.1."
    }

    /// Moves every site to another address, for example one that a container can also reach. It asks for the password once.
    func setLoopback(_ address: String) throws {
        if let problem = Self.loopbackProblem(address) { throw CorralError(problem) }
        let old = config.loopback
        guard address != old else { return }
        config.loopback = address
        do { try runAsAdmin("/sbin/ifconfig lo0 -alias \(old) 2>/dev/null || true\n" + installScript()) } catch { config.loopback = old; throw error }
        try apply()
    }

    /// True when the resolver file sends the domain to Corral's dnsmasq (and not, for example, to Herd's).
    static func resolverIsCorral(_ path: String) -> Bool {
        (try? String(contentsOfFile: path, encoding: .utf8))?.contains("port \(dnsPort)") ?? false
    }

    var isInstalled: Bool { missingResolvers().isEmpty }

    // MARK: Sharing .test with Herd

    static let resolverBackup = "/Library/Application Support/Corral/herd-resolver-test"
    var ownsTest: Bool { Self.resolverIsCorral("/etc/resolver/" + Self.sharedTLD) }

    static var herdIsRunning: Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "de.beyondco.herd" }
    }

    private static let flushDNS = "dscacheutil -flushcache; killall -HUP mDNSResponder 2>/dev/null || true"

    /// Points .test at Corral. Keeps Herd's resolver file in a root-owned folder for `handback`.
    func takeoverScript() -> String {
        let file = "/etc/resolver/\(Self.sharedTLD)"
        return """
        set -e
        mkdir -p /etc/resolver "\((Self.resolverBackup as NSString).deletingLastPathComponent)"
        if [ -f \(file) ] && ! grep -q 'port \(Self.dnsPort)' \(file); then cp -p \(file) "\(Self.resolverBackup)"; fi
        printf 'nameserver 127.0.0.1\\nport \(Self.dnsPort)\\n' > \(file)
        \(Self.flushDNS)
        """
    }

    /// Gives .test back: restores Herd's resolver file, or removes Corral's if there was none.
    func handbackScript() -> String {
        let file = "/etc/resolver/\(Self.sharedTLD)"
        return """
        if grep -q 'port \(Self.dnsPort)' \(file) 2>/dev/null; then
            if [ -f "\(Self.resolverBackup)" ]; then mv "\(Self.resolverBackup)" \(file); else rm -f \(file); fi
        fi
        \(Self.flushDNS)
        """
    }

    func takeover() throws {
        if Self.herdIsRunning { throw CorralError("Quit Herd first. Herd takes .test back while it runs.") }
        try runAsAdmin(takeoverScript())
    }

    func install() throws {
        if config.tld == Self.sharedTLD && Self.herdIsRunning { throw CorralError("Quit Herd first. Herd takes .test back while it runs.") }
        try runAsAdmin(installScript())
    }

    func installScript() throws -> String {
        let boot = """
        /sbin/ifconfig lo0 alias \(config.loopback)\(config.loopback.hasPrefix("127.") ? "" : " netmask 255.255.255.255") up
        printf 'rdr pass on lo0 inet proto tcp from any to \(config.loopback) port 80 -> 127.0.0.1 port \(Self.httpPort)\\nrdr pass on lo0 inet proto tcp from any to \(config.loopback) port 443 -> 127.0.0.1 port \(Self.httpsPort)\\n' | /sbin/pfctl -a com.apple/corral -f -
        /sbin/pfctl -E
        """
        let plist: [String: Any] = ["Label": Self.daemonLabel, "ProgramArguments": ["/bin/sh", "-c", boot], "RunAtLoad": true]
        let xml = String(decoding: try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0), as: UTF8.self)
        let resolvers = resolverTLDs(sites()).filter { $0 != Self.sharedTLD }
            .map { "printf 'nameserver 127.0.0.1\\nport \(Self.dnsPort)\\n' > /etc/resolver/\($0)" }
        return """
        set -e
        mkdir -p /etc/resolver
        \(resolvers.joined(separator: "\n"))
        \(config.tld == Self.sharedTLD ? takeoverScript() : "")
        cat > /Library/LaunchDaemons/\(Self.daemonLabel).plist <<'PLIST'
        \(xml)
        PLIST
        chown root:wheel /Library/LaunchDaemons/\(Self.daemonLabel).plist
        launchctl bootout system/\(Self.daemonLabel) 2>/dev/null || true
        launchctl bootstrap system /Library/LaunchDaemons/\(Self.daemonLabel).plist
        """
    }

    func uninstallScript() -> String {
        handbackScript() + """

        launchctl bootout system/\(Self.daemonLabel) 2>/dev/null || true
        rm -f /Library/LaunchDaemons/\(Self.daemonLabel).plist
        for f in /etc/resolver/*; do grep -q 'port \(Self.dnsPort)' "$f" 2>/dev/null && rm -f "$f"; done
        /sbin/pfctl -a com.apple/corral -F all 2>/dev/null || true
        /sbin/ifconfig lo0 -alias \(config.loopback) 2>/dev/null || true
        """
    }

    /// One admin prompt (like Herd's helper install), via the standard macOS authorization dialog.
    func runAsAdmin(_ script: String) throws {
        try mkdirs(conf)
        let path = conf + "/admin.sh"
        try script.write(toFile: path, atomically: true, encoding: .utf8)
        let escaped = path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        try sh("/usr/bin/osascript", ["-e", "do shell script \"/bin/sh \" & quoted form of \"\(escaped)\" with administrator privileges"])
    }

    // MARK: Migrate from Laravel Herd

    struct HerdImport {
        var parked: [String] = []
        var links: [String] = []
        var secured: [String] = []
        var skipped: [String] = []                  // Herd certificates with no matching site
        var php: String?
        var isolated: [String: String] = [:]        // site -> PHP version
        var proxies: [String: String] = [:]         // site -> upstream URL
        var installs: [String] = []                 // PHP versions to download
        var ini: [String: [String: String]] = [:]   // PHP version -> php.ini values that differ
        var node: [String] = []                     // sites with .nvmrc

        var summary: [String] {
            func list(_ items: [String]) -> String { items.isEmpty ? "none" : items.joined(separator: ", ") }
            var out = [
                "Parked folders: \(list(parked))",
                "Links: \(list(links))",
                "Sites to serve over HTTPS: \(secured.count)\(secured.isEmpty ? "" : " (\(secured.joined(separator: ", ")))")",
                "Global PHP: \(php ?? "not found in Herd")",
            ]
            if !isolated.isEmpty { out.append("PHP for one site: \(list(isolated.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }))") }
            if !installs.isEmpty { out.append("PHP to download: \(list(installs))") }
            for (v, values) in ini.sorted(by: { $0.key < $1.key }) {
                out.append("php.ini for PHP \(v): \(list(values.sorted { $0.key < $1.key }.map { "\($0.key) = \($0.value)" }))")
            }
            if !proxies.isEmpty { out.append("Proxies: \(list(proxies.sorted { $0.key < $1.key }.map { "\($0.key) -> \($0.value)" }))") }
            if !skipped.isEmpty { out.append("Certificates with no site (skipped): \(list(skipped))") }
            if !node.isEmpty { out.append("Sites with .nvmrc (Corral uses the versions in Herd's nvm, and corral uninstall:herd moves them to ~/.nvm): \(list(node))") }
            return out
        }
    }

    static let herdHome = NSHomeDirectory() + "/Library/Application Support/Herd"
    static var herdFound: Bool { FileManager.default.fileExists(atPath: herdHome + "/config/valet/config.json") }

    /// php.ini lines that only work inside Herd: its extension, dump loader and CA bundle.
    static let herdOnlyIni: Set<String> = ["extension", "zend_extension", "auto_prepend_file", "auto_append_file", "curl.cainfo", "openssl.cafile"]

    /// Copies Herd's parked folders, links, secured sites, PHP versions (global and per site), php.ini values
    /// and proxies. Reads Herd's files, never writes them. A dry run changes nothing and returns the plan.
    func importHerd(from herd: String = herdHome, trust: Bool = true, dryRun: Bool = false) throws -> HerdImport {
        let fm = FileManager.default
        let valet = herd + "/config/valet", sitesDir = valet + "/Sites"
        guard let data = fm.contents(atPath: valet + "/config.json"),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CorralError("No Herd configuration found in \(valet).")
        }
        func norm(_ p: String) -> String { URL(fileURLWithPath: p).standardizedFileURL.path }
        func isDir(_ p: String) -> Bool { var d: ObjCBool = false; return fm.fileExists(atPath: p, isDirectory: &d) && d.boolValue }
        func version(_ m: some StringProtocol, _ n: some StringProtocol) -> String { "\(m).\(n)" }
        let saved = config
        defer { if dryRun { config = saved } } // a dry run works on the config, then puts it back
        var result = HerdImport()

        // Herd's own Sites folder holds only its links. Those come next.
        for path in (json["paths"] as? [String] ?? []).map(norm)
        where path != norm(sitesDir) && isDir(path) && !config.parked.map(norm).contains(path) {
            config.parked.append(path)
            result.parked.append(path)
        }

        // Links: Sites/<name> is a symlink to the project folder.
        let existing = Dictionary(sites().map { ($0.name, norm($0.path)) }, uniquingKeysWith: { a, _ in a })
        for entry in ((try? fm.contentsOfDirectory(atPath: sitesDir)) ?? []).sorted() {
            guard let target = try? fm.destinationOfSymbolicLink(atPath: "\(sitesDir)/\(entry)"), isDir(target) else { continue }
            let name = Self.slug(entry)
            if existing[name] == norm(target) { continue } // already served under this name
            config.links[name] = norm(target)
            result.links.append(name)
        }

        // Nginx/<site>.<tld>: a proxy (`herd proxy`) or a site with its own PHP version (`herd isolate`).
        let tld = json["tld"] as? String ?? "test"
        var names = Set(sites().map(\.name))
        for file in ((try? fm.contentsOfDirectory(atPath: valet + "/Nginx")) ?? []).sorted() where file.hasSuffix("." + tld) {
            let name = Self.slug(String(file.dropLast(tld.count + 1)))
            let text = (try? String(contentsOfFile: "\(valet)/Nginx/\(file)", encoding: .utf8)) ?? ""
            if !names.contains(name), let m = text.firstMatch(of: /proxy_pass\s+(https?:\/\/[^;\s]+);/) {
                config.proxies[name] = String(m.1)
                result.proxies[name] = String(m.1)
                names.insert(name)
            } else if names.contains(name), config.isolated[name] == nil,
                      let m = text.firstMatch(of: /ISOLATED_PHP_VERSION=(?:php@)?(\d)\.?(\d+)/) ?? text.firstMatch(of: /herd(\d)(\d+)\.sock/) {
                config.isolated[name] = version(m.1, m.2)
                result.isolated[name] = version(m.1, m.2)
            }
        }

        // Secured sites: Certificates/<site>.<tld>.crt
        let all = sites()
        for file in ((try? fm.contentsOfDirectory(atPath: valet + "/Certificates")) ?? []).sorted() where file.hasSuffix(".\(tld).crt") {
            let name = Self.slug(String(file.dropLast(tld.count + 5)))
            guard let site = all.first(where: { $0.name == name }) else { result.skipped.append(name); continue }
            if config.secured.contains(name) { continue }
            if !dryRun {
                if try ensureCA(), trust { try trustCA() }
                try makeCert(hostnames(site))
            }
            config.secured.insert(name)
            result.secured.append(name)
        }

        // Global PHP: herd.sock links to herd84.sock for PHP 8.4.
        if let target = try? fm.destinationOfSymbolicLink(atPath: herd + "/herd.sock"),
           let m = (target as NSString).lastPathComponent.firstMatch(of: /^herd(\d)(\d+)\.sock$/) {
            config.php = version(m.1, m.2)
            result.php = config.php
        }

        let installed = phpVersions()
        result.installs = Self.sortVersions(Set([result.php].compactMap { $0 } + result.isolated.values).filter { installed[$0] == nil })
        if !dryRun { for v in result.installs { try installPHP(v) } }

        // php.ini values from config/php/84/php.ini, for the versions Corral has or installs now.
        for dir in ((try? fm.contentsOfDirectory(atPath: herd + "/config/php")) ?? []).sorted() {
            guard let m = dir.wholeMatch(of: /(\d)(\d+)/), let text = try? String(contentsOfFile: "\(herd)/config/php/\(dir)/php.ini", encoding: .utf8) else { continue }
            let v = version(m.1, m.2)
            let fpm = phpVersions()[v]
            guard fpm != nil || result.installs.contains(v) else { continue }
            let current = fpm.flatMap { try? String(contentsOfFile: iniPath(v, $0), encoding: .utf8) } ?? Self.defaultPhpIni
            var values: [String: String] = [:]
            for line in text.components(separatedBy: "\n") where !line.hasPrefix(";") && !line.hasPrefix("[") {
                let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                guard parts.count == 2, !Self.herdOnlyIni.contains(parts[0]), !parts[1].contains("Herd") else { continue }
                values[parts[0]] = parts[1]
            }
            values = values.filter { Self.iniValue(current, $0.key) != $0.value }
            if values.isEmpty { continue }
            result.ini[v] = values
            if !dryRun { try savePHPSettings(v, ini: values, pool: config.fpm[v] ?? FpmPool()) }
        }

        result.node = sites().filter { $0.proxy == nil && fm.fileExists(atPath: $0.path + "/.nvmrc") }.map(\.name)
        if !dryRun { try apply() }
        return result
    }

    /// Quits Herd and waits up to 10 seconds. Herd stops its own nginx, dnsmasq and php-fpm.
    static func quitHerd() throws {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "de.beyondco.herd")
        for app in apps { app.terminate() }
        for _ in 0..<100 where apps.contains(where: { kill($0.processIdentifier, 0) == 0 }) { usleep(100_000) }
        if apps.contains(where: { kill($0.processIdentifier, 0) == 0 }) { throw CorralError("Herd did not quit. Quit it from its menu, then try again.") }
    }

    /// Herd's login item. Without it, Herd does not start at login and take .test back.
    /// ponytail: only the classic login item that System Events lists. A Herd that uses SMAppService needs System Settings.
    static var herdLoginItem: Bool {
        (try? sh("/usr/bin/osascript", ["-e", "tell application \"System Events\" to get the name of every login item"]))?
            .components(separatedBy: ", ").contains { $0.trimmingCharacters(in: .whitespacesAndNewlines) == "Herd" } ?? false
    }

    static func setHerdLoginItem(_ on: Bool) throws {
        let script = on ? "make login item at end with properties {path:\"/Applications/Herd.app\", hidden:false}" : "delete login item \"Herd\""
        try sh("/usr/bin/osascript", ["-e", "tell application \"System Events\" to \(script)"])
    }

    /// The last step of a move from Herd: serve .test, start the services, then check every site.
    func finishHerdMove(progress: @Sendable (_ done: Int, _ total: Int) -> Void = { _, _ in }) throws -> [(site: String, problem: String)] {
        if Self.herdIsRunning { try Self.quitHerd() }
        try start()
        if !ownsTest { try config.tld == Self.sharedTLD ? install() : takeover() }
        return checkSites(progress: progress)
    }

    /// Requests each PHP site through nginx and names the likely cause of an error. Herd and Corral share the
    /// same databases, so most failures are a database or a `composer install` that Herd's copy had and this one lacks.
    /// Requests run in parallel, at most one for each FPM worker, because a request that waits in the pool queue can time out.
    func checkSites(progress: @Sendable (_ done: Int, _ total: Int) -> Void = { _, _ in }) -> [(site: String, problem: String)] {
        let installed = phpVersions()
        let list = sites().filter { $0.proxy == nil }
        let width = (config.fpm.values.map(\.maxChildren) + [FpmPool().maxChildren]).min()!
        let state = OSAllocatedUnfairLock(initialState: (next: 0, done: 0, results: [Int: (status: Int, text: String)]()))
        DispatchQueue.concurrentPerform(iterations: max(1, min(width, list.count))) { _ in
            while let i = state.withLock({ s -> Int? in
                guard s.next < list.count else { return nil }
                defer { s.next += 1 }
                return s.next
            }) {
                let result = request(list[i], log: nil)
                state.withLock { s in
                    s.results[i] = result
                    s.done += 1
                    progress(s.done, list.count)
                }
            }
        }
        let results = state.withLock { $0.results }
        return list.indices.compactMap { i in
            var (status, text) = results[i]!
            // A slow site can pass the time limit while other requests load PHP. Alone, with more time, it often answers.
            if status == 0 { (status, text) = request(list[i], log: nil, timeout: 60) }
            // A PHP error page without a cause often has the cause in the FPM log. Parallel requests mix
            // their lines in that log, so request the site again alone to read only its own lines.
            if Self.diagnose(status: status, text) == "HTTP \(status)" {
                (status, text) = request(list[i], log: php(for: list[i], installed).map { "\(logs)/php\($0)-fpm.log" })
            }
            return Self.diagnose(status: status, text).map { (list[i].name, $0) }
        }
    }

    /// True when nothing answers on port 80 of the loopback address, so pf does not send the browser's requests to nginx. VPN and Docker
    /// apps can load pf rules with `set skip on lo0`, which turns off Corral's redirect. curl exit 7 is a refused
    /// connection. A firewall that drops the packets gives a timeout instead, so it does not count.
    func redirectIsOff() -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        p.arguments = ["-s", "-o", "/dev/null", "--connect-timeout", "3", "http://\(config.loopback)/"]
        (p.standardOutput, p.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice)
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 7
    }

    /// One request to a site: the HTTP status (0 for no response) and the page, plus the new lines of `log`.
    /// It goes to the address that the browser uses, so the check also covers the pf redirect. Some pf rules
    /// (for example from Herd) drop direct connections to nginx's own ports.
    private func request(_ site: Site, log: String?, timeout: Int = 20) -> (status: Int, text: String) {
        let port = isSecured(site) ? 443 : 80, host = host(site)
        let logStart = log.flatMap { try? FileManager.default.attributesOfItem(atPath: $0)[.size] as? UInt64 } ?? 0
        let body = FileManager.default.temporaryDirectory.appendingPathComponent("corral-check-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: body) }
        let status = (try? sh("/usr/bin/curl", ["-sk", "--max-time", "\(timeout)", "-o", body, "-w", "%{http_code}",
                                                "--connect-to", "\(host):\(port):\(config.loopback):\(port)", url(site).absoluteString])) ?? "000"
        var text = (try? String(contentsOfFile: body, encoding: .utf8)) ?? ""
        if let log, let h = FileHandle(forReadingAtPath: log) {
            try? h.seek(toOffset: logStart)
            text += String(decoding: h.readDataToEndOfFile(), as: UTF8.self)
        }
        return (Int(status) ?? 0, text)
    }

    static func diagnose(status: Int, _ text: String) -> String? {
        let causes: [(String, String)] = [
            ("vendor/autoload.php", "missing Composer packages: run composer install"),
            ("[1049]", "missing database"),
            ("Unknown database", "missing database"),
            ("[1045]", "wrong database user or password"),
            ("Access denied for user", "wrong database user or password"),
            ("[2002]", "the database server does not run"),
            ("Error establishing a database connection", "WordPress cannot connect to its database"),
            ("could not find driver", "a PHP database extension is missing"),
            ("No Corral site here", "nginx has no site for this name"),
        ]
        if let cause = causes.first(where: { text.contains($0.0) }) { return cause.1 }
        if status == 0 { return "no response in 60 seconds" }
        return status >= 500 ? "HTTP \(status)" : nil
    }

    // MARK: Insights

    /// Log files for the Insights window: the site's Laravel and WordPress logs, then Corral's own.
    func logFiles(_ site: Site?) -> [String] {
        let fm = FileManager.default
        func logsIn(_ dir: String) -> [String] {
            ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".log") }.sorted(by: >).map { "\(dir)/\($0)" }
        }
        var out: [String] = []
        if let site, site.proxy == nil {
            out += logsIn(site.path + "/storage/logs")
            out += [site.docroot + "/wp-content/debug.log"].filter { fm.fileExists(atPath: $0) }
        }
        return out + logsIn(logs).reversed()
    }

    /// Browsers that script the URL of their front tab. Firefox has no scripting support.
    static let browsers: [(id: String, tab: String)] = [
        ("com.apple.Safari", "current tab"), ("com.google.Chrome", "active tab"), ("com.brave.Browser", "active tab"),
        ("com.microsoft.edgemac", "active tab"), ("company.thebrowser.Browser", "active tab"), ("company.thebrowser.dia", "active tab"), ("com.vivaldi.Vivaldi", "active tab")]

    /// The host name in the front tab of a browser. nil when the browser is not running, has no window,
    /// or the user said no to the Automation prompt.
    static func browserHost(_ bundle: String) -> String? {
        guard let tab = browsers.first(where: { $0.id == bundle })?.tab,
              !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty,
              let url = try? sh("/usr/bin/osascript", ["-e", "tell application id \"\(bundle)\" to get URL of \(tab) of front window"])
        else { return nil }
        return URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased()
    }

    /// The end of a file, at most `bytes` long, from the start of a line.
    static func tail(_ path: String, bytes: UInt64 = 256 * 1024) -> String {
        guard let h = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > bytes ? size - bytes : 0)
        let text = String(decoding: h.readDataToEndOfFile(), as: UTF8.self)
        return size > bytes ? String(text.drop { $0 != "\n" }.dropFirst()) : text
    }

    struct Dump: Identifiable, Sendable {
        let id = UUID()
        let time: Date
        let text: String     // CliDumper output with SGR color codes, see dumpDecoder
        let source: String   // file:line of the dump() call
        let request: String  // "GET /path", or the command line
    }

    /// Turns one VarDumper payload (base64 of serialize([$data, $context])) into text.
    /// Swift cannot read PHP's serialized objects, so PHP does it with the site's own symfony/var-dumper.
    /// The script loads only VarDumper classes, not the project's autoloader.
    static let dumpDecoder = #"""
    <?php
    error_reporting(E_ALL & ~E_DEPRECATED & ~E_USER_DEPRECATED); // old var-dumper versions warn on new PHP and break the JSON
    $raw = base64_decode(stream_get_contents(STDIN));
    [, $context] = unserialize($raw, ['allowed_classes' => false]);
    $file = $context['source']['file'] ?? '';
    for ($dir = dirname($file); strlen($dir) > 1 && !is_dir("$dir/vendor/symfony/var-dumper"); $dir = dirname($dir));
    $base = is_dir("$dir/vendor/symfony/var-dumper") ? "$dir/vendor/symfony/var-dumper/" : ($argv[1] ?? '');
    spl_autoload_register(function ($class) use ($base) {
        $prefix = 'Symfony\\Component\\VarDumper\\';
        if (str_starts_with($class, $prefix) && is_file($f = $base . strtr(substr($class, strlen($prefix)), '\\', '/') . '.php')) require $f;
    });
    if (!class_exists(Symfony\Component\VarDumper\Cloner\Data::class)) { fwrite(STDERR, "symfony/var-dumper not found for $file"); exit(1); }
    [$data] = unserialize($raw, ['allowed_classes' => [Symfony\Component\VarDumper\Cloner\Data::class, Symfony\Component\VarDumper\Cloner\Stub::class]]);
    $dumper = new Symfony\Component\VarDumper\Dumper\CliDumper(null, null, 0);
    $dumper->setColors(true);
    $dumper->setDisplayOptions(['fileLinkFormat' => false]); // no source links: they add a "^" to the text
    // One SGR code per token type. Dump.styled maps the codes to colors.
    $dumper->setStyles(['default' => '39', 'public' => '39', 'protected' => '39', 'private' => '39', 'num' => '31', 'const' => '32',
        'str' => '33', 'note' => '34', 'ref' => '35', 'meta' => '36', 'key' => '37', 'index' => '90']);
    $request = $context['request'] ?? null;
    echo json_encode([
        'text' => $dumper->dump($data, true),
        'source' => $file === '' ? '' : $file . ':' . ($context['source']['line'] ?? ''),
        'request' => $request ? trim(($request['method'] ?? '') . ' ' . ($request['uri'] ?? '')) : ($context['cli']['command_line'] ?? ''),
        'time' => $context['timestamp'] ?? microtime(true),
    ], JSON_INVALID_UTF8_SUBSTITUTE);
    """#

    func decodeDump(_ payload: String) throws -> Dump {
        let installed = phpVersions()
        guard let v = globalPHP(installed), let fpm = installed[v] else { throw CorralError("No PHP to read the dump.") }
        try mkdirs(conf)
        let script = conf + "/dump-decoder.php", input = run + "/dump-\(UUID().uuidString)"
        try Self.dumpDecoder.write(toFile: script, atomically: true, encoding: .utf8)
        try mkdirs(run)
        try payload.write(toFile: input, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: input) }
        // A dump() call outside a site still needs VarDumper: use the first site that has it.
        let fallback = sites().map { $0.path + "/vendor/symfony/var-dumper/" }.first { FileManager.default.fileExists(atPath: $0) } ?? ""
        let out = try Self.sh("/bin/sh", ["-c", "exec \"$0\" \"$1\" \"$2\" < \"$3\"", cliPath(fpm), script, fallback, input])
        guard let json = (try? JSONSerialization.jsonObject(with: Data(out.utf8))) as? [String: Any] else {
            throw CorralError("Could not read a dump: \(out.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))")
        }
        return Dump(time: Date(timeIntervalSince1970: json["time"] as? Double ?? Date().timeIntervalSince1970),
                    text: json["text"] as? String ?? "", source: json["source"] as? String ?? "", request: json["request"] as? String ?? "")
    }

    static let pathComment = "# Added by Corral: its bin folder comes first, so php runs Corral's PHP."

    /// The ~/.zshrc line that puts bin/ first in PATH.
    var pathLine: String {
        let home = NSHomeDirectory()
        return "export PATH=\"\(binDir.hasPrefix(home + "/") ? "$HOME" + binDir.dropFirst(home.count) : binDir):$PATH\""
    }

    /// The lines of a shell profile without Corral's PATH lines and without trailing blank lines.
    /// A Corral line adds only bin/, before or after $PATH. A line that also adds other folders stays.
    func withoutPathLines(_ profile: String) -> [String] {
        let home = NSHomeDirectory()
        let forms = [binDir] + (binDir.hasPrefix(home + "/") ? ["$HOME" + binDir.dropFirst(home.count), "${HOME}" + binDir.dropFirst(home.count)] : [])
        func isCorral(_ line: String) -> Bool {
            var code = String(line.prefix { $0 != "#" })
            for form in forms { code = code.replacingOccurrences(of: form, with: "BIN") }
            code = code.filter { !" \t\"'".contains($0) }.replacingOccurrences(of: "${PATH}", with: "$PATH")
            return ["exportPATH=BIN:$PATH", "exportPATH=$PATH:BIN", "PATH=BIN:$PATH", "PATH=$PATH:BIN"].contains(code)
        }
        var lines = profile.components(separatedBy: "\n").filter { $0 != Self.pathComment && !isCorral($0) }
        while lines.last?.trimmingCharacters(in: .whitespaces) == "" { lines.removeLast() }
        return lines
    }

    /// Puts pathLine last in ~/.zshrc, after the PATH lines of Herd and Homebrew, so Corral's php wins.
    /// Older Corral lines go first. Keeps the first original as .zshrc.corral.bak. Returns true when the file changed.
    @discardableResult
    func addToPath(_ zshrc: String = NSHomeDirectory() + "/.zshrc") throws -> Bool {
        let text = (try? String(contentsOfFile: zshrc, encoding: .utf8)) ?? ""
        let kept = withoutPathLines(text)
        let new = (kept + (kept.isEmpty ? [] : [""]) + [Self.pathComment, pathLine]).joined(separator: "\n") + "\n"
        return try writeProfile(zshrc, from: text, to: new)
    }

    /// Takes Corral's PATH lines out of ~/.zshrc again, for `corral uninstall`.
    @discardableResult
    func removeFromPath(_ zshrc: String = NSHomeDirectory() + "/.zshrc") throws -> Bool {
        guard let text = try? String(contentsOfFile: zshrc, encoding: .utf8) else { return false }
        let kept = withoutPathLines(text)
        return try writeProfile(zshrc, from: text, to: kept.isEmpty ? "" : kept.joined(separator: "\n") + "\n")
    }

    private func writeProfile(_ path: String, from old: String, to new: String) throws -> Bool {
        guard new != old else { return false }
        let backup = path + ".corral.bak"
        if !old.isEmpty && !FileManager.default.fileExists(atPath: backup) { try old.write(toFile: backup, atomically: true, encoding: .utf8) }
        try new.write(toFile: path, atomically: true, encoding: .utf8)
        return true
    }

    /// Points a site's mail at Corral, and returns what changed. The SMTP user name is the site name, so the inbox
    /// shows which site sent a message. Laravel: the MAIL_ values in .env, with the first original kept as
    /// .env.corral.bak, like Herd's .env.herd-services.bak. WordPress: a must-use plugin, so wp_mail() uses Corral.
    @discardableResult
    func useCorralMail(_ site: Site) throws -> String {
        if !FileManager.default.fileExists(atPath: site.path + "/artisan"), let content = Self.wordPressContent(site.path) {
            let dir = content + "/mu-plugins"
            try mkdirs(dir)
            try Self.wordPressMailPlugin(inbox: site.name).write(toFile: dir + "/corral-mail.php", atomically: true, encoding: .utf8)
            return dir + "/corral-mail.php"
        }
        let env = site.path + "/.env", backup = env + ".corral.bak"
        guard var text = try? String(contentsOfFile: env, encoding: .utf8) else { throw CorralError("\(site.name) has no .env file.") }
        if !FileManager.default.fileExists(atPath: backup) { try text.write(toFile: backup, atomically: true, encoding: .utf8) }
        var values = ["MAIL_MAILER": "smtp", "MAIL_HOST": "127.0.0.1", "MAIL_PORT": "2525", "MAIL_USERNAME": site.name]
        for key in ["MAIL_ENCRYPTION", "MAIL_SCHEME", "MAIL_PASSWORD"] where Self.iniValue(text, key) != nil { values[key] = "null" }
        for (key, value) in values.sorted(by: { $0.key < $1.key }) { text = Self.setEnv(text, key, value) }
        try text.write(toFile: env, atomically: true, encoding: .utf8)
        return env
    }

    /// wp-content of a WordPress site: in the folder (classic layout) or in web/app (Bedrock).
    static func wordPressContent(_ path: String) -> String? {
        let fm = FileManager.default
        if fm.fileExists(atPath: path + "/wp-content") { return path + "/wp-content" }
        if fm.fileExists(atPath: path + "/web/app"), fm.fileExists(atPath: path + "/web/wp-config.php") { return path + "/web/app" }
        return nil
    }

    /// Sends every wp_mail() to Corral's mail server. The last phpmailer_init hook wins over SMTP plugins.
    /// Delete the file to send mail as before.
    static func wordPressMailPlugin(inbox: String) -> String {
        """
        <?php
        /**
         * Plugin Name: Corral Mail
         * Description: Sends wp_mail() to Corral on 127.0.0.1:2525. Delete this file to send mail as before.
         */
        add_action('phpmailer_init', function ($mailer) {
            $mailer->isSMTP();
            $mailer->Host = '127.0.0.1';
            $mailer->Port = 2525;
            $mailer->SMTPAuth = true; // the user name is the inbox in Corral
            $mailer->Username = '\(inbox.replacingOccurrences(of: "'", with: ""))';
            $mailer->Password = 'corral';
            $mailer->SMTPSecure = '';
            $mailer->SMTPAutoTLS = false;
        }, PHP_INT_MAX);

        """
    }

    /// Like setIni, for KEY=value lines. A new key goes after the last MAIL_ line, or at the end.
    static func setEnv(_ env: String, _ key: String, _ value: String) -> String {
        var lines = env.components(separatedBy: "\n")
        if let i = lines.lastIndex(where: { $0.hasPrefix(key + "=") }) { lines[i] = "\(key)=\(value)"; return lines.joined(separator: "\n") }
        let at = lines.lastIndex { $0.hasPrefix("MAIL_") }.map { $0 + 1 } ?? (lines.last == "" ? lines.count - 1 : lines.count)
        lines.insert("\(key)=\(value)", at: at)
        return lines.joined(separator: "\n")
    }

    /// The KEY=value lines of a .env file, in order. Quotes around a value go. A later line wins, like in phpdotenv.
    static func envValues(_ env: String) -> [(key: String, value: String)] {
        env.components(separatedBy: "\n").compactMap { line in
            guard let eq = line.firstIndex(of: "=") else { return nil }
            let key = String(line[..<eq])
            guard key.range(of: "^[A-Za-z_][A-Za-z0-9_]*$", options: .regularExpression) != nil else { return nil }
            var value = String(line[line.index(after: eq)...])
            if value.first == "\"" { // double quotes: \" and \\ are escapes
                var out = "", escaped = false
                for c in value.dropFirst() {
                    if escaped { out.append(c); escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { break } else { out.append(c) }
                }
                return (key, out)
            } else if value.first == "'", let end = value.dropFirst().firstIndex(of: "'") {
                value = String(value[value.index(after: value.startIndex)..<end])
            } else if let hash = value.range(of: " #") {
                value = String(value[..<hash.lowerBound]) // a comment after an unquoted value
            }
            return (key, value.trimmingCharacters(in: .whitespaces))
        }
    }

    static func unsetEnv(_ env: String, _ key: String) -> String {
        env.components(separatedBy: "\n").filter { !$0.hasPrefix(key + "=") }.joined(separator: "\n")
    }

    /// A value for a .env line. Spaces, # and quotes need double quotes, or phpdotenv cuts the value.
    static func envQuote(_ value: String) -> String {
        guard value.contains(where: { " #\"'\\$".contains($0) }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    // MARK: Helpers

    func mkdirs(_ path: String) throws {
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    func readPid(_ file: String) -> pid_t? {
        (try? String(contentsOfFile: file, encoding: .utf8)).flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    func alive(_ pidFile: String) -> Bool { readPid(pidFile).map { kill($0, 0) == 0 } ?? false }

    @discardableResult
    func sh(_ exe: String, _ args: [String]) throws -> String { try Self.sh(exe, args) }

    /// Output goes to a temp file, not a pipe: daemonizing children keep inherited fds open.
    @discardableResult
    static func sh(_ exe: String, _ args: [String]) throws -> String {
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("corral-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: outURL) }
        let handle = try FileHandle(forWritingTo: outURL)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.standardOutput = handle
        p.standardError = handle
        p.standardInput = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        try handle.close()
        let out = (try? String(contentsOf: outURL, encoding: .utf8)) ?? ""
        guard p.terminationStatus == 0 else {
            throw CorralError("\((exe as NSString).lastPathComponent) failed: \(out.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return out
    }
}
