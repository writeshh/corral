import Foundation
import SwiftUI
import Testing
@testable import Corral

@Test func sitesConfigAndCertificates() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let fm = FileManager.default
    try fm.createDirectory(atPath: tmp + "/parked/Blog/public", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: tmp + "/parked/API Docs", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: tmp + "/parked/.hidden", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: tmp + "/elsewhere", withIntermediateDirectories: true)

    let c = Corral(home: tmp + "/home")
    c.config.tld = "internal"
    c.config.aliases = ["test"]
    c.config.parked = [tmp + "/parked"]
    c.config.links = ["shop": tmp + "/elsewhere", "blog": tmp + "/elsewhere"] // link overrides parked "blog"
    c.config.secured = ["shop"]
    c.config.isolated = ["shop": "8.4"]

    let sites = c.sites()
    #expect(sites.map(\.name) == ["api-docs", "blog", "shop"])
    #expect(Corral.slug("crm.pigment") == "crm.pigment") // same host as Herd and Valet
    #expect(Corral.slug(".hidden.") == "hidden")
    #expect(sites.first { $0.name == "blog" }?.path == tmp + "/elsewhere")

    // PHP resolution: isolated version wins only if installed; otherwise the newest is global.
    let installed = ["8.3": "/x", "8.4": "/y", "8.10": "/z"]
    #expect(c.globalPHP(installed) == "8.10")
    let shop = sites.first { $0.name == "shop" }!
    #expect(c.php(for: shop, installed) == "8.4")
    #expect(c.php(for: shop, ["8.3": "/x"]) == "8.3")

    let parkedOnly = Corral(home: tmp + "/home2")
    parkedOnly.config.parked = [tmp + "/parked"]
    let blog = parkedOnly.sites().first { $0.name == "blog" }!
    #expect(blog.docroot == tmp + "/parked/Blog/public")

    let conf = c.nginxConf(sites: sites, installed: installed)
    #expect(conf.contains("server_name shop.internal *.shop.internal shop.test *.shop.test;"))
    #expect(conf.contains("listen 127.0.0.1:8543 ssl;"))
    #expect(conf.contains("return 301 https://$host$request_uri;"))
    #expect(conf.contains("port_in_redirect off;"))
    #expect(conf.contains("php8.4.sock"))
    #expect(conf.contains("root \"\(tmp)/parked/API Docs\";"))
    #expect(conf.components(separatedBy: "listen 127.0.0.1:8543").count == 2) // only shop is secured

    // CA + leaf cert chain verifies, with the wildcard SAN.
    #expect(try c.ensureCA() == true)
    #expect(try c.ensureCA() == false)
    try c.makeCert(["shop.internal", "shop.test"])
    let verify = try c.sh("/usr/bin/openssl", ["verify", "-CAfile", c.caPem, c.certs + "/shop.internal.crt"])
    #expect(verify.contains("OK"))
    let text = try c.sh("/usr/bin/openssl", ["x509", "-noout", "-text", "-in", c.certs + "/shop.internal.crt"])
    #expect(text.contains("DNS:*.shop.internal"))
    #expect(text.contains("DNS:shop.test") && text.contains("DNS:*.shop.test"))

    #expect(try c.installScript().contains("port 53535"))
}

@Test func driversAndOverrides() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let fm = FileManager.default
    for dir in ["wp", "craft/web", "custom/dist", "broken"] { try fm.createDirectory(atPath: "\(tmp)/\(dir)", withIntermediateDirectories: true) }
    fm.createFile(atPath: tmp + "/wp/wp-load.php", contents: nil)
    fm.createFile(atPath: tmp + "/custom/.corral.json", contents: Data(#"{"root": "dist", "nginx": "add_header X-Test yes;"}"#.utf8))
    fm.createFile(atPath: tmp + "/broken/.corral.json", contents: Data("{oops".utf8))

    let wp = Site(name: "wp", path: tmp + "/wp")
    let craft = Site(name: "craft", path: tmp + "/craft")
    let custom = Site(name: "custom", path: tmp + "/custom")
    #expect(wp.isWordPress && !craft.isWordPress)
    #expect(craft.docroot == tmp + "/craft/web")
    #expect(custom.docroot == tmp + "/custom/dist")
    #expect(Site(name: "broken", path: tmp + "/broken").overridesError != nil)

    let c = Corral(home: tmp + "/home")
    let conf = c.nginxConf(sites: [wp, custom], installed: ["8.4": "/x"])
    #expect(conf.components(separatedBy: "rewrite ^(/[^/]+)?(/wp-.*) $2 last;").count == 2) // only the WordPress site
    #expect(conf.contains("add_header X-Test yes;"))

    c.config.parked = [tmp]
    #expect(throws: CorralError.self) { try c.writeConfigs() }
}

@Test func proxiesAndConfigLoading() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)

    // A config.json from an older version (no "proxies" key) keeps its settings.
    try Data(#"{"tld": "test", "parked": ["/x"], "links": {}, "secured": [], "isolated": {}}"#.utf8)
        .write(to: URL(fileURLWithPath: tmp + "/config.json"))
    let c = Corral(home: tmp)
    #expect(c.loadError == nil && c.config.tld == "test" && c.config.parked == ["/x"] && c.config.proxies.isEmpty)

    c.config.proxies = ["shop": "https://shop.localhost:1355", "api": "http://127.0.0.1:3000"]
    let sites = c.sites()
    let conf = c.nginxConf(sites: sites, installed: [:])
    #expect(conf.contains("upstream corral-shop { server 127.0.0.1:1355 max_fails=0; server [::1]:1355 max_fails=0 backup; }"))
    #expect(conf.contains("proxy_pass https://corral-shop;"))
    #expect(conf.contains("proxy_set_header Host \"shop.localhost:1355\";"))
    #expect(conf.contains("proxy_ssl_name shop.localhost;"))
    #expect(conf.contains("proxy_pass http://corral-api;")) // a dev server on 127.0.0.1 or only on ::1
    #expect(conf.contains("map $http_upgrade $connection_upgrade"))
    #expect(conf.contains("proxy_set_header Origin $corral_origin;")) // Next.js hot reload on a .test name
    #expect(!conf.contains("fastcgi_pass")) // proxies never touch PHP

    // The app keeps one Corral. It reads config.json again after the CLI changes it, and keeps it when nothing changed.
    try c.save()
    let app = Corral(home: tmp), cli = Corral(home: tmp)
    cli.config.queries = true
    try cli.save()
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: tmp + "/config.json")
    app.config.tld = "unsaved"
    app.reloadIfChanged()
    #expect(app.config.queries && app.config.tld == "test" && app.config.proxies.count == 2)
    app.config.tld = "unsaved"
    app.reloadIfChanged() // no change on disk: the copy in memory stays
    #expect(app.config.tld == "unsaved")

    // A broken config.json is never overwritten.
    try Data("{broken".utf8).write(to: URL(fileURLWithPath: tmp + "/config.json"))
    let broken = Corral(home: tmp)
    #expect(broken.loadError != nil)
    #expect(throws: CorralError.self) { try broken.save() }
    #expect(try String(contentsOfFile: tmp + "/config.json", encoding: .utf8) == "{broken")
}

@Test func managedPhpAndShims() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let c = Corral(home: tmp)
    try c.mkdirs(c.phpDir + "/8.4")
    for bin in ["php", "php-fpm"] {
        FileManager.default.createFile(atPath: "\(c.phpDir)/8.4/\(bin)", contents: Data("#!/bin/sh\n".utf8))
        chmod("\(c.phpDir)/8.4/\(bin)", 0o755)
    }
    let installed = c.phpVersions()
    let fpm = try #require(installed["8.4"])
    #expect(Set(installed.keys) == ["8.4"]) // Homebrew PHP on this Mac does not count
    #expect(c.cliPath(fpm) == c.phpDir + "/8.4/php")
    #expect(c.iniArgs(fpm) == ["-c", c.phpDir + "/8.4/php.ini"])
    // Shared extensions of the build load everywhere, xdebug.so only in the debug pool.
    for so in ["mongodb.so", "imagick.so", "xdebug.so"] { FileManager.default.createFile(atPath: c.phpDir + "/8.4/" + so, contents: Data()) }
    #expect(c.iniArgs(fpm) == ["-c", c.phpDir + "/8.4/php.ini", "-d", "extension=\(c.phpDir)/8.4/imagick.so", "-d", "extension=\(c.phpDir)/8.4/mongodb.so"])
    for so in ["mongodb.so", "imagick.so", "xdebug.so"] { try? FileManager.default.removeItem(atPath: c.phpDir + "/8.4/" + so) }
    try "8.4.27\n".write(toFile: c.phpDir + "/8.4/VERSION", atomically: true, encoding: .utf8)
    #expect(c.phpFullVersion("8.4") == "8.4.27")

    c.config.php = "8.4"
    try c.writeShims(["8.4": fpm])
    let shim = try String(contentsOfFile: c.binDir + "/php", encoding: .utf8)
    // The -d MySQL socket arguments in between depend on this machine's /tmp.
    #expect(shim.hasPrefix("#!/bin/sh\nexec \"\(c.phpDir)/8.4/php\" \"-c\" \"\(c.phpDir)/8.4/php.ini\" "))
    #expect(shim.hasSuffix(" \"$@\"\n"))
    #expect(FileManager.default.isExecutableFile(atPath: c.binDir + "/php84"))

    // Composer, WP-CLI, and the Laravel installer run on the global PHP. An updated copy in tools/ wins over the bundled one.
    let phars = tmp + "/phar"
    try c.mkdirs(phars)
    try c.writeShims(["8.4": fpm], pharDir: phars)
    let wp = try String(contentsOfFile: c.binDir + "/wp", encoding: .utf8)
    #expect(wp.hasPrefix("#!/bin/sh\np=\"\(c.toolsDir)/wp-cli.phar\"\n[ -f \"$p\" ] || p=\"\(phars)/wp-cli.phar\"\n"))
    #expect(wp.contains("Run: corral tools:update wp") && wp.contains("\"-d\" \"error_reporting=8191\" \"$p\" \"$@\"\n"))
    #expect(wp.contains("exec \"\(c.phpDir)/8.4/php\" "))
    for name in ["composer", "wp", "laravel", "cpx"] { #expect(FileManager.default.isExecutableFile(atPath: c.binDir + "/" + name)) }
    // Without the phar, the shim says what to run.
    let missing = try Process.run(URL(fileURLWithPath: c.binDir + "/laravel"), arguments: [])
    missing.waitUntilExit()
    #expect(missing.terminationStatus == 1)
    // No bundled phars: the shims look only in tools/.
    try c.writeShims(["8.4": fpm], pharDir: nil)
    #expect(!(try String(contentsOfFile: c.binDir + "/wp", encoding: .utf8)).contains(phars))
    // Query recording: the shims add the ini folder to PHP_INI_SCAN_DIR, so child processes record too.
    #expect(!(try String(contentsOfFile: c.binDir + "/php", encoding: .utf8)).contains("PHP_INI_SCAN_DIR"))
    c.config.queries = true
    try c.writeShims(["8.4": fpm], pharDir: nil)
    for name in ["php", "php84", "wp"] {
        #expect(try String(contentsOfFile: c.binDir + "/" + name, encoding: .utf8).hasPrefix("#!/bin/sh\nexport PHP_INI_SCAN_DIR=\"${PHP_INI_SCAN_DIR}:\(c.cliIni)\"\n"))
    }
    #expect(try String(contentsOfFile: c.cliIni + "/corral-queries.ini", encoding: .utf8) == "auto_prepend_file = \"\(c.queriesScript)\"\n")
    c.config.queries = false
    try c.writeShims(["8.4": fpm], pharDir: nil)
    #expect(!FileManager.default.fileExists(atPath: c.cliIni))
}

@Test func toolReleasesAndInstall() throws {
    // Composer: the newest stable version and the checksum file of its phar.
    let composer = try Corral.composerRelease(#"{"stable": [{"path": "/download/2.11.1/composer.phar", "version": "2.11.1"}, {"path": "/download/2.9.0/composer.phar", "version": "2.9.0"}]}"#) {
        #expect($0 == "https://getcomposer.org/download/2.11.1/composer.phar.sha256sum")
        return "ab"
    }
    #expect(composer == Corral.ToolRelease(version: "2.11.1", url: "https://getcomposer.org/download/2.11.1/composer.phar", sha256: "ab"))
    let wp = try Corral.wpRelease(#"{"tag_name": "v2.12.0"}"#) { _ in "cd" }
    #expect(wp.url == "https://github.com/wp-cli/wp-cli/releases/download/v2.12.0/wp-cli-2.12.0.phar" && wp.version == "2.12.0")
    #expect(throws: CorralError.self) { try Corral.wpRelease(#"{"tag_name": "nightly"}"#) { _ in "" } }
    let laravel = try Corral.laravelRelease(#"{"laravel": {"version": "5.32.0", "file": "laravel.phar", "sha256": "ef"}}"#, base: "https://x/tools")
    #expect(laravel == Corral.ToolRelease(version: "5.32.0", url: "https://x/tools/laravel.phar", sha256: "ef"))
    #expect(throws: CorralError.self) { try Corral.laravelRelease(#"{"laravel": {"version": "1", "file": "../evil", "sha256": "ef"}}"#, base: "https://x") }
    // CPX: 2.2.0 came out without a phar. The newest release with one wins.
    let cpx = try Corral.cpxRelease(#"[{"tag_name": "v2.2.0", "assets": []}, {"tag_name": "v2.1.1", "prerelease": true, "assets": [{"name": "cpx", "digest": "sha256:00"}]}, {"tag_name": "v2.1.0", "assets": [{"name": "cpx", "digest": "sha256:76"}]}]"#)
    #expect(cpx == Corral.ToolRelease(version: "2.1.0", url: "https://github.com/laravel/cpx/releases/download/v2.1.0/cpx", sha256: "76"))
    #expect(throws: CorralError.self) { try Corral.cpxRelease(#"{"message": "API rate limit exceeded"}"#) }

    // Install: the checksum must match. The tool then reports the new version and counts as an updated copy.
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    try FileManager.default.createDirectory(atPath: tmp + "/src", withIntermediateDirectories: true)
    try "phar bytes".write(toFile: tmp + "/src/laravel.phar", atomically: true, encoding: .utf8)
    let sha = try Corral.sh("/usr/bin/shasum", ["-a", "256", tmp + "/src/laravel.phar"]).split(separator: " ").first.map(String.init) ?? ""
    let c = Corral(home: tmp + "/home")
    let tool = try #require(Corral.tools.first { $0.name == "laravel" })
    #expect(c.installedTool(tool) == nil || c.installedTool(tool)?.updated == false) // bundled copy, if any
    #expect(throws: CorralError.self) { try c.installTool(tool, .init(version: "9.9.9", url: "file://" + tmp + "/src/laravel.phar", sha256: "00")) }
    #expect(!FileManager.default.fileExists(atPath: c.toolsDir + "/laravel.phar"))
    #expect(!FileManager.default.fileExists(atPath: c.toolsDir + "/laravel.phar.download"))
    try c.installTool(tool, .init(version: "9.9.9", url: "file://" + tmp + "/src/laravel.phar", sha256: sha))
    #expect(try String(contentsOfFile: c.toolsDir + "/laravel.phar", encoding: .utf8) == "phar bytes")
    #expect(c.installedTool(tool)?.version == "9.9.9" && c.installedTool(tool)?.updated == true)
    let composerTool = try #require(Corral.tools.first { $0.name == "composer" })
    try c.installTool(composerTool, .init(version: "2.0.0", url: "file://" + tmp + "/src/laravel.phar", sha256: sha))
    #expect(Corral.toolVersions(in: c.toolsDir) == ["laravel": "9.9.9", "composer": "2.0.0"]) // one versions.json for all tools
}

@Test func mysqlSocketDetection() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let fm = FileManager.default
    try fm.createDirectory(atPath: tmp, withIntermediateDirectories: true)
    #expect(Corral.mysqlSocket(in: tmp) == nil) // no MySQL
    for f in ["mysqlx.sock", "mysql-3307.sock", "mysql_3306.sock"] { fm.createFile(atPath: "\(tmp)/\(f)", contents: nil) }
    #expect(Corral.mysqlSocket(in: tmp) == tmp + "/mysql_3306.sock") // 3306 wins, X protocol ignored
    fm.createFile(atPath: tmp + "/mysql.sock", contents: nil)
    #expect(Corral.mysqlSocket(in: tmp) == nil) // PHP's default already works
}

@Test func sharingTestWithHerd() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
    try "nameserver 127.0.0.1".write(toFile: tmp + "/herd", atomically: true, encoding: .utf8)
    try "nameserver 127.0.0.1\nport 53535\n".write(toFile: tmp + "/corral", atomically: true, encoding: .utf8)
    #expect(!Corral.resolverIsCorral(tmp + "/herd"))   // Herd's file does not count as installed
    #expect(Corral.resolverIsCorral(tmp + "/corral"))
    #expect(!Corral.resolverIsCorral(tmp + "/missing"))

    let c = Corral(home: tmp + "/home")
    #expect(c.tlds == ["test"])
    c.config.tld = "internal"
    c.config.aliases = ["test"]
    #expect(c.tlds == ["internal", "test"])
    let take = c.takeoverScript(), back = c.handbackScript()
    #expect(take.contains("cp -p /etc/resolver/test \"\(Corral.resolverBackup)\""))   // keeps Herd's file
    #expect(back.contains("mv \"\(Corral.resolverBackup)\" /etc/resolver/test"))   // and restores it
    #expect(c.uninstallScript().hasPrefix(back))                                // uninstall hands .test back
    #expect(!c.uninstallScript().contains("rm -f /Library/LaunchDaemons/dev.corral.network.plist /etc/resolver"))

    c.config.tld = "test"
    #expect(c.tlds == ["test"])                                 // no duplicate
}

@Test func importFromHerd() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let fm = FileManager.default
    let herd = tmp + "/Herd", valet = herd + "/config/valet"
    for d in ["projects/shop/public", "projects/rfsu", "other/blog", "\(valet)/Sites", "\(valet)/Certificates"] {
        try fm.createDirectory(atPath: d.hasPrefix("/") ? d : "\(tmp)/\(d)", withIntermediateDirectories: true)
    }
    let config = ["tld": "test", "paths": ["\(valet)/Sites", "\(tmp)/projects/", "\(tmp)/missing"]] as [String: Any]
    try JSONSerialization.data(withJSONObject: config).write(to: URL(fileURLWithPath: valet + "/config.json"))
    try fm.createSymbolicLink(atPath: valet + "/Sites/rfsudev", withDestinationPath: tmp + "/projects/rfsu")   // alias
    try fm.createSymbolicLink(atPath: valet + "/Sites/blog", withDestinationPath: tmp + "/other/blog")        // outside parked
    try fm.createSymbolicLink(atPath: valet + "/Sites/shop", withDestinationPath: tmp + "/projects/shop")     // same as parked
    try fm.createSymbolicLink(atPath: valet + "/Sites/dead", withDestinationPath: tmp + "/nowhere")
    for f in ["shop.test.crt", "rfsudev.test.crt", "gone.test.crt", "shop.test.key"] { fm.createFile(atPath: "\(valet)/Certificates/\(f)", contents: nil) }
    try fm.createSymbolicLink(atPath: herd + "/herd.sock", withDestinationPath: herd + "/herd84.sock")

    try fm.createDirectory(atPath: valet + "/Nginx", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: herd + "/config/php/84", withIntermediateDirectories: true)
    try "location / { proxy_pass http://127.0.0.1:3000; }".write(toFile: valet + "/Nginx/api.test", atomically: true, encoding: .utf8)
    try "fastcgi_pass \"unix:/x/herd84.sock\";".write(toFile: valet + "/Nginx/rfsudev.test", atomically: true, encoding: .utf8)
    try "# ISOLATED_PHP_VERSION=php@8.2\n".write(toFile: valet + "/Nginx/blog.test", atomically: true, encoding: .utf8)
    try "upload_max_filesize=64M\nmemory_limit = 1024M\nextension=/Herd/herd-84.so\ncurl.cainfo=/x/cacert.pem\n;max_input_vars=9\n"
        .write(toFile: herd + "/config/php/84/php.ini", atomically: true, encoding: .utf8)
    fm.createFile(atPath: tmp + "/projects/shop/.nvmrc", contents: Data("20\n".utf8))

    let c = Corral(home: tmp + "/home")
    c.config.parked = []
    try c.mkdirs(c.phpDir + "/8.4")  // PHP 8.4 is "installed", so the import downloads nothing
    for bin in ["php", "php-fpm"] { fm.createFile(atPath: "\(c.phpDir)/8.4/\(bin)", contents: Data("#!/bin/sh\n".utf8)); chmod("\(c.phpDir)/8.4/\(bin)", 0o755) }
    try Corral.defaultPhpIni.write(toFile: c.phpDir + "/8.4/php.ini", atomically: true, encoding: .utf8)

    // A dry run shows the plan and changes nothing.
    let before = c.config
    let plan = try c.importHerd(from: herd, trust: false, dryRun: true)
    #expect(c.config == before && !fm.fileExists(atPath: c.certs))
    #expect(plan.isolated == ["rfsudev": "8.4", "blog": "8.2"] && plan.installs == ["8.2"])
    #expect(plan.proxies == ["api": "http://127.0.0.1:3000"])
    #expect(plan.ini == ["8.4": ["upload_max_filesize": "64M"]])  // Herd-only lines and unchanged values left out
    #expect(plan.node == ["shop"])
    #expect(plan.summary.contains("PHP to download: 8.2"))

    try fm.removeItem(atPath: valet + "/Nginx/blog.test")          // the real run must not download PHP 8.2
    let r = try c.importHerd(from: herd, trust: false)
    #expect(c.config.isolated == ["rfsudev": "8.4"] && c.config.proxies == ["api": "http://127.0.0.1:3000"])
    #expect(Corral.iniValue(try String(contentsOfFile: c.phpDir + "/8.4/php.ini", encoding: .utf8), "upload_max_filesize") == "64M")
    #expect(r.parked == [tmp + "/projects"])                  // trailing slash removed, Sites and missing folder ignored
    #expect(r.links == ["blog", "rfsudev"])                   // shop is already parked, dead link ignored
    #expect(c.config.links["rfsudev"] == tmp + "/projects/rfsu")
    #expect(r.secured == ["rfsudev", "shop"])
    #expect(r.skipped == ["gone"])
    #expect(r.php == "8.4" && c.config.php == "8.4")
    #expect(fm.fileExists(atPath: c.certs + "/shop.test.crt"))

    let again = try c.importHerd(from: herd, trust: false)    // a second run changes nothing
    #expect(again.parked.isEmpty && again.links.isEmpty && again.secured.isEmpty && again.isolated.isEmpty && again.ini.isEmpty)

    #expect(Corral.diagnose(status: 500, "require(/x/vendor/autoload.php): Failed to open stream") == "missing Composer packages: run composer install")
    #expect(Corral.diagnose(status: 500, "SQLSTATE[HY000] [1045] Access denied for user 'root'") == "wrong database user or password")
    #expect(Corral.diagnose(status: 500, "") == "HTTP 500")
    #expect(Corral.diagnose(status: 0, "") == "no response in 60 seconds")
    #expect(Corral.diagnose(status: 200, "<html>") == nil)
}

@Test func installPhpFromManifest() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let fm = FileManager.default
    let src = tmp + "/release", stage = tmp + "/stage"
    for d in [src, stage] { try fm.createDirectory(atPath: d, withIntermediateDirectories: true) }
    for bin in ["php", "php-fpm"] { fm.createFile(atPath: "\(stage)/\(bin)", contents: Data("#!/bin/sh\necho \(bin)\n".utf8)); chmod("\(stage)/\(bin)", 0o755) }

    let c = Corral(home: tmp + "/home")
    let file = "php-8.4.99-macos-aarch64.tar.gz"
    try c.sh("/usr/bin/tar", ["czf", "\(src)/\(file)", "-C", stage, "php", "php-fpm"])
    let sha = try c.sh("/usr/bin/shasum", ["-a", "256", "\(src)/\(file)"]).split(separator: " ")[0]
    func manifest(_ digest: Substring) throws {
        try Data(#"{"8.4": {"version": "8.4.99", "file": "\#(file)", "sha256": "\#(digest)"}}"#.utf8)
            .write(to: URL(fileURLWithPath: src + "/manifest.json"))
    }
    c.phpSource = "file://" + src

    try manifest("0000" + sha.dropFirst(4))                 // wrong checksum: nothing gets installed
    #expect(throws: CorralError.self) { try c.installPHP("8.4") }
    #expect(!fm.fileExists(atPath: c.phpDir + "/8.4"))

    try manifest(sha)
    try c.installPHP("8.4")
    #expect(fm.isExecutableFile(atPath: c.phpDir + "/8.4/php-fpm"))
    #expect(fm.fileExists(atPath: c.phpDir + "/8.4/php.ini"))
    #expect(c.phpVersions()["8.4"] == c.phpDir + "/8.4/php-fpm")

    #expect(throws: CorralError.self) { try c.installPHP("7.4") } // not in the manifest

    // A newer version does not become the global one by itself.
    try Data(#"{"8.6": {"version": "8.6.99", "file": "\#(file)", "sha256": "\#(sha)"}}"#.utf8).write(to: URL(fileURLWithPath: src + "/manifest.json"))
    try c.installPHP("8.6")
    #expect(c.globalPHP(c.phpVersions()) == "8.4")
}

@Test func certificateRenewal() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let fm = FileManager.default
    try fm.createDirectory(atPath: tmp + "/sites/shop", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: tmp + "/sites/blog", withIntermediateDirectories: true)
    let c = Corral(home: tmp + "/home")
    c.config.parked = [tmp + "/sites"]
    c.config.secured = ["shop", "blog"]
    try c.ensureCA()
    let shop = c.sites().first { $0.name == "shop" }!, blog = c.sites().first { $0.name == "blog" }!

    try c.makeCert(c.hostnames(shop), days: 5)     // expires soon
    try c.makeCert(c.hostnames(blog))              // 397 days
    #expect(c.certNeedsRenewal(c.certPath(shop)))
    #expect(!c.certNeedsRenewal(c.certPath(blog)))
    #expect(c.certNeedsRenewal(tmp + "/missing.crt"))
    let before = c.certExpiry(c.certPath(blog))

    #expect(try c.renewCertificates() == ["shop"])  // only the one that is due
    #expect(!c.certNeedsRenewal(c.certPath(shop)))
    #expect(c.certExpiry(c.certPath(blog)) == before)
    #expect(try c.renewCertificates().isEmpty)     // nothing left to do

    try fm.removeItem(atPath: c.certPath(blog))     // a lost certificate comes back too
    #expect(try c.renewCertificates() == ["blog"])
}

@Test func tldsAndSiteDomains() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let fm = FileManager.default
    try fm.createDirectory(atPath: tmp + "/sites/shop", withIntermediateDirectories: true)
    fm.createFile(atPath: tmp + "/sites/shop/.corral.json", contents: Data(#"{"domains": ["Shop.local"]}"#.utf8))

    // Old configs keep their names: .internal plus .test. New ones serve .test only.
    func load(_ json: String) throws -> Config { try JSONDecoder().decode(Config.self, from: Data(json.utf8)) }
    #expect(try load(#"{"tld": "internal"}"#).aliases == ["test"])
    #expect(try load(#"{"tld": "test"}"#).aliases == [])
    #expect(try load(#"{"tld": "internal", "aliases": []}"#).aliases == [])
    #expect(try load(#"{"tld": "test", "aliases": ["test", "internal"]}"#).aliases == ["internal"]) // the main TLD is not an extra one
    #expect(Config().tld == "test" && Config().aliases.isEmpty)

    let c = Corral(home: tmp + "/home")
    c.config.parked = [tmp + "/sites"]
    let shop = c.sites()[0]
    #expect(c.hostnames(shop) == ["shop.test", "shop.local"])
    #expect(c.dnsNames(c.sites()) == ["test", "shop.local"])
    #expect(c.resolverTLDs(c.sites()) == ["local", "test"])    // .test is the main TLD here
    #expect(c.dnsmasqConf(c.sites()).contains("address=/test/shop.local/127.0.0.2\n"))
    #expect(c.nginxConf(sites: c.sites(), installed: [:]).contains("server_name shop.test *.shop.test shop.local *.shop.local;"))
    let install = try c.installScript()
    #expect(install.contains("> /etc/resolver/local") && install.contains("cp -p /etc/resolver/test")) // takes .test over, keeps Herd's file
    #expect(c.uninstallScript().contains("for f in /etc/resolver/*"))

    c.config.tld = "internal"
    c.config.aliases = ["test"]
    #expect(c.resolverTLDs(c.sites()) == ["internal", "local"]) // .test as an alias stays with takeover
    #expect(try !c.installScript().contains("cp -p /etc/resolver/test"))

    // A name change makes a new certificate, even when the old one is still valid.
    c.config.secured = ["shop"]
    try c.ensureCA()
    try c.makeCert(c.hostnames(shop))
    #expect(!c.certNamesChanged(shop))
    #expect(try c.renewCertificates().isEmpty)
    c.config.aliases = ["test", "dev"]
    #expect(c.certNamesChanged(shop))
    #expect(try c.renewCertificates() == ["shop"])
    let text = try c.sh("/usr/bin/openssl", ["x509", "-noout", "-text", "-in", c.certPath(shop)])
    #expect(text.contains("DNS:*.shop.dev") && text.contains("DNS:shop.local"))
}

@Test func phpSettings() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let fm = FileManager.default

    let ini = "; memory_limit = 1M\nmemory_limit = 128M\nmemory_limit=256M\ndate.timezone = \"UTC\"\n"
    #expect(Corral.iniValue(ini, "memory_limit") == "256M")       // the last line wins, comments do not count
    #expect(Corral.iniValue(ini, "date.timezone") == "UTC")
    #expect(Corral.iniValue(ini, "max_input_vars") == nil)
    let changed = Corral.setIni(Corral.setIni(ini, "memory_limit", "-1"), "max_input_vars", "5000")
    #expect(changed == "; memory_limit = 1M\nmemory_limit = 128M\nmemory_limit = -1\ndate.timezone = \"UTC\"\nmax_input_vars = 5000\n")

    // Fake PHP: the CLI complains about "bad" values, php-fpm -t accepts everything.
    let c = Corral(home: tmp + "/home")
    try c.mkdirs(c.phpDir + "/8.4")
    try "#!/bin/sh\ngrep -q bad \"$2\" && echo 'Warning: Invalid quantity'\nexit 0\n".write(toFile: c.phpDir + "/8.4/php", atomically: true, encoding: .utf8)
    try "#!/bin/sh\nexit 0\n".write(toFile: c.phpDir + "/8.4/php-fpm", atomically: true, encoding: .utf8)
    for bin in ["php", "php-fpm"] { chmod("\(c.phpDir)/8.4/\(bin)", 0o755) }
    try ini.write(toFile: c.phpDir + "/8.4/php.ini", atomically: true, encoding: .utf8)

    #expect(throws: CorralError.self) { try c.savePHPSettings("8.4", ini: ["memory_limit": "bad"], pool: FpmPool()) }
    #expect(try String(contentsOfFile: c.phpDir + "/8.4/php.ini", encoding: .utf8) == ini) // nothing changed

    let pool = FpmPool(pm: "ondemand", maxChildren: 8, requestTerminateTimeout: 60, slowlogTimeout: 5)
    try c.savePHPSettings("8.4", ini: ["memory_limit": "512M", "date.timezone": "UTC"], pool: pool)
    #expect(Corral.iniValue(try String(contentsOfFile: c.phpDir + "/8.4/php.ini", encoding: .utf8), "memory_limit") == "512M")
    #expect(c.config.fpm["8.4"] == pool)
    let conf = try String(contentsOfFile: c.conf + "/php8.4-fpm.conf", encoding: .utf8)
    #expect(conf.contains("pm = ondemand\npm.max_children = 8\npm.process_idle_timeout = 10s\n"))
    #expect(conf.contains("request_terminate_timeout = 60s\nrequest_slowlog_timeout = 5s\n"))
    try c.savePHPSettings("8.4", ini: [:], pool: FpmPool())
    #expect(c.config.fpm.isEmpty)                                  // defaults are not stored

    // A site with its own php.ini values gets its own pool and socket.
    try fm.createDirectory(atPath: tmp + "/sites/big", withIntermediateDirectories: true)
    fm.createFile(atPath: tmp + "/sites/big/.corral.json", contents: Data(#"{"php": {"memory_limit": "2048M"}}"#.utf8))
    try fm.createDirectory(atPath: tmp + "/sites/small", withIntermediateDirectories: true)
    c.config.parked = [tmp + "/sites"]
    let sites = c.sites()
    let fpm = c.fpmConf("8.4", sites: sites)
    let bigSock = c.sock("8.4", for: sites[0])
    #expect(bigSock != c.sock("8.4") && bigSock == c.sock("8.4", for: sites[0]))
    #expect(fpm.contains("[site-big]\nlisten = \"\(bigSock)\""))
    #expect(fpm.contains("php_value[memory_limit] = \"2048M\""))
    #expect(!fpm.contains("[site-small]"))
    let nginx = c.nginxConf(sites: sites, installed: ["8.4": "/x"])
    #expect(nginx.contains("unix:\(bigSock)") && nginx.contains("unix:\(c.run)/php8.4.sock"))
}

@Test func xdebugPool() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? fm.removeItem(atPath: tmp) }
    let c = Corral(home: tmp + "/home")
    try c.mkdirs(c.phpDir + "/8.4")
    try "#!/bin/sh\nexit 0\n".write(toFile: c.phpDir + "/8.4/php-fpm", atomically: true, encoding: .utf8) // php-fpm -t accepts everything
    chmod(c.phpDir + "/8.4/php-fpm", 0o755)
    try fm.createDirectory(atPath: tmp + "/sites/big", withIntermediateDirectories: true)
    fm.createFile(atPath: tmp + "/sites/big/.corral.json", contents: Data(#"{"php": {"memory_limit": "2048M"}}"#.utf8))
    try fm.createDirectory(atPath: tmp + "/sites/small", withIntermediateDirectories: true)
    c.config.parked = [tmp + "/sites"]
    c.config.php = "8.4"
    let installed = c.phpVersions(), fpm = try #require(installed["8.4"]), sites = c.sites()

    // Off by default: one pool, a fixed socket, no routing.
    #expect(c.debugVersions(installed).isEmpty)
    #expect(!c.nginxConf(sites: sites, installed: installed).contains("corral_debug"))
    #expect(c.status().map(\.0) == ["nginx", "dnsmasq", "php 8.4"])
    // An old config.json has no xdebug key.
    #expect(try JSONDecoder().decode(Config.self, from: Data(#"{"tld": "test"}"#.utf8)).xdebug == XdebugSettings())

    // Bad values are refused before anything changes.
    var x = XdebugSettings()
    x.enabled = true
    var bad = x; bad.mode = "debug,fast"
    #expect(bad.problem != nil)
    bad = x; bad.clientPort = 0
    #expect(bad.problem != nil)
    bad = x; bad.clientHost = "a b"
    #expect(bad.problem != nil)
    bad = x; bad.startWithRequest = "sometimes"
    #expect(bad.problem != nil)
    #expect(x.problem == nil)
    #expect(throws: CorralError.self) { try c.saveXdebug(bad) }
    // A build without xdebug.so cannot run a debug pool.
    #expect(throws: CorralError.self) { try c.saveXdebug(x) }
    #expect(c.config.xdebug == XdebugSettings())

    fm.createFile(atPath: c.phpDir + "/8.4/xdebug.so", contents: Data())
    x.clientPort = 19003
    try c.saveXdebug(x)
    #expect(c.config.xdebug == x)
    #expect(c.debugVersions(installed) == ["8.4"])
    #expect(c.status().map(\.0) == ["nginx", "dnsmasq", "php 8.4", "php 8.4 debug"])
    let args = c.debugArgs(fpm)
    #expect(args.starts(with: ["-c", c.phpDir + "/8.4/php.ini", "-d", "zend_extension=\(c.phpDir)/8.4/xdebug.so"]))
    #expect(args.contains("xdebug.mode=debug,develop") && args.contains("xdebug.client_port=19003") && args.contains("xdebug.client_host=127.0.0.1"))

    #expect(try String(contentsOfFile: c.conf + "/php8.4-debug-fpm.conf", encoding: .utf8) == c.fpmConf("8.4", sites: sites, debug: true))

    // The debug pool has its own pid, log and sockets. It runs on demand and has no time limit.
    let pool = FpmPool(pm: "static", maxChildren: 8, requestTerminateTimeout: 60, slowlogTimeout: 5)
    c.config.fpm["8.4"] = pool
    let debug = c.fpmConf("8.4", sites: sites, debug: true)
    let bigDebug = c.sock("8.4", for: sites[0], debug: true)
    #expect(debug.contains("pid = \"\(c.run)/php8.4-debug-fpm.pid\"") && debug.contains("[corral-debug]\nlisten = \"\(c.run)/php8.4-debug.sock\""))
    #expect(debug.contains("pm = ondemand") && !debug.contains("request_terminate_timeout") && !debug.contains("slowlog"))
    #expect(debug.contains("[site-big]\nlisten = \"\(bigDebug)\"") && bigDebug.contains("php8.4-debug-"))
    // The normal pool does not change.
    let normal = c.fpmConf("8.4", sites: sites)
    #expect(normal.contains("pm = static") && normal.contains("request_terminate_timeout = 60s") && !normal.contains("debug"))

    // nginx sends a request with an Xdebug cookie or query argument to the debug pool.
    let nginx = c.nginxConf(sites: sites, installed: installed)
    #expect(nginx.contains("$cookie_XDEBUG_SESSION$cookie_XDEBUG_TRIGGER$arg_XDEBUG_SESSION$arg_XDEBUG_SESSION_START$arg_XDEBUG_TRIGGER"))
    #expect(!nginx.contains("XDEBUG_PROFILE")) // only with the profiler on
    #expect(nginx.contains("if (-f \"\(c.editorFlag)\") { set $php_sock \"\(c.run)/php8.4-debug.sock\"; }")) // editor detection is on by default
    c.config.xdebug.detectEditor = false
    #expect(!c.nginxConf(sites: sites, installed: installed).contains("editor-listening"))
    c.config.xdebug.detectEditor = true
    c.config.xdebug.profile = true
    #expect(c.nginxConf(sites: c.sites(), installed: installed).contains("$arg_XDEBUG_TRIGGER$cookie_XDEBUG_PROFILE$arg_XDEBUG_PROFILE\""))
    c.config.xdebug.profile = false
    #expect(nginx.contains("set $php_sock \"\(c.run)/php8.4.sock\";") && nginx.contains("if ($corral_debug) { set $php_sock \"\(c.run)/php8.4-debug.sock\"; }"))
    #expect(nginx.contains("set $php_sock \"\(c.sock("8.4", for: sites[0]))\";") && nginx.contains("set $php_sock \"\(bigDebug)\"; }"))

    // Off again: no config file, no routing.
    x.enabled = false
    try c.saveXdebug(x)
    #expect(!fm.fileExists(atPath: c.conf + "/php8.4-debug-fpm.conf"))
    #expect(!(try String(contentsOfFile: c.conf + "/nginx.conf", encoding: .utf8)).contains("corral_debug"))
}

@MainActor @Test func insightsDumpsAndLogs() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let fm = FileManager.default
    try fm.createDirectory(atPath: tmp + "/sites/shop/storage/logs", withIntermediateDirectories: true)
    try fm.createDirectory(atPath: tmp + "/sites/wp/wp-content", withIntermediateDirectories: true)
    for f in ["shop/storage/logs/laravel-2026-10-28.log", "shop/storage/logs/laravel-2026-10-29.log", "shop/storage/logs/notes.txt", "wp/wp-content/debug.log"] {
        fm.createFile(atPath: "\(tmp)/sites/\(f)", contents: nil)
    }
    let c = Corral(home: tmp + "/home")
    c.config.parked = [tmp + "/sites"]
    try c.mkdirs(c.logs)
    fm.createFile(atPath: c.logs + "/nginx-error.log", contents: nil)
    let shop = c.sites().first { $0.name == "shop" }!, wp = c.sites().first { $0.name == "wp" }!
    #expect(c.logFiles(shop) == ["\(tmp)/sites/shop/storage/logs/laravel-2026-10-29.log", "\(tmp)/sites/shop/storage/logs/laravel-2026-10-28.log", c.logs + "/nginx-error.log"])
    #expect(c.logFiles(wp) == ["\(tmp)/sites/wp/wp-content/debug.log", c.logs + "/nginx-error.log"])

    try "first line\nsecond line\nthird line\n".write(toFile: c.logs + "/nginx-error.log", atomically: true, encoding: .utf8)
    #expect(Corral.tail(c.logs + "/nginx-error.log", bytes: 15) == "third line\n")   // starts at a whole line
    #expect(Corral.tail(c.logs + "/nginx-error.log").hasPrefix("first line"))

    #expect(!c.nginxConf(sites: [shop], installed: ["8.4": "/x"]).contains("VAR_DUMPER"))
    c.config.dumps = true
    #expect(c.nginxConf(sites: [shop], installed: ["8.4": "/x"]).contains("fastcgi_param VAR_DUMPER_FORMAT server;"))
    #expect(c.nginxConf(sites: [shop], installed: ["8.4": "/x"]).contains("fastcgi_param VAR_DUMPER_SERVER 127.0.0.1:9912;"))

    let dump = Corral.Dump(time: Date(), text: "\u{1B}[39m\u{1B}[34marray:1\u{1B}[39m [\u{1B}[m\n  \u{1B}[90m0\u{1B}[39m => \u{1B}[33mhi\u{1B}[39m\u{1B}]8;;file:///x\u{1B}\\\n]",
                           source: "", request: "")
    #expect(String(dump.styled.characters) == "array:1 [\n  0 => hi\n]")
    #expect(dump.styled.runs.compactMap(\.foregroundColor) == [.cyan, .blue, .green])

    // Log entries: level and time from each format, tags and the site folder removed, equal entries folded, frames kept.
    let notice = "[10-Nov-2026 06:19:19 UTC] PHP Notice:  Loading for the <code>shop</code> domain was <strong>early</strong>. in /sites/shop/wp-includes/functions.php on line 6131"
    let log = LogEntry.parse("\(notice)\n\(notice)\n[2026-10-29 08:00:00] local.ERROR: boom\n#0 /sites/shop/x.php(12): f()\n2026/10/29 08:00:02 [warn] 401#0: slow\n[10-Nov-2026 06:19:20 UTC] [ Timber ] Error loading /sites/shop/a.jpg", root: "/sites/shop")
    #expect(log.map(\.level) == [.notice, .error, .warning, .plain])
    #expect(log.map(\.count) == [2, 1, 1, 1])
    #expect(log[0].message == "Loading for the `shop` domain was early. wp-includes/functions.php:6131")
    #expect(log[1].time == "08:00:00" && log[1].message == "boom" && log[1].detail == ["#0 x.php(12): f()"])
    #expect(log[2].message == "slow" && log[3].message == "[ Timber ] Error loading a.jpg")

    // Grouped: equal entries become one at the place of the newest, with the newest details. nginx's connection number does not count.
    let refused = { (n: Int, s: Int) in "2026/10/29 08:00:0\(s) [error] 401#0: *\(n) connect() failed" }
    let mixed = "\(refused(1, 1))\n[2026-10-29 08:00:02] local.ERROR: boom\n#0 old\n\(refused(2, 3))\n\(refused(3, 4))\n[2026-10-29 08:00:05] local.ERROR: boom\n#0 new"
    let grouped = LogEntry.grouped(LogEntry.parse(mixed))
    #expect(grouped.map(\.message) == ["connect() failed", "boom"] && grouped.map(\.count) == [3, 2])
    #expect(grouped.map(\.time) == ["08:00:04", "08:00:05"] && grouped[1].detail == ["#0 new"])

    // Search: any case, the lines below an entry, a time stamp, and text as the window or the file shows it.
    let file = tmp + "/search.log"
    try "\(notice)\n[2026-10-29 08:00:00] local.ERROR: boom\n#0 /sites/shop/x.php(12): Cart->total()\n".write(toFile: file, atomically: true, encoding: .utf8)
    let hits = { (q: String) in LogEntry.search(file, q, root: "/sites/shop").map(\.level) }
    #expect(hits("BOOM") == [.error] && hits("cart->total") == [.error] && hits("2026-10-29") == [.error] && hits("nothing").isEmpty)
    #expect(hits("early. wp-includes/functions.php:6131") == [.notice] && hits("early</strong>. in /sites/shop/wp-includes/functions.php on line 6131") == [.notice])
}

@Test func mailHeadersAndEnv() throws {
    let head = "From: Shop <shop@example.test>\r\nSubject: =?utf-8?Q?Gr=C3=BC=C3=9Fe_aus?=\r\n =?utf-8?B?U3RvY2tob2xt?=\r\nTo: ada@example.test"
    let h = MailMessage.headers(head)
    #expect(h["from"] == "Shop <shop@example.test>" && h["to"] == "ada@example.test")
    #expect(MailMessage.decodeWords(h["subject"]!) == "Grüße ausStockholm") // the space between two encoded words goes away
    #expect(MailMessage.decodeWords("Plain subject") == "Plain subject")
    #expect(SMTPSession.plainUser(Data("\0shop\0secret".utf8).base64EncodedString()) == "shop")

    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    try FileManager.default.createDirectory(atPath: tmp + "/shop", withIntermediateDirectories: true)
    let original = "APP_NAME=Shop\nMAIL_MAILER=log\nMAIL_HOST=smtp.mailgun.org\nMAIL_PASSWORD=secret\nQUEUE=sync\n"
    try original.write(toFile: tmp + "/shop/.env", atomically: true, encoding: .utf8)
    let c = Corral(home: tmp + "/home")
    let shop = Site(name: "shop", path: tmp + "/shop")
    try c.useCorralMail(shop)
    try c.useCorralMail(shop)                                    // a second run keeps the first backup
    #expect(try String(contentsOfFile: tmp + "/shop/.env.corral.bak", encoding: .utf8) == original)
    #expect(try String(contentsOfFile: tmp + "/shop/.env", encoding: .utf8)
        == "APP_NAME=Shop\nMAIL_MAILER=smtp\nMAIL_HOST=127.0.0.1\nMAIL_PASSWORD=null\nMAIL_PORT=2525\nMAIL_USERNAME=shop\nQUEUE=sync\n")
}

@Test func zshrcPathLine() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
    let c = Corral(home: tmp + "/home"), zshrc = tmp + "/.zshrc"
    let original = "export PATH=\"$PATH:\(c.binDir)\"\nexport PATH=\"/opt/x:\(c.binDir):$PATH\"\nalias ll=ls\n"
    try original.write(toFile: zshrc, atomically: true, encoding: .utf8)
    #expect(try c.addToPath(zshrc))                              // the old line goes, the mixed line stays
    #expect(try String(contentsOfFile: zshrc, encoding: .utf8)
        == "export PATH=\"/opt/x:\(c.binDir):$PATH\"\nalias ll=ls\n\n\(Corral.pathComment)\nexport PATH=\"\(c.binDir):$PATH\"\n")
    #expect(try String(contentsOfFile: zshrc + ".corral.bak", encoding: .utf8) == original)
    #expect(try !c.addToPath(zshrc))                             // already last
    #expect(try c.removeFromPath(zshrc))
    #expect(try String(contentsOfFile: zshrc, encoding: .utf8) == "export PATH=\"/opt/x:\(c.binDir):$PATH\"\nalias ll=ls\n")
}

@Test func updateIgnoresOtherReleasesAndOldVersions() {
    func release(_ tag: String, sha: String? = "sha256:abc") -> [String: Any] {
        ["tag_name": tag, "assets": [["name": "Corral.zip", "browser_download_url": "https://x/\(tag)", "digest": sha as Any]]]
    }
    let builds: [String: Any] = ["tag_name": "php-builds", "assets": []]
    let newest = Corral.newest(in: [builds, release("v0.10.0"), release("v0.3.1")], than: "0.9.0")
    #expect(newest?.version == "0.10.0") // 0.10 is newer than 0.9
    #expect(newest?.sha256 == "abc")
    #expect(Corral.newest(in: [builds, release("v0.3.1")], than: "0.3.1") == nil)
    #expect(Corral.newest(in: [release("v0.4.0", sha: nil)], than: "0.3.1") == nil) // no checksum, no install
    #expect(Corral.newest(in: [release("v0.4.0", sha: nil), release("v0.3.5")], than: "0.3.1")?.version == "0.3.5")
}

@Test func wpSetupSteps() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)

    let fresh = CLI.wpSetupSteps(name: "crm.pigment", host: "crm.pigment.test", dir: tmp)
    #expect(fresh[0] == CLI.createDatabase("wp_crm_pigment") && fresh[0][3] == "php") // mysqli: no mysql client needed
    #expect(fresh[0].prefix(3) == ["DB_HOST=127.0.0.1", "DB_USER=root", "DB_PASSWORD="])
    #expect(fresh[0].suffix(3) == ["--", "create", "wp_crm_pigment"])
    #expect(fresh.contains(["wp", "core", "download", "--skip-content", "--locale=en_US"]))
    #expect(fresh.contains { $0.starts(with: ["wp", "config", "create", "--dbname=wp_crm_pigment"]) })
    #expect(fresh.contains { $0.contains("--url=https://crm.pigment.test") })

    // A folder that already has WordPress and a config keeps both.
    for f in ["wp-load.php", "wp-config.php"] { FileManager.default.createFile(atPath: tmp + "/" + f, contents: nil) }
    let again = CLI.wpSetupSteps(name: "crm.pigment", host: "crm.pigment.test", dir: tmp)
    #expect(!again.contains { $0.starts(with: ["wp", "core", "download"]) || $0.starts(with: ["wp", "config", "create"]) })
}

@Test func setupFromThePanel() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let site = tmp + "/site"
    try FileManager.default.createDirectory(atPath: site + "/wp-content", withIntermediateDirectories: true)
    #expect(Corral.needsWordPressSetup(site))
    #expect(!Corral.needsLaravelSetup(site))
    FileManager.default.createFile(atPath: site + "/wp-config.php", contents: nil)
    #expect(!Corral.needsWordPressSetup(site))

    FileManager.default.createFile(atPath: site + "/artisan", contents: nil)
    #expect(Corral.needsLaravelSetup(site))
    FileManager.default.createFile(atPath: site + "/.env", contents: nil)
    try FileManager.default.createDirectory(atPath: site + "/vendor", withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: site + "/vendor/autoload.php", contents: nil)
    #expect(!Corral.needsLaravelSetup(site))

    // A step runs in the site folder, and a failing step reports its output.
    let c = Corral(home: tmp + "/home")
    try c.runStep(["touch", "ran-here"], in: site)
    #expect(FileManager.default.fileExists(atPath: site + "/ran-here"))
    #expect(throws: CorralError.self) { try c.runStep(["sh", "-c", "echo boom >&2; exit 3"], in: site) }
}

@Test func laravelEnvForAClone() {
    let example = "APP_NAME=Laravel\nAPP_URL=http://localhost\nDB_CONNECTION=sqlite\n# DB_HOST=127.0.0.1\n# DB_PORT=3306\n# DB_DATABASE=laravel\n# DB_USERNAME=root\n# DB_PASSWORD=\nMAIL_MAILER=log\n"
    let env = CLI.laravelEnv(example, host: "shop.test", db: "shop")
    #expect(env.contains("\nAPP_URL=https://shop.test\n"))
    #expect(env.contains("\nDB_CONNECTION=mysql\n") && !env.contains("sqlite"))
    #expect(env.contains("\nDB_DATABASE=shop\n") && env.contains("\nDB_PASSWORD=\n") && !env.contains("# DB_"))
    #expect(CLI.dbName("", "crm.pigment") == "crm_pigment")
    #expect(env.contains("\nDB_HOST=127.0.0.1\n") && env.contains("\nDB_PORT=3306\n") && env.contains("\nDB_USERNAME=root\n"))
}

@Test func mysqlSettings() throws {
    var mysql = MySQLSettings()
    (mysql.port, mysql.user, mysql.password) = (3307, "dev", "p#ss word")
    #expect(mysql.hostAndPort == "127.0.0.1:3307")
    #expect(CLI.createDatabase("shop", mysql).prefix(4) == ["DB_HOST=127.0.0.1:3307", "DB_USER=dev", "DB_PASSWORD=p#ss word", "php"])

    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
    let steps = CLI.wpSetupSteps(name: "shop", host: "shop.test", dir: tmp, mysql: mysql)
    #expect(steps.contains { $0.contains("--dbhost=127.0.0.1:3307") && $0.contains("--dbuser=dev") && $0.contains("--dbpass=p#ss word") })

    let env = CLI.laravelEnv("APP_URL=x\n", host: "shop.test", db: "shop", mysql: mysql)
    #expect(env.contains("DB_PORT=3307\n") && env.contains("DB_USERNAME=dev\n") && env.contains(#"DB_PASSWORD="p#ss word""#))

    // A config.json from before the key, or with only the port, keeps the other defaults.
    let old = try JSONDecoder().decode(Config.self, from: Data(#"{"tld":"test","mysql":{"port":3307}}"#.utf8))
    #expect(old.mysql.port == 3307 && old.mysql.host == "127.0.0.1" && old.mysql.user == "root" && old.mysql.password == "")
    #expect(try JSONDecoder().decode(Config.self, from: Data(#"{"tld":"test"}"#.utf8)).mysql == MySQLSettings())

    // The Settings draft: the port is text until Apply, and only a real port applies.
    let draft = MySQLDraft()
    draft.load(MySQLSettings())
    #expect(!draft.differs(from: MySQLSettings()))
    draft.port = "3307"
    #expect(draft.settings?.port == 3307 && draft.differs(from: MySQLSettings()))
    for bad in ["", "abc", "0", "70000"] { draft.port = bad; #expect(draft.settings == nil) }
}

@Test func portlessRoutes() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
    #expect(Corral.portlessApps(dir: tmp).isEmpty) // no routes.json: portless is not installed or has no apps

    let routes = #"[{"hostname":"web.localhost","port":4001,"pid":111,"registeredAt":1},{"hostname":"gone.localhost","port":4002,"pid":222,"registeredAt":1},{"hostname":"db.localhost","port":5432,"pid":0,"registeredAt":1}]"#
    try routes.write(toFile: tmp + "/routes.json", atomically: true, encoding: .utf8)
    let apps = Corral.portlessApps(dir: tmp, alive: { $0 == 111 })
    #expect(apps.map(\.host) == ["db.localhost", "web.localhost"]) // the stopped app is left out, the alias stays
    #expect(apps.map(\.isAlias) == [true, false])
    #expect(apps[1].url.absoluteString == "https://web.localhost") // no proxy.port: HTTPS on 443

    try "1355".write(toFile: tmp + "/proxy.port", atomically: true, encoding: .utf8)
    #expect(Corral.portlessURL(host: "web.localhost", dir: tmp)?.absoluteString == "http://web.localhost:1355")
    FileManager.default.createFile(atPath: tmp + "/proxy.tls", contents: nil)
    #expect(Corral.portlessURL(host: "web.localhost", dir: tmp)?.absoluteString == "https://web.localhost:1355")
}

@Test func runOptions() throws {
    let r = try CLI.runOptions(["--port", "5173", "npx", "vite", "--port", "5173"], cwd: "/x/My Shop")
    #expect(r.name == "my-shop" && r.port == 5173 && r.command == ["npx", "vite", "--port", "5173"]) // options stop at the command
    #expect(try CLI.runOptions(["--name", "api", "npm", "run", "dev"], cwd: "/x/shop").name == "api")
    #expect(throws: CorralError.self) { try CLI.runOptions(["--port", "99999", "npm"], cwd: "/x/shop") }
    #expect(throws: CorralError.self) { try CLI.runOptions([], cwd: "/x/shop") }
    let port = try CLI.freePort()
    #expect(port > 1024 && port <= 65535)
}

@Test func runPortFlagsAndStaleRuns() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
    try #"{"scripts": {"dev": "NODE_ENV=development vite", "site": "astro dev", "next": "next dev"}}"#
        .write(toFile: tmp + "/package.json", atomically: true, encoding: .utf8)
    let vite = ["--port", "5000", "--strictPort", "--host", "127.0.0.1"], astro = ["--port", "5000", "--host", "127.0.0.1"]
    #expect(CLI.portFlags(["npx", "vite"], port: 5000, cwd: tmp) == vite)
    #expect(CLI.portFlags(["npm", "run", "dev"], port: 5000, cwd: tmp) == ["--"] + vite) // npm needs "--"
    #expect(CLI.portFlags(["npm", "run", "dev", "--", "--open"], port: 5000, cwd: tmp) == vite)
    #expect(CLI.portFlags(["pnpm", "dev"], port: 5000, cwd: tmp) == vite)
    #expect(CLI.portFlags(["yarn", "site"], port: 5000, cwd: tmp) == astro)
    #expect(CLI.portFlags(["npm", "run", "next"], port: 5000, cwd: tmp).isEmpty) // Next.js reads PORT
    #expect(CLI.portFlags(["vite", "--port", "4000"], port: 5000, cwd: tmp).isEmpty) // the user's own port wins
    #expect(CLI.portFlags(["python3", "-m", "http.server"], port: 5000, cwd: tmp).isEmpty)

    // A run that got a SIGKILL leaves its record. The next start puts the old proxy back.
    let c = Corral(home: tmp + "/home")
    try c.mkdirs(c.run)
    c.config.proxies = ["shop": "http://127.0.0.1:5000", "api": "http://127.0.0.1:6000"]
    c.config.secured = ["shop", "api"]
    let dead = Process()
    dead.executableURL = URL(fileURLWithPath: "/usr/bin/true")
    try dead.run(); dead.waitUntilExit()
    try JSONEncoder().encode(Corral.RunRecord(pid: dead.processIdentifier, proxy: nil, secured: false)).write(to: URL(fileURLWithPath: c.runRecordPath("shop")))
    try JSONEncoder().encode(Corral.RunRecord(pid: getpid(), proxy: nil, secured: false)).write(to: URL(fileURLWithPath: c.runRecordPath("api")))
    #expect(c.cleanStaleRuns() == ["shop"])
    #expect(c.config.proxies == ["api": "http://127.0.0.1:6000"] && c.config.secured == ["api"]) // api still runs
    #expect(!FileManager.default.fileExists(atPath: c.runRecordPath("shop")) && FileManager.default.fileExists(atPath: c.runRecordPath("api")))
}

@Test func newLaravelProject() throws {
    #expect(CLI.newCommand(["shop"]) == ["laravel", "new", "shop", "--no-boost"]) // Boost is an AI add-on: off unless asked
    #expect(CLI.newCommand(["shop", "--boost"]) == ["laravel", "new", "shop", "--boost"])

    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let parked = tmp + "/Sites", other = tmp + "/elsewhere"
    for dir in [parked + "/shop", other + "/blog"] { try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true) }
    try "APP_NAME=Laravel\nAPP_URL=http://localhost:8000\n".write(toFile: parked + "/shop/.env", atomically: true, encoding: .utf8)
    let c = Corral(home: tmp + "/home")
    c.config.parked = [parked]
    try c.ensureCA() // a new CA would ask the keychain to trust it

    #expect(try CLI.serveNewProject(c, name: "shop", dir: parked) == "shop.test")
    #expect(c.config.secured.contains("shop") && c.config.links.isEmpty) // parked: no link needed
    #expect(try String(contentsOfFile: parked + "/shop/.env", encoding: .utf8) == "APP_NAME=Laravel\nAPP_URL=https://shop.test\n")

    #expect(try CLI.serveNewProject(c, name: "blog", dir: other) == "blog.test") // not parked: linked
    #expect(c.config.links["blog"] == other + "/blog" && c.config.secured.contains("blog"))
}

@Test func mailCommands() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

    // Nested multipart: text + HTML alternative, then a base64 PDF with an RFC 2231 name, a QP text file, an encoded-word name.
    let pdf = Data("%PDF-1.4 fake \u{00}\u{ff}".utf8)
    let raw = """
    X-Corral-Inbox: shop\r
    Subject: Invoice\r
    Content-Type: multipart/mixed; boundary="outer"\r
    \r
    preamble\r
    --outer\r
    Content-Type: multipart/alternative; boundary=inner\r
    \r
    --inner\r
    Content-Type: text/plain\r
    \r
    Hello\r
    --inner\r
    Content-Type: text/html\r
    \r
    <p>Hello</p>\r
    --inner--\r
    --outer\r
    Content-Type: application/pdf\r
    Content-Disposition: attachment; filename*=utf-8''R%C3%A4kning%201.pdf\r
    Content-Transfer-Encoding: base64\r
    \r
    \(pdf.base64EncodedString(options: .lineLength64Characters))\r
    --outer\r
    Content-Type: text/plain; name="notes.txt"\r
    Content-Transfer-Encoding: quoted-printable\r
    \r
    caf=C3=A9 and a long=\r
     line\r
    --outer\r
    Content-Type: image/png; name="=?utf-8?B?w7ZsLnBuZw==?="\r
    Content-Disposition: inline\r
    Content-Transfer-Encoding: base64\r
    \r
    iVBORw==\r
    --outer--\r
    epilogue\r

    """
    let files = MailMessage.attachments(Data(raw.utf8))
    #expect(files.map(\.name) == ["Räkning 1.pdf", "notes.txt", "öl.png"])
    #expect(files[0].data == pdf)
    #expect(String(decoding: files[1].data, as: UTF8.self) == "café and a long line")
    #expect(files[2].data == Data([0x89, 0x50, 0x4E, 0x47]))
    #expect(MailMessage.attachments(Data("Subject: plain\r\n\r\nNo parts.\r\n".utf8)).isEmpty)

    // A name that exists gets a number. A path in the name never leaves the folder.
    let first = try CLI.saveAttachment("../a.pdf", Data("1".utf8), in: tmp.path)
    let second = try CLI.saveAttachment("a.pdf", Data("2".utf8), in: tmp.path)
    #expect(first == tmp.path + "/a.pdf" && second == tmp.path + "/a 2.pdf")

    // mail:wait sees only new files, and only for its inbox.
    let mail = tmp.appendingPathComponent("mail")
    try FileManager.default.createDirectory(at: mail, withIntermediateDirectories: true)
    try Data("X-Corral-Inbox: old\r\nSubject: Old\r\n\r\n".utf8).write(to: mail.appendingPathComponent("1-old.eml"))
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) {
        try? Data("X-Corral-Inbox: blog\r\nSubject: Other\r\n\r\n".utf8).write(to: mail.appendingPathComponent("2-a.eml"))
        try? Data("X-Corral-Inbox: shop\r\nSubject: Welcome\r\n\r\n".utf8).write(to: mail.appendingPathComponent("3-b.eml"))
    }
    #expect(try CLI.waitForMail(in: mail, inbox: "shop", timeout: 5).subject == "Welcome")
    #expect(throws: CorralError.self) { try CLI.waitForMail(in: mail, inbox: nil, timeout: 0.3) }

    // WordPress: "Send Mail to Corral" writes a must-use plugin with the site name as the inbox.
    let site = tmp.appendingPathComponent("blog").path
    try FileManager.default.createDirectory(atPath: site + "/wp-content", withIntermediateDirectories: true)
    let file = try Corral(home: tmp.path + "/home").useCorralMail(Site(name: "blog", path: site))
    #expect(file == site + "/wp-content/mu-plugins/corral-mail.php")
    let plugin = try String(contentsOfFile: file, encoding: .utf8)
    #expect(plugin.contains("$mailer->Port = 2525;") && plugin.contains("$mailer->Username = 'blog';") && plugin.contains("PHP_INT_MAX"))
}

@Test func mailListAndLinks() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    for (name, subject) in [("100-a.eml", "Old"), ("200-b.eml", "New")] {
        try "X-Corral-Inbox: shop\r\nSubject: \(subject)\r\n\r\nHi".write(to: tmp.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }
    #expect(MailMessage.all(in: tmp).map(\.subject) == ["New", "Old"]) // newest first
    #expect(MailMessage.all(in: tmp)[0].inbox == "shop")

    // Quoted-printable: a wrapped link and =3D in the query come back whole. Repeats appear once.
    let raw = "Content-Transfer-Encoding: quoted-printable\r\n\r\n<a href=3D\"https://shop.test/verify?id=3D7&amp;sig=3Dab=\r\ncd\">Verify</a> https://shop.test/verify?id=3D7&amp;sig=3Dabcd http://x.test/a."
    #expect(MailMessage.links(raw) == ["https://shop.test/verify?id=7&sig=abcd", "http://x.test/a"]) // &amp; decoded, end-of-sentence dot dropped
}

@Test func wordPressImport() throws {
    #expect(Corral.wpHost("https://shop.example.com:8080/wp") == "shop.example.com:8080")
    #expect(Corral.wpHost("not a url") == nil)

    // A fake wp and php: record each command, answer like the real ones (notices first, the value last).
    var ran: [[String]] = []
    let answers = ["DB_NAME": "wp_shop", "DB_USER": "root", "DB_PASSWORD": "", "DB_HOST": "127.0.0.1", "siteurl": "Deprecated: x\nhttp://shop.se"]
    let summary = try Corral.wpImport(dump: "/d.sql", host: "shop.test") { argv in
        ran.append(argv)
        if argv.contains("php") { return "Imported 3 statements into wp_shop." }
        return answers[argv[argv.count > 3 ? 3 : argv.count - 1]] ?? ""
    }
    #expect(ran.contains { $0.starts(with: ["DB_NAME=wp_shop", "DB_USER=root", "DB_PASSWORD=", "DB_HOST=127.0.0.1", "php"]) && $0.last == "/d.sql" })
    #expect(ran.contains { $0.starts(with: ["wp", "search-replace", "//shop.se", "//shop.test"]) && $0.contains("--skip-columns=guid") })
    #expect(ran.last!.starts(with: ["wp", "search-replace", "http://shop.test", "https://shop.test"]))
    #expect(summary == "Imported 3 statements into wp_shop. Replaced shop.se with shop.test.")
}

@Test func queryRecording() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let c = Corral(home: tmp + "/it's home") // a quote in the path must not break the PHP string
    #expect(!c.fpmConf("8.4").contains("auto_prepend_file"))
    c.config.queries = true
    #expect(c.fpmConf("8.4").contains("php_value[auto_prepend_file] = \"\(c.queriesScript)\""))
    #expect(c.queriesPHP.contains("$log = '\(tmp)/it\\'s home/logs/queries.jsonl';"))

    let log = """
    {"time":1,"method":"GET","url":"shop.test/","status":200,"queries":[{"sql":"select * from users where id = ? and name = ?","bindings":["7","O'Brien"],"ms":1.5,"caller":"/app/Http/Home.php:12"}]}
    {"time":2,"method":"GET","url":"shop.test/list","queries":[{"sql":"select 1","ms":0.5},{"sql":"select 1","ms":0.5},{"sql":"select 2","ms":1}]}
    {"time":3,"meth
    """
    let requests = Corral.queryRequests(log)
    #expect(requests.map(\.url) == ["shop.test/list", "shop.test/"]) // newest first, the half-written line is skipped
    #expect(requests[0].repeated == 1 && requests[0].totalMs == 2)
    #expect(requests[1].queries[0].filled == "select * from users where id = 7 and name = 'O''Brien'")

    // HTTP calls, cache events and jobs come in the same line. A request can have them without queries.
    let more = Corral.queryRequests(#"{"time":4,"method":"GET","url":"shop.test/pay","queries":[],"http":[{"method":"POST","url":"https://api.test/charge","status":201,"ms":120.5},{"method":"GET","url":"http://127.0.0.1:9/","status":null,"error":"Connection failed"}],"cache":[{"op":"hit","key":"a"},{"op":"miss","key":"b"},{"op":"hit","key":"a"}],"jobs":[{"event":"queued","job":"App\\Jobs\\Mail","queue":"database"}]}"#)
    #expect(more.count == 1 && more[0].http?.count == 2 && more[0].http?[1].status == nil)
    #expect(more[0].counts == "2 HTTP · 3 cache (2 hits) · 1 job")
    #expect(more[0].jobs?.first?.job == "App\\Jobs\\Mail")
    // A wp-config.php value wins. WP-CLI commands do not save queries: search-replace runs one for each row.
    #expect(c.queriesPHP.contains("if ($cli === null && !$owns && !defined('SAVEQUERIES')) define('SAVEQUERIES', true);"))
    #expect(c.queriesPHP.contains("Illuminate\\Http\\Client\\Events\\ResponseReceived") && c.queriesPHP.contains("['wp_filter']['http_api_debug']"))
}

@Test func xdebugProfiler() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? fm.removeItem(atPath: tmp) }
    let c = Corral(home: tmp)
    c.config.xdebug.enabled = true
    let plain = c.debugArgs("/x/php-fpm")
    #expect(plain.contains("xdebug.mode=debug,develop") && plain.contains("xdebug.start_with_request=yes") && !plain.contains { $0.hasPrefix("xdebug.output_dir") })

    c.config.xdebug.profile = true
    let args = c.debugArgs("/x/php-fpm")
    #expect(args.contains("xdebug.mode=debug,develop,profile")) // added once, also when the mode has it already
    #expect(args.contains("xdebug.start_with_request=trigger") && args.contains("xdebug.output_dir=\(tmp)/profiles"))
    c.config.xdebug.mode = "profile"
    #expect(c.debugArgs("/x/php-fpm").contains("xdebug.mode=profile"))

    // Cleanup: older than 7 days goes, then the oldest files above the size limit.
    try c.mkdirs(c.profilesDir)
    let now = Date()
    for (name, age, size) in [("1.1.shop_test_old", 8.0, 10), ("2.2.shop_test_a", 1.0, 600), ("3.3.shop_test_b", 0.5, 600), ("4.4.shop_test__orders_5", 0.1, 100)] {
        let path = c.profilesDir + "/cachegrind.out." + name
        fm.createFile(atPath: path, contents: Data(count: size))
        try fm.setAttributes([.modificationDate: now.addingTimeInterval(-age * 86400)], ofItemAtPath: path)
    }
    #expect(c.profiles().first?.label == "shop_test__orders_5")
    #expect(c.cleanProfiles(maxBytes: 1000, now: now) == 2) // the 8-day-old file, and "a", which no longer fits
    #expect(c.profiles().map(\.label) == ["shop_test__orders_5", "shop_test_b"])
}

@Test func wordPressDefaults() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)

    let plain = CLI.wpSetupSteps(name: "shop", host: "shop.test", dir: tmp)
    #expect(plain.contains { $0.contains("--admin_user=admin") && $0.contains("--admin_email=admin@shop.test") })

    var wp = WordPressDefaults()
    (wp.adminUser, wp.adminPassword, wp.adminEmail, wp.locale, wp.tablePrefix) = ("dev", "secret", "dev@example.com", "sv_SE", "sh_")
    #expect(wp.problem == nil)
    let steps = CLI.wpSetupSteps(name: "shop", host: "shop.test", dir: tmp, wp: wp)
    #expect(steps.contains(["wp", "core", "download", "--skip-content", "--locale=sv_SE"]))
    #expect(steps.contains { $0.contains("--dbprefix=sh_") && $0.contains("--locale=sv_SE") && $0.contains("--dbname=wp_shop") }) // the database name keeps wp_
    #expect(steps.contains { $0.contains("--admin_user=dev") && $0.contains("--admin_password=secret") && $0.contains("--admin_email=dev@example.com") && $0.contains("--locale=sv_SE") }) // install sets WPLANG

    // A config.json without the key, or with only some values, keeps the defaults for the rest.
    let old = try JSONDecoder().decode(Config.self, from: Data(#"{"tld":"test","wordpress":{"locale":"de_DE"}}"#.utf8))
    #expect(old.wordpress.locale == "de_DE" && old.wordpress.adminUser == "admin" && old.wordpress.tablePrefix == "wp_")

    for bad in [("prefix", "wp-"), ("locale", "Swedish"), ("email", "nope")] {
        var x = WordPressDefaults()
        switch bad.0 { case "prefix": x.tablePrefix = bad.1; case "locale": x.locale = bad.1; default: x.adminEmail = bad.1 }
        #expect(x.problem != nil)
    }
}

@Test func herdUninstall() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? fm.removeItem(atPath: tmp) }
    let home = tmp + "/home", root = tmp + "/root", herd = home + "/Library/Application Support/Herd"

    // Shell files: Herd's lines go. Another nvm install keeps its loader line.
    let zshrc = """
    export PATH="/opt/homebrew/bin:$PATH"
    # Herd injected PHP binary.
    export PATH="\(herd)/bin/":$PATH
    # Herd injected PHP 8.4 configuration.
    export HERD_PHP_84_INI_SCAN_DIR="\(herd)/config/php/84/"
    # Herd injected NVM configuration
    export NVM_DIR="\(herd)/config/nvm"
    [ -s "$NVM_DIR/nvm.sh" ] && \\. "$NVM_DIR/nvm.sh"  # This loads nvm
    [[ -f "/Applications/Herd.app/Contents/Resources/config/shell/zshrc.zsh" ]] && builtin source "/Applications/Herd.app/Contents/Resources/config/shell/zshrc.zsh"
    export NVM_DIR="$HOME/.nvm"
    [ -s "$NVM_DIR/nvm.sh" ] && \\. "$NVM_DIR/nvm.sh"  # This loads nvm
    alias phplog='cursor "\(herd)/Log/php-fpm.log"'
    """
    #expect(Corral.withoutHerdLines(zshrc, home: home) == """
    export PATH="/opt/homebrew/bin:$PATH"
    export NVM_DIR="$HOME/.nvm"
    [ -s "$NVM_DIR/nvm.sh" ] && \\. "$NVM_DIR/nvm.sh"  # This loads nvm
    alias phplog='cursor "\(herd)/Log/php-fpm.log"'
    """) // the user's own alias stays, even though it names Herd's folder

    #expect(Corral.herdUninstallPlan(home: home, root: root).isEmpty) // no Herd: nothing to do

    for dir in [herd + "/config/services/mysql", herd + "/config/nvm/versions/node/v22.1.0", herd + "/config/nvm/versions/node/v9.0.0",
                root + "/Applications/Herd.app", root + "/Library/PrivilegedHelperTools", root + "/etc/resolver"] {
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    }
    fm.createFile(atPath: herd + "/config/services/mysql/ibdata1", contents: Data(count: 4096))
    fm.createFile(atPath: root + Corral.herdHelper, contents: nil)
    try zshrc.write(toFile: home + "/.zshrc", atomically: true, encoding: .utf8)
    try "nameserver 127.0.0.1\nport 53535\n".write(toFile: root + "/etc/resolver/test", atomically: true, encoding: .utf8) // Corral's

    var plan = Corral.herdUninstallPlan(home: home, root: root)
    #expect(plan.app == root + "/Applications/Herd.app" && plan.support == herd)
    #expect(plan.services?.path == herd + "/config/services" && plan.services!.size > 0)
    #expect(plan.nodeVersions == ["v9.0.0", "v22.1.0"])
    #expect(plan.nvmTarget == nil) // no nvm.sh: not an nvm folder, nothing to move
    #expect(plan.shellFiles.keys.sorted() == [home + "/.zshrc"])
    #expect(plan.rootFiles == [Corral.herdHelper] && !plan.removesResolver) // Corral's resolver file stays

    let script = Corral.herdUninstallScript(plan, removeCA: false)
    #expect(script.contains("\"\(Corral.herdHelper)\" uninstall") && script.contains("rm -f \"\(Corral.herdHelper)\""))
    #expect(!script.contains("/etc/resolver/test") && !script.contains("delete-certificate"))
    #expect(plan.summary(removeCA: false).contains { $0.contains("Herd Pro service data") })

    try "nameserver 127.0.0.1\n".write(toFile: root + "/etc/resolver/test", atomically: true, encoding: .utf8) // Herd's
    plan = Corral.herdUninstallPlan(home: home, root: root)
    plan.valetCA = true
    #expect(plan.removesResolver)
    let withCA = Corral.herdUninstallScript(plan, removeCA: true)
    #expect(withCA.contains("rm -f /etc/resolver/test") && withCA.contains("delete-certificate -c \"Laravel Valet CA Self Signed CN\""))
}

@Test func editorDetection() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let c = Corral(home: tmp)
    try c.mkdirs(c.run)

    // A listener on a free port stands in for the editor.
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); addr.sin_family = sa_family_t(AF_INET); addr.sin_addr.s_addr = inet_addr("127.0.0.1")
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, len) + getsockname(fd, $0, &len) } }
    #expect(listen(fd, 1) == 0)
    c.config.xdebug.clientPort = Int(UInt16(bigEndian: addr.sin_port))

    #expect(!c.updateEditorFlag()) // the pool is off: no flag
    c.config.xdebug.enabled = true
    #expect(c.editorListens && c.updateEditorFlag() && FileManager.default.fileExists(atPath: c.editorFlag))
    #expect(!c.updateEditorFlag()) // no change
    c.config.xdebug.clientHost = "192.168.1.5" // a remote editor is never detected
    #expect(c.updateEditorFlag() && !FileManager.default.fileExists(atPath: c.editorFlag))
    c.config.xdebug.clientHost = "127.0.0.1"
    close(fd)
    #expect(!c.editorListens && !c.updateEditorFlag())
}

@Test func herdNodeMovesToNvm() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? fm.removeItem(atPath: tmp) }
    let home = tmp + "/home", nvm = home + "/Library/Application Support/Herd/config/nvm"
    for dir in ["/v22.1.0/lib/node_modules/npm", "/v22.1.0/lib/node_modules/@scope/pkg", "/v24.0.0/lib/node_modules/tool"] {
        try fm.createDirectory(atPath: nvm + "/versions/node" + dir, withIntermediateDirectories: true)
    }
    fm.createFile(atPath: nvm + "/nvm.sh", contents: nil)
    let zshrc = """
    # Herd injected NVM configuration
    export NVM_DIR="\(nvm)"
    [ -s "$NVM_DIR/nvm.sh" ] && \\. "$NVM_DIR/nvm.sh"  # This loads nvm
    [[ -f "/Applications/Herd.app/Contents/Resources/config/shell/zshrc.zsh" ]] && builtin source "/Applications/Herd.app/Contents/Resources/config/shell/zshrc.zsh"
    alias ll='ls -l'
    """
    try zshrc.write(toFile: home + "/.zshrc", atomically: true, encoding: .utf8)
    try "export PATH=\"$HOME/bin:$PATH\"\n".write(toFile: home + "/.bashrc", atomically: true, encoding: .utf8) // no Herd lines

    let plan = Corral.herdUninstallPlan(home: home, root: tmp + "/root")
    #expect(plan.nvmTarget == home + "/.nvm")
    #expect(plan.globalPackages == ["@scope/pkg", "tool"]) // npm comes with Node
    let new = try #require(plan.shellFiles[home + "/.zshrc"])
    #expect(new.hasPrefix("alias ll='ls -l'\n# nvm and Node.js, moved from Herd by Corral\nexport NVM_DIR=\"$HOME/.nvm\"\n"))
    #expect(new.contains("add-zsh-hook chpwd load-nvmrc")) // Herd's zsh file switched Node with .nvmrc, so this does too
    #expect(plan.shellFiles[home + "/.bashrc"] == nil)
    #expect(plan.summary(removeCA: false).contains { $0.hasPrefix("Move Herd's nvm with Node.js v22.1.0, v24.0.0, with the global npm packages @scope/pkg, tool to") })

    try fm.createDirectory(atPath: home + "/.nvm", withIntermediateDirectories: true) // the user has nvm already: never overwrite it
    let kept = Corral.herdUninstallPlan(home: home, root: tmp + "/root")
    #expect(kept.nvmTarget == nil && !(kept.shellFiles[home + "/.zshrc"] ?? "").contains("moved from Herd"))
}

@Test func siteKinds() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? fm.removeItem(atPath: tmp) }
    let sites: [(String, [String: String], Snapshot.Kind)] = [
        ("laravel", ["artisan": "", "package.json": #"{"devDependencies": {"vite": "6"}}"#], .laravel),
        ("payload", ["package.json": #"{"dependencies": {"@payloadcms/next": "3.90.1", "next": "15"}}"#], .payload),
        ("next", ["package.json": #"{"dependencies": {"next": "15", "react": "19"}}"#], .next),
        ("tauri", ["package.json": #"{"dependencies": {"@tauri-apps/api": "2"}}"#], .tauri),
        ("swift", ["App.xcodeproj/project.pbxproj": ""], .swift),
        ("rust", ["Cargo.toml": ""], .rust),
        ("plugin", ["package.json": "{}", "composer.json": "{}"], .php),
        ("express", ["package.json": #"{"dependencies": {"express": "5"}}"#], .node),
        ("static", ["index.html": ""], .html),
        ("empty", [:], .other),
    ]
    for (name, files, kind) in sites {
        try fm.createDirectory(atPath: "\(tmp)/\(name)", withIntermediateDirectories: true)
        for (file, text) in files {
            try fm.createDirectory(atPath: (("\(tmp)/\(name)/\(file)") as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try text.write(toFile: "\(tmp)/\(name)/\(file)", atomically: true, encoding: .utf8)
        }
        #expect(Snapshot.Kind(Site(name: name, path: "\(tmp)/\(name)")) == kind, "\(name)")
    }

    // Versions: the installed one first, else the one the project file asks for.
    let versions: [(String, Snapshot.Kind, [String: String], String?)] = [
        ("wp", .wordpress, ["wp-includes/version.php": "<?php\n$wp_version = '6.8.1';\n"], "6.8.1"),
        ("bedrock", .wordpress, ["web/wp/wp-includes/version.php": "$wp_version = '6.7';"], "6.7"),
        ("lv", .laravel, ["vendor/laravel/framework/src/Illuminate/Foundation/Application.php": "    const VERSION = '13.17.0';"], "13.17.0"),
        ("lv-new", .laravel, ["composer.json": #"{"require": {"laravel/framework": "^12.0"}}"#], "12.0"),
        ("pl", .payload, ["node_modules/payload/package.json": #"{"name": "payload", "version": "4.0.0-beta.0"}"#], "4.0.0-beta.0"),
        ("pl-new", .payload, ["package.json": #"{"scripts": {"payload": "cross-env payload"}, "devDependencies": {"payload": "^3.85.0"}}"#], "3.85.0"),
        ("bare", .php, [:], nil),
    ]
    for (name, kind, files, version) in versions {
        for (file, text) in files {
            try fm.createDirectory(atPath: (("\(tmp)/\(name)/\(file)") as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try text.write(toFile: "\(tmp)/\(name)/\(file)", atomically: true, encoding: .utf8)
        }
        #expect(kind.version(at: "\(tmp)/\(name)") == version, "\(name)")
    }
}

@Test func jsonOutput() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    try FileManager.default.createDirectory(atPath: tmp + "/blog", withIntermediateDirectories: true)
    let c = Corral(home: tmp + "/home")
    c.config.links = ["blog": tmp + "/blog"]
    c.config.proxies = ["api": "http://127.0.0.1:5173"]
    c.config.secured = ["api"]
    let app = PortlessApp(host: "shop.localhost", port: 4000, isAlias: false, url: URL(string: "https://shop.localhost")!)
    let records = CLI.siteRecords(c, portless: [app])
    let byName = Dictionary(uniqueKeysWithValues: records.map { ($0["name"] as! String, $0) })
    #expect(byName["blog"]?["kind"] as? String == "php" && byName["blog"]?["path"] as? String == tmp + "/blog")
    #expect(byName["blog"]?["secured"] as? Bool == false && byName["blog"]?["url"] as? String == "http://blog.test")
    #expect(byName["api"]?["kind"] as? String == "proxy" && byName["api"]?["proxy"] as? String == "http://127.0.0.1:5173")
    #expect(byName["shop.localhost"]?["port"] as? Int == 4000)
    let text = CLI.jsonText(records) // must not throw on NSNull (no PHP installed)
    #expect(text.contains("\"url\" : \"https://api.test\"")) // slashes not escaped
    #expect(CLI.securedRecords(c, renewed: ["api"]).first?["host"] as? String == "api.test")
}

@Test func phpCommandForSite() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let c = Corral(home: tmp + "/home")
    #expect(throws: CorralError.self) { try c.phpCommand(for: nil) } // no PHP installed
    for v in ["8.4", "8.5"] {
        try FileManager.default.createDirectory(atPath: "\(c.phpDir)/\(v)", withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: "\(c.phpDir)/\(v)/php-fpm", contents: nil, attributes: [.posixPermissions: 0o755])
    }
    try FileManager.default.createDirectory(atPath: tmp + "/shop/app/Models", withIntermediateDirectories: true)
    try #"{"php": {"memory_limit": "2G"}}"#.write(toFile: tmp + "/shop/.corral.json", atomically: true, encoding: .utf8)
    c.config.links = ["shop": tmp + "/shop"]
    c.config.isolated = ["shop": "8.4"]

    let site = try #require(c.site(containing: tmp + "/shop/app/Models")) // also from a subfolder
    #expect(site.name == "shop" && c.site(containing: tmp + "/shopping") == nil)
    let cmd = try c.phpCommand(for: site)
    #expect(cmd[0] == "\(c.phpDir)/8.4/php" && cmd.contains("memory_limit=2G"))
    #expect(try c.phpCommand(for: nil)[0] == "\(c.phpDir)/8.5/php") // global: the newest
    #expect(throws: CorralError.self) { try c.phpCommand(for: site, xdebug: []) } // this build has no xdebug.so
    FileManager.default.createFile(atPath: "\(c.phpDir)/8.4/xdebug.so", contents: nil)
    let debug = try c.phpCommand(for: site, xdebug: ["xdebug.mode=coverage"])
    #expect(debug.suffix(4) == ["-d", "zend_extension=\(c.phpDir)/8.4/xdebug.so", "-d", "xdebug.mode=coverage"])
}

@Test func siteDatabaseName() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    for dir in ["shop", "blog/wp-content", "crm.pigment"] { try FileManager.default.createDirectory(atPath: "\(tmp)/\(dir)", withIntermediateDirectories: true) }
    try "APP_NAME=Shop\nDB_DATABASE=\"shop_local\" # comment\n".write(toFile: tmp + "/shop/.env", atomically: true, encoding: .utf8)
    try "<?php\ndefine( 'DB_NAME', 'blog_db' );\n".write(toFile: tmp + "/blog/wp-config.php", atomically: true, encoding: .utf8)
    #expect(CLI.siteDatabase(Site(name: "shop", path: tmp + "/shop")) == "shop_local")
    #expect(CLI.siteDatabase(Site(name: "blog", path: tmp + "/blog")) == "blog_db")
    #expect(CLI.siteDatabase(Site(name: "crm.pigment", path: tmp + "/crm.pigment")) == "crm_pigment") // the name laravel:setup gives
    try FileManager.default.removeItem(atPath: tmp + "/blog/wp-config.php")
    #expect(CLI.siteDatabase(Site(name: "blog", path: tmp + "/blog")) == "wp_blog") // the name wp:setup gives

    let c = Corral(home: tmp + "/home")
    c.config.links = ["shop": tmp + "/shop"]
    #expect(try CLI.databaseName(c, nil, tmp + "/shop") == "shop_local")
    #expect(try CLI.databaseName(c, "other", tmp) == "other")
    #expect(throws: CorralError.self) { try CLI.databaseName(c, nil, tmp) }
    let cmd = CLI.database(["php"], MySQLSettings(), "drop", "a`b")
    #expect(cmd.suffix(3) == ["--", "drop", "a`b"]) // the name is an argument, never part of the code
}

@Test func shareCommands() {
    #expect(CLI.shareCommand("cloudflared", host: "shop.test", port: 5000) == ["cloudflared", "tunnel", "--url", "http://127.0.0.2:5000"])
    #expect(CLI.shareCommand("ngrok", host: "shop.test", port: 5000) == ["ngrok", "http", "http://127.0.0.2:5000"])
    #expect(CLI.shareCommand("expose", host: "shop.test", port: 5000) == ["expose", "share", "http://shop.test:5000", "--dns=127.0.0.1:53535"])
    let conf = CLI.shareConf(hosts: ["shop.test", "shop.internal"], secured: true, port: 5000, loopback: "127.0.0.2")
    #expect(conf.contains("proxy_pass https://127.0.0.2;") && conf.contains("proxy_ssl_name shop.test;"))
    #expect(conf.contains("sub_filter 'http://shop.internal' 'https://$public';") && conf.contains(#"sub_filter '\/\/shop.test' '\/\/$public';"#))
    #expect(CLI.shareConf(hosts: ["shop.test"], secured: false, port: 1, loopback: "10.0.0.9").contains("proxy_pass http://10.0.0.9;"))
}

@Test func worktreesAsSubdomains() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").resolvingSymlinksInPath().path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let repo = tmp + "/Sites/shop"
    try FileManager.default.createDirectory(atPath: repo, withIntermediateDirectories: true)
    let git = { (args: [String]) in _ = try Corral.sh("/usr/bin/git", ["-C", repo] + args) }
    try git(["init", "-q", "-b", "main"])
    try git(["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "init"])
    try git(["worktree", "add", "-q", "-b", "feature/new.ui", tmp + "/shop-ui"])
    try git(["worktree", "add", "-q", "--detach", tmp + "/shop-hotfix"])
    try git(["worktree", "add", "-q", "-b", "gone", tmp + "/shop-gone"])
    try FileManager.default.removeItem(atPath: tmp + "/shop-gone") // deleted without git worktree remove

    #expect(Set(Corral.worktrees(of: repo).map(\.label)) == ["feature-new-ui", "shop-hotfix"]) // detached: the folder name
    let c = Corral(home: tmp + "/home")
    c.config.parked = [tmp + "/Sites"]
    c.config.secured = ["shop"]
    c.config.isolated = ["shop": "8.4"]
    let byName = Dictionary(uniqueKeysWithValues: c.sites().map { ($0.name, $0) })
    let ui = try #require(byName["feature-new-ui.shop"]) // one level below shop.test: the dot of the branch became a dash
    #expect(ui.path == tmp + "/shop-ui" && ui.parent == "shop" && byName["shop-hotfix.shop"] != nil && byName["gone.shop"] == nil)
    #expect(c.isSecured(ui) && c.url(ui).absoluteString == "https://feature-new-ui.shop.test") // follows the parent
    #expect(c.php(for: ui, ["8.4": "x", "8.5": "y"]) == "8.4")
}

@Test func mcpServer() throws {
    var ran: [[String]] = []
    let run = { (argv: [String]) -> (Int32, String) in ran.append(argv); return (argv.first == "use" ? 1 : 0, "out") }
    let reply = { (m: [String: Any]) in CLI.mcpResponse(m, run: run) }

    #expect(reply(["jsonrpc": "2.0", "method": "notifications/initialized"]) == nil) // no id: a notification gets no answer
    let initialize = try #require(reply(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2025-03-26"]])?["result"] as? [String: Any])
    #expect(initialize["protocolVersion"] as? String == "2025-03-26")
    let tools = try #require((reply(["id": 2, "method": "tools/list"])?["result"] as? [String: Any])?["tools"] as? [[String: Any]])
    #expect(tools.count == CLI.mcpTools.count && !tools.contains { ["db_drop", "uninstall", "tinker"].contains($0["name"] as? String) })
    #expect(try JSONSerialization.data(withJSONObject: tools).count > 0) // valid JSON for the client

    let call = { (name: String, args: [String: Any]) in reply(["id": "c", "method": "tools/call", "params": ["name": name, "arguments": args]])?["result"] as? [String: Any] }
    #expect(call("isolate", ["version": "8.4", "site": "shop"])?["isError"] as? Bool == false)
    #expect(call("queries", ["count": 3]) != nil)
    #expect(call("secure", [:]) != nil)
    #expect(ran == [["isolate", "8.4", "shop"], ["queries:list", "3"], ["secure"]])
    #expect(call("use_php", ["version": "9.9"])?["isError"] as? Bool == true) // a failed command is a tool error
    #expect(call("isolate", ["site": "shop"])?["isError"] as? Bool == true && ran.count == 4) // missing version: nothing runs
    #expect(reply(["id": 9, "method": "tools/call", "params": ["name": "uninstall"]])?["error"] != nil)
    #expect(reply(["id": 10, "method": "resources/list"])?["error"] != nil)
}

@Test func envFileHelpers() {
    let env = "APP_NAME=\"My Shop\"\n# DB_HOST=old\nDB_HOST=127.0.0.1 # local\nAPP_KEY='base64:abc=='\nAPP_NAME=Later\n\nEMPTY=\n"
    let values = Corral.envValues(env)
    #expect(values.map(\.key) == ["APP_NAME", "DB_HOST", "APP_KEY", "APP_NAME", "EMPTY"]) // comments skipped
    #expect(values.first { $0.key == "DB_HOST" }?.value == "127.0.0.1") // comment after the value goes
    #expect(values.first { $0.key == "APP_KEY" }?.value == "base64:abc==") // = inside a value stays
    #expect(values.last { $0.key == "APP_NAME" }?.value == "Later") // the later line wins
    #expect(Corral.unsetEnv(env, "APP_NAME") == "# DB_HOST=old\nDB_HOST=127.0.0.1 # local\nAPP_KEY='base64:abc=='\n\nEMPTY=\n")
    #expect(Corral.unsetEnv(env, "DB") == env) // only the whole key
    #expect(Corral.envQuote("simple") == "simple")
    #expect(Corral.envQuote("two words") == "\"two words\"")
    #expect(Corral.envQuote(#"say "hi" \ #1"#) == #""say \"hi\" \\ #1""#)
    let set = Corral.setEnv(env, "NEW_KEY", Corral.envQuote("a b"))
    #expect(Corral.envValues(set).last { $0.key == "NEW_KEY" }?.value == "a b") // round trip
    let tricky = #"say "hi" \ #1"#
    #expect(Corral.envValues("K=" + Corral.envQuote(tricky)).first?.value == tricky) // escapes round trip
}

@Test func mailFormatsAndFilters() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmp) }
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    let eml = """
    From: Shop <shop@example.com>\r
    To: Ann <ann@example.com>\r
    Subject: Verify your email\r
    X-Corral-Inbox: shop\r
    Content-Type: multipart/mixed; boundary="b1"\r
    \r
    --b1\r
    Content-Type: multipart/alternative; boundary="b2"\r
    \r
    --b2\r
    Content-Type: text/plain; charset=utf-8\r
    Content-Transfer-Encoding: quoted-printable\r
    \r
    Gr=C3=BC=C3=9Fe, click https://shop.test/verify?id=1\r
    --b2\r
    Content-Type: text/html; charset=utf-8\r
    \r
    <p><a href="https://shop.test/verify?id=1&amp;x=2">Verify</a></p>\r
    --b2--\r
    --b1\r
    Content-Type: application/pdf; name="invoice.pdf"\r
    Content-Transfer-Encoding: base64\r
    \r
    JVBERg==\r
    --b1--\r
    """
    let file = tmp.appendingPathComponent("1795000000000-a.eml")
    try eml.write(to: file, atomically: true, encoding: .utf8)
    let raw = try Data(contentsOf: file)
    #expect(MailMessage.body(raw, type: "text/plain")?.hasPrefix("Grüße, click") == true) // quoted-printable, UTF-8
    #expect(MailMessage.body(raw, type: "text/html")?.contains("<a href") == true)
    #expect(MailMessage.attachments(raw).map(\.name) == ["invoice.pdf"]) // the text parts are not attachments

    let m = MailMessage(url: file)
    #expect(m.matches(["to": "ANN@", "subject": "verify"]) && !m.matches(["from": "bank"]))
    let json = try #require(try JSONSerialization.jsonObject(with: Data(CLI.mailText(m, format: "json").utf8)) as? [String: Any])
    #expect(json["subject"] as? String == "Verify your email" && json["inbox"] as? String == "shop")
    #expect((json["attachments"] as? [[String: Any]])?.first?["size"] as? Int == 4)
    #expect((json["links"] as? [String])?.contains("https://shop.test/verify?id=1&x=2") == true)
    #expect(throws: CorralError.self) { try CLI.mailText(m, format: "pdf") }

    let opts = try CLI.options(["shop", "--to=ann", "--subject", "Verify me", "2"], ["to", "subject"])
    #expect(opts.rest == ["shop", "2"] && opts.values == ["to": "ann", "subject": "Verify me"])
    #expect(throws: CorralError.self) { try CLI.options(["--subject"], ["subject"]) } // no value
    #expect(throws: CorralError.self) { try CLI.options(["--size", "1"], ["subject"]) } // unknown option
    #expect(throws: CorralError.self) { try CLI.options(["--"], ["subject"]) } // a bare --: an error, not a crash
}

@Test func frameworkRules() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let fm = FileManager.default
    let make = { (name: String, files: [String]) throws -> Site in
        for f in files {
            let path = "\(tmp)/\(name)/\(f)"
            try fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            if !f.hasSuffix("/") { fm.createFile(atPath: path, contents: Data()) }
        }
        return Site(name: name, path: "\(tmp)/\(name)")
    }
    let magento = try make("shop", ["bin/magento", "pub/index.php", "public/"]) // pub wins for Magento
    let statamic = try make("blog", ["please", "public/index.php"])
    let craft = try make("craft", ["craft", "web/index.php"])
    let joomla = try make("joomla", ["index.php", "configuration.php"])
    let laravel = try make("app", ["artisan", "public/index.php", "pub/"]) // pub/ alone means nothing
    #expect(magento.docroot.hasSuffix("/shop/pub") && statamic.docroot.hasSuffix("/blog/public"))
    #expect(craft.docroot.hasSuffix("/craft/web") && joomla.docroot.hasSuffix("/joomla") && laravel.docroot.hasSuffix("/app/public"))

    let c = Corral(home: tmp + "/home")
    let conf = c.nginxConf(sites: [magento, statamic, laravel], installed: ["8.4": "/x"])
    let block = { (name: String) in conf.components(separatedBy: "server_name ").first { $0.hasPrefix("\(name).test ") } ?? "" }
    #expect(block("shop").contains("rewrite ^/static/version\\d*/(.*)$ /static/$1 last;") && block("shop").contains("/get.php$is_args$args"))
    #expect(!block("app").contains("/static.php") && !block("blog").contains("/get.php"))
    #expect(block("blog").contains("try_files /static${uri}_$args.html $uri $uri/ /index.php?$query_string;"))
    #expect(block("app").contains("location / { try_files $uri $uri/ /index.php?$query_string; }"))
    // PATH_INFO for every PHP site: /update.php/selection, /index.php/admin
    #expect(block("app").contains("location ~ [^/]\\.php(/|$) {") && block("app").contains("fastcgi_param PATH_INFO $path_info;"))
}

@Test func queryAnalysis() throws {
    #expect(QueryRequest.shape("SELECT * FROM wp_2_posts WHERE ID = 12 AND name = 'it''s' AND x IN (1, 2,3)")
        == "SELECT * FROM wp_2_posts WHERE ID = ? AND name = ? AND x IN (?)") // table names with digits stay
    #expect(QueryRequest.shape("select * from users where id = ? and id in (?, ?)") == "select * from users where id = ? and id in (?)")

    func q(_ sql: String, _ ms: Double = 1, _ bindings: [String?]? = nil) -> String {
        let b = bindings.map { ",\"bindings\":" + String(decoding: try! JSONSerialization.data(withJSONObject: $0.map { $0 ?? NSNull() as Any }), as: UTF8.self) } ?? ""
        return "{\"sql\":\"\(sql)\",\"ms\":\(ms),\"caller\":\"App\\\\Post\"\(b)}"
    }
    let loop = (1...6).map { q("select * from comments where post_id = ?", 2, ["\($0)"]) } // Laravel: values in bindings
    let wp = (1...5).map { q("SELECT meta_value FROM wp_postmeta WHERE post_id = \($0)") } // WordPress: values in the SQL
    let same = (1...7).map { _ in q("select * from settings") } // one query again and again: duplicate, not N+1
    let line = "{\"time\":1,\"method\":\"GET\",\"url\":\"shop.test/\",\"status\":200,\"queries\":[\((loop + wp + same + [q("select sleep(1)", 250)]).joined(separator: ","))],"
        + "\"http\":[{\"method\":\"GET\",\"url\":\"https://api.example.com\",\"status\":200,\"ms\":1500}]}"
    let r = try #require(Corral.queryRequests(line).first)
    let found = r.findings()
    #expect(found.first { $0.kind == "n+1" && $0.text == "select * from comments where post_id = ?" }?.count == 6)
    #expect(found.first { $0.kind == "n+1" && $0.text.hasPrefix("SELECT meta_value") }?.count == 5)
    #expect(found.first { $0.kind == "duplicate" }?.text == "select * from settings" && found.filter { $0.kind == "duplicate" }.count == 1)
    #expect(!found.contains { $0.kind == "n+1" && $0.text == "select * from settings" })
    #expect(found.first?.kind == "slow http" && found.contains { $0.kind == "slow query" && $0.ms == 250 }) // slowest first
    #expect(try JSONSerialization.data(withJSONObject: found.map(\.json)).count > 0)
    let control = ["START TRANSACTION", "COMMIT", "SELECT FOUND_ROWS()", "SELECT FOUND_ROWS()", "set names utf8mb4", "COMMIT", "START TRANSACTION"].map { q($0) }
    let clean = try #require(Corral.queryRequests("{\"time\":1,\"method\":\"GET\",\"url\":\"a\",\"queries\":[\((control + [q("select 1")]).joined(separator: ","))]}").first)
    #expect(clean.findings().isEmpty)
}

@Test func projectFile() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? fm.removeItem(atPath: tmp) }
    let c = Corral(home: tmp + "/home")
    try c.mkdirs(c.phpDir + "/8.4")
    for bin in ["php", "php-fpm"] {
        fm.createFile(atPath: "\(c.phpDir)/8.4/\(bin)", contents: Data("#!/bin/sh\n".utf8))
        chmod("\(c.phpDir)/8.4/\(bin)", 0o755)
    }
    let dir = tmp + "/shop"
    try c.mkdirs(dir)
    try #"{"root": "dist", "mine": 1}"#.write(toFile: dir + "/.corral.json", atomically: true, encoding: .utf8)
    try "APP_NAME=Shop\nDB_DATABASE=shop_db\n".write(toFile: dir + "/.env", atomically: true, encoding: .utf8)
    let text = try CLI.projectFile(c, Site(name: "shop", path: dir))
    #expect(text == """
    {
      "database" : "shop_db",
      "mine" : 1,
      "phpVersion" : "8.4",
      "root" : "dist",
      "secure" : false
    }

    """)
    // What `link` reads on a clone.
    try text.write(toFile: dir + "/.corral.json", atomically: true, encoding: .utf8)
    let project = Site(name: "shop", path: dir).overrides
    #expect(project.phpVersion == "8.4" && project.secure == false && project.database == "shop_db" && project.root == "dist")
    // A clone has no .env: the database in the file stays. A SQLite path is not a MySQL database.
    try fm.removeItem(atPath: dir + "/.env")
    #expect(try CLI.projectFile(c, Site(name: "shop", path: dir)).contains(#""database" : "shop_db""#))
    try "DB_DATABASE=database/database.sqlite\n".write(toFile: dir + "/.env", atomically: true, encoding: .utf8)
    #expect(try CLI.projectFile(c, Site(name: "shop", path: dir)).contains(#""database" : "shop_db""#))
    // An invalid file is an error, not a new file.
    try "{".write(toFile: dir + "/.corral.json", atomically: true, encoding: .utf8)
    #expect(throws: CorralError.self) { try CLI.projectFile(c, Site(name: "shop", path: dir)) }
}

@Test func devServers() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    let c = Corral(home: tmp + "/home")
    defer { c.stopAllDev(); try? fm.removeItem(atPath: tmp) }
    try c.mkdirs(tmp + "/sites/shop")
    try c.mkdirs(tmp + "/sites/blog")
    try #"{"dev": "echo started; sleep 60"}"#.write(toFile: tmp + "/sites/shop/.corral.json", atomically: true, encoding: .utf8)
    c.config.parked = [tmp + "/sites"]
    let shop = try c.site(named: "shop"), blog = try c.site(named: "blog")

    // The mode: global, or the site's own. An unknown value in config.json keeps the default.
    #expect(c.devStart(shop) == .manual && !c.watchesVisits(shop))
    c.config.devStart = .visit
    #expect(c.watchesVisits(shop) && !c.watchesVisits(blog)) // blog has no dev command
    c.config.devStartSites["shop"] = .corral
    #expect(c.devStart(shop) == .corral)
    let config = try JSONDecoder().decode(Config.self, from: Data(#"{"devStart": "sometimes", "devStartSites": {"shop": "visit"}}"#.utf8))
    #expect(config.devStart == .manual && config.devStartSites == ["shop": .visit])

    // nginx logs the requests of a site in visit mode only.
    c.config.devStartSites = [:]
    let conf = c.nginxConf(sites: c.sites(), installed: [:])
    #expect(conf.contains("access_log \"\(c.devVisits("shop"))\" corral_visit;") && !conf.contains(c.devVisits("blog")))

    #expect(throws: CorralError.self) { try c.startDev(blog) }
    try c.startDev(shop)
    #expect(c.isDevRunning("shop"))
    // The output goes to the log. The login shell takes a moment to start.
    let output = { (try? String(contentsOfFile: c.devLog("shop"), encoding: .utf8)) ?? "" }
    for _ in 0..<50 where !output().contains("started") { usleep(100_000) }
    #expect(output().contains("started"))
    try c.startDev(shop) // runs once
    #expect(try String(contentsOfFile: c.devPid("shop"), encoding: .utf8).split(separator: "\n").count == 1)
    // A manual start counts as a visit: the idle time starts now.
    #expect(!c.devTick() && c.isDevRunning("shop"))
    // A request: the file empties, the server runs on.
    try "1.0\n".write(toFile: c.devVisits("shop"), atomically: false, encoding: .utf8)
    c.devTick()
    let size = try fm.attributesOfItem(atPath: c.devVisits("shop"))[.size] as? Int
    #expect(c.isDevRunning("shop") && size == 0)
    // No request for longer than devIdle: it stops.
    #expect(c.devTick(now: Date().addingTimeInterval(Corral.devIdle + 60)))
    #expect(!c.isDevRunning("shop") && !fm.fileExists(atPath: c.devPid("shop")))
    // A request starts it again.
    try "2.0\n".write(toFile: c.devVisits("shop"), atomically: false, encoding: .utf8)
    #expect(c.devTick() && c.isDevRunning("shop"))
    // stop() stops it, a restart does not.
    c.stop(devServers: false)
    #expect(c.isDevRunning("shop"))
    c.stop()
    #expect(!c.isDevRunning("shop"))
}

@Test func siteThroughSymlink() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? fm.removeItem(atPath: tmp) }
    let c = Corral(home: tmp + "/home")
    try c.mkdirs(tmp + "/real/shop/app")
    try fm.createSymbolicLink(atPath: tmp + "/link", withDestinationPath: tmp + "/real")
    // Parked through the link, asked with the real path (what getcwd gives), and the other way.
    c.config.parked = [tmp + "/link"]
    #expect(c.site(containing: tmp + "/real/shop/app")?.name == "shop")
    c.config.parked = [tmp + "/real"]
    #expect(c.site(containing: tmp + "/link/shop")?.name == "shop")
    #expect(c.site(containing: tmp + "/real/shopping") == nil)
}

@Test func commandListMatchesTheCLI() throws {
    // Every command of CLI.run has a row, and every row names a real command. laravel:update is in the tools:update row.
    let source = try String(contentsOfFile: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../Sources/Corral/CLI.swift").standardized.path, encoding: .utf8)
    let handled = Set(source.matches(of: /\n            case ((?:"[^"]+"(?:, )?)+):/).flatMap { m in
        m.1.matches(of: /"([^"]+)"/).map { String($0.1) }
    })
    let listed = Set(CommandInfo.all.flatMap(\.names))
    #expect(handled.subtracting(listed) == ["laravel:update", "node:bin", "node:shims"]) // the last two are for the scripts in bin/
    #expect(listed.subtracting(handled).isEmpty)

    // Each example runs in the place of its own row, and the help text has every row.
    for c in CommandInfo.all where c.example.hasPrefix("corral ") {
        #expect(CommandInfo.info(for: c.example)?.place == c.place, "\(c.example)")
        #expect(CLI.usage.contains(c.syntax))
    }
    #expect(CommandInfo.info(for: "corral db:drop shop")?.place == .terminal) // it asks a question
    #expect(CommandInfo.info(for: "ls -la") == nil && CommandInfo.name(of: "corral") == "help")
    #expect(CommandInfo.askFirst.isSubset(of: listed))
    #expect(CommandInfo.wrapped("aa bb cc", 5) == ["aa bb", "cc"])
}

@Test func settingsCommandHelpers() throws {
    #expect(try CLI.onOff(nil, "") == nil && CLI.onOff("on", "") == true && CLI.onOff("off", "") == false)
    #expect(throws: CorralError.self) { try CLI.onOff("yes", "") }
    #expect(Corral.iniChange("upload_max_filesize", "1G") == ["upload_max_filesize": "1G", "post_max_size": "1G"])
    #expect(Corral.iniChange("memory_limit", "1G") == ["memory_limit": "1G"])
    #expect(Corral.tldList(" Internal, ,local ") == ["internal", "local"])
    #expect(Corral.domainProblem("test", ["internal"]) == nil && Corral.domainProblem("te st", []) != nil)
}

@Test func commandRunnerReturnsStatusAndOutput() {
    let r = CommandRunner.run("echo out; echo err >&2; exit 3")
    #expect(r.status == 3 && r.output == "out\nerr\n")
    #expect(CommandRunner.path.hasPrefix(Corral().binDir + ":")) // Corral's corral, php and wp come first
}

@Test func linkAppliesProject() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? fm.removeItem(atPath: tmp) }
    let c = Corral(home: tmp + "/home"), dir = tmp + "/shop"
    try c.mkdirs(c.phpDir + "/8.4")
    try c.mkdirs(dir)
    // A stand-in for php: it answers like the database script.
    let php = { (script: String) in
        for bin in ["php", "php-fpm"] {
            fm.createFile(atPath: "\(c.phpDir)/8.4/\(bin)", contents: Data("#!/bin/sh\n\(script)\n".utf8))
            chmod("\(c.phpDir)/8.4/\(bin)", 0o755)
        }
    }
    let project = { (json: String) in try json.write(toFile: dir + "/.corral.json", atomically: true, encoding: .utf8) }
    php("echo 'Created database shop_db.'")

    try project(#"{"phpVersion": "8.4", "secure": false, "database": "shop_db"}"#)
    let linked = try c.link("shop", dir)
    #expect(linked.site.path == dir && c.config.links["shop"] == dir && c.config.isolated["shop"] == "8.4")
    #expect(linked.notes == ["Created database shop_db."])

    // A missing PHP version and a MySQL server that is off are notes. The link stays.
    php("echo 'MySQL: Connection refused' >&2; exit 1")
    try project(#"{"phpVersion": "7.4", "database": "shop_db"}"#)
    let notes = try c.link("other", dir).notes
    #expect(notes.count == 2 && !notes[1].contains("env failed") && notes[0].contains("corral php:install 7.4") && notes[1].contains("Connection refused") && notes[1].contains("corral db:create shop_db"))
    #expect(c.config.links["other"] == dir && c.config.isolated["other"] == nil)

    // No file: nothing to say. An invalid file: an error, and no link.
    try fm.removeItem(atPath: dir + "/.corral.json")
    #expect(try c.link("plain", dir).notes.isEmpty)
    try project("{")
    #expect(throws: CorralError.self) { try c.link("broken", dir) }
    #expect(c.config.links["broken"] == nil)
}

@Test func editorPlaces() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let fm = FileManager.default
    func make(_ path: String, _ text: String = "", tool: Bool = false) throws {
        try fm.createDirectory(atPath: (tmp + "/" + path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: tmp + "/" + path, contents: Data(text.utf8), attributes: [.posixPermissions: tool ? 0o755 : 0o644])
    }
    // Each family of editors has its own command. Insiders names a tool that does not exist, so "code" counts.
    try make("Cursor.app/Contents/Resources/app/product.json", #"{"applicationName": "cursor"}"#)
    try make("Cursor.app/Contents/Resources/app/bin/cursor", tool: true)
    try make("Insiders.app/Contents/Resources/app/product.json", #"{"applicationName": "code-insiders"}"#)
    try make("Insiders.app/Contents/Resources/app/bin/code", tool: true)
    try make("Sublime.app/Contents/SharedSupport/bin/subl", tool: true)
    let command = { (app: String, id: String) in Editor.command(app: URL(fileURLWithPath: "\(tmp)/\(app).app"), id: id, file: "/s/a b.php", line: 7)?.map { $0.replacingOccurrences(of: tmp, with: "") } }
    #expect(command("Cursor", "x") == ["/Cursor.app/Contents/Resources/app/bin/cursor", "--goto", "/s/a b.php:7"])
    #expect(command("Insiders", "x") == ["/Insiders.app/Contents/Resources/app/bin/code", "--goto", "/s/a b.php:7"])
    #expect(command("Sublime", "com.sublimetext.4") == ["/Sublime.app/Contents/SharedSupport/bin/subl", "/s/a b.php:7"])
    #expect(command("PhpStorm", "com.jetbrains.PhpStorm") == ["/usr/bin/open", "-na", "/PhpStorm.app", "--args", "--line", "7", "/s/a b.php"])
    #expect(command("TextEdit", "com.apple.TextEdit") == nil)

    #expect(Editor.position("/s/Cart.php:41").map { "\($0.file) \($0.line)" } == "/s/Cart.php 41")
    #expect(Editor.position("wp_head, do_action") == nil && Editor.position("/s/Cart.php") == nil)

    // Links: a message, a stack frame, an absolute path. Not a missing file, not a host with a port, and nothing relative without a site.
    try make("shop/app/Cart.php")
    try make("shop/storefront.test")
    let text = "Boom app/Cart.php:41 #0 app/Cart.php(12): f() (at \(tmp)/shop/app/Cart.php:3) app/Gone.php:5 storefront.test:80"
    let links = { (root: String) in Editor.linked(text, root: root).runs.compactMap(\.link).map { "\(($0.path as NSString).lastPathComponent) \($0.fragment ?? "")" } }
    #expect(links(tmp + "/shop") == ["Cart.php 41", "Cart.php 12", "Cart.php 3"] && links("") == ["Cart.php 3"])
    #expect(String(Editor.linked(text, root: tmp + "/shop").characters) == text)
}

/// A PHP that Corral installed on this Mac. The recorder test needs one, so CI skips it.
private let localPHP: String? = {
    let dir = NSHomeDirectory() + "/Library/Application Support/Corral/php"
    return ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted().map { "\(dir)/\($0)/php" }.last { FileManager.default.isExecutableFile(atPath: $0) }
}()

/// Runs the recorder against small stand-ins for Laravel and PHPUnit. Their class loader goes first, like Composer's.
@Test(.enabled(if: localPHP != nil)) func recorderSeesEveryTest() throws {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").path
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let c = Corral(home: tmp + "/home")
    try c.mkdirs(c.conf)
    try c.mkdirs(c.logs)
    try c.queriesPHP.write(toFile: c.queriesScript, atomically: true, encoding: .utf8)
    try #"""
    <?php
    $classes = [
        'Illuminate\Container\Container' => 'namespace Illuminate\Container; class Container implements \ArrayAccess { static $i; public $b = [];
            static function getInstance() { return static::$i ??= new static; } function bound($k) { return isset($this->b[$k]); }
            function offsetExists($k): bool { return isset($this->b[$k]); } function offsetGet($k): mixed { return $this->b[$k]; }
            function offsetSet($k, $v): void { $this->b[$k] = $v; } function offsetUnset($k): void {} }',
        'Illuminate\Foundation\Application' => 'namespace Illuminate\Foundation; class Application extends \Illuminate\Container\Container {
            function __construct() { static::$i = $this; $this->b["events"] = new \Events; new \LogProvider; $this->b["config"] = 1; AliasLoader::getInstance(["A" => "B"])->register(); } }',
        'Illuminate\Foundation\AliasLoader' => 'namespace Illuminate\Foundation; class AliasLoader { protected $aliases; protected static $instance;
            private function __construct($a) { $this->aliases = $a; } static function setInstance($i) { static::$instance = $i; }
            static function getInstance(array $a = []) { if (!static::$instance) return static::$instance = new static($a);
                static::$instance->aliases = array_merge(static::$instance->aliases, $a); return static::$instance; }
            function getAliases() { return $this->aliases; } function register() {} }',
        'Events' => 'class Events { public $l = []; function listen($n, $f) { $this->l[$n][] = $f; }
            function query($sql) { foreach ($this->l["Illuminate\Database\Events\QueryExecuted"] ?? [] as $f) $f((object) ["sql" => $sql, "bindings" => [], "time" => 1]); } }',
        'LogProvider' => 'class LogProvider {}',
        'PHPUnit\Framework\TestCase' => 'namespace PHPUnit\Framework; class TestCase { function __construct(public $n) {} function nameWithDataSet() { return $this->n; }
            function run() { $app = new \Illuminate\Foundation\Application; $app["events"]->query("select \'$this->n\'"); } }',
    ];
    spl_autoload_register(function ($c) use ($classes) { if (isset($classes[$c])) eval($classes[$c]); }, true, true);
    class_exists('Missing'); // PHPUnit and Pest look for optional classes before the first test
    foreach (['one', 'two', 'three'] as $n) (new PHPUnit\Framework\TestCase($n))->run();
    echo implode(',', array_keys(Illuminate\Foundation\AliasLoader::getInstance()->getAliases()));
    """#.write(toFile: tmp + "/run.php", atomically: true, encoding: .utf8)
    #expect(try c.sh(localPHP!, ["-n", "-d", "auto_prepend_file=\(c.queriesScript)", tmp + "/run.php"]).trimmingCharacters(in: .whitespacesAndNewlines) == "A")
    let entries = Corral.queryRequests(try String(contentsOfFile: c.queryLog, encoding: .utf8)).reversed()
    #expect(entries.map { $0.url.components(separatedBy: "::").last } == ["one", "two", "three"])
    #expect(entries.map { $0.queries.map(\.sql) } == [["select 'one'"], ["select 'two'"], ["select 'three'"]])
}
