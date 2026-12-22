import Foundation
import Testing
@testable import Corral

private func tempDir() throws -> String {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("corral-test-\(UUID().uuidString)").resolvingSymlinksInPath().path
    try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
    return tmp
}

@Test func internationalNames() {
    #expect(Corral.slug("blåbär") == "xn--blbr-noae")
    #expect(Corral.slug("bla\u{30A}ba\u{308}r") == "xn--blbr-noae") // the decomposed form of the file system
    #expect(Corral.slug("My Shop_2") == "my-shop-2" && Corral.slug("shop.api") == "shop.api")
    #expect(Corral.slug("Blåbär & Co").hasPrefix("xn--"))
    #expect(Corral.slug("shop 🚀") == "shop")
    #expect(Corral.readableHost("xn--blbr-noae.test") == "blåbär.test" && Corral.readableHost("shop.test") == "shop.test")
}

@Test func loopbackAddresses() throws {
    for ok in ["127.0.0.2", "127.0.0.3", "10.200.10.1", "172.16.0.1", "192.168.50.1"] { #expect(Corral.loopbackProblem(ok) == nil, "\(ok)") }
    for bad in ["127.0.0.1", "8.8.8.8", "172.32.0.1", "10.0.0.0", "10.0.0.255", "10.0.0", "10.0.0.1.", "10.0.0.01", "10.0.0.1; true", "::1", ""] {
        #expect(Corral.loopbackProblem(bad) != nil, "\(bad)")
    }
    let tmp = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let c = Corral(home: tmp)
    #expect(try c.installScript().contains("/sbin/ifconfig lo0 alias 127.0.0.2 up")) // unchanged for the default address
    c.config.loopback = "10.200.10.1"
    let script = try c.installScript()
    #expect(script.contains("lo0 alias 10.200.10.1 netmask 255.255.255.255 up") && script.contains("to 10.200.10.1 port 443") && !script.contains("127.0.0.2"))
    #expect(c.uninstallScript().contains("-alias 10.200.10.1"))
    // This value goes into a root script, so a bad one in config.json falls back to the default.
    try Data(#"{"loopback": "10.0.0.1; true"}"#.utf8).write(to: URL(fileURLWithPath: tmp + "/config.json"))
    #expect(Corral(home: tmp).config.loopback == "127.0.0.2")
}

@Test func ownCertificate() throws {
    let tmp = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let c = Corral(home: tmp + "/home"), site = Site(name: "shop", path: tmp + "/shop")
    try FileManager.default.createDirectory(atPath: site.path, withIntermediateDirectories: true)
    c.config.links = ["shop": site.path]
    for name in ["shop", "other"] {
        try "[req]\ndistinguished_name=d\nx509_extensions=e\n[d]\n[e]\nsubjectAltName=DNS:\(name).test\n".write(toFile: tmp + "/san.cnf", atomically: true, encoding: .utf8)
        _ = try Corral.sh("/usr/bin/openssl", ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "9", "-subj", "/CN=x", "-config", tmp + "/san.cnf",
                                        "-keyout", "\(tmp)/\(name).key", "-out", "\(tmp)/\(name).pem"])
    }
    #expect(throws: CorralError.self) { try c.useCertificate(site, cert: tmp + "/shop.pem", key: tmp + "/other.key") } // the wrong key
    #expect(throws: CorralError.self) { try c.useCertificate(site, cert: tmp + "/shop.key", key: tmp + "/shop.key") }
    #expect(!c.hasOwnCert(site) && c.config.secured.isEmpty) // a refused pair changes nothing
    #expect(try c.useCertificate(site, cert: tmp + "/shop.pem", key: tmp + "/shop.key") == nil)
    #expect(c.hasOwnCert(site) && c.isSecured(site))
    let mine = FileManager.default.contents(atPath: tmp + "/shop.pem")
    try c.renewCertificates() // it expires in 9 days, but Corral must not replace it
    #expect(FileManager.default.contents(atPath: c.certPath(site)) == mine)
    #expect(try c.useCertificate(site, cert: tmp + "/other.pem", key: tmp + "/other.key")?.contains("not for shop.test") == true)
    #expect(Corral.certificate("DNS:a.test, DNS:*.shop.test", covers: "ui.shop.test") && !Corral.certificate("DNS:*.shop.test", covers: "a.b.shop.test"))
    try c.setSecure(site, false)
    #expect(!c.hasOwnCert(site) && !FileManager.default.fileExists(atPath: c.certPath(site)))
}

// Never call deleteSite here for a folder outside tmp: if a guard breaks, the test itself would move that folder to the Trash.
@Test func deleteSites() throws {
    let tmp = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let c = Corral(home: tmp + "/Sites/tools/corral")
    for dir in ["shop", "tools", "mono/api"] { try FileManager.default.createDirectory(atPath: "\(tmp)/Sites/\(dir)", withIntermediateDirectories: true) }
    c.config.parked = [tmp + "/Sites"]
    c.config.links = ["api": tmp + "/Sites/mono/api", "everything": tmp]
    c.config.proxies = ["front": "http://127.0.0.1:3000"]
    c.config.favorites = ["front", "shop"]
    c.config.groups = ["front": "Clients"]
    let problem = { (name: String) in c.deleteProblem(try c.site(named: name)) }
    for name in ["shop", "front", "api"] { #expect(try problem(name) == nil) }
    #expect(try problem("mono")?.contains("also holds the site api") == true)
    #expect(try problem("tools")?.contains("Corral's own files") == true)
    #expect(try problem("everything") != nil)
    #expect(c.deleteProblem(Site(name: "me", path: NSHomeDirectory())) != nil) // only asks
    #expect(throws: CorralError.self) { try c.deleteSite(try c.site(named: "mono")) }
    #expect(FileManager.default.fileExists(atPath: tmp + "/Sites/mono/api"))
    try c.deleteSite(try c.site(named: "front")) // a proxy: only settings
    #expect(c.config.proxies.isEmpty && c.config.groups.isEmpty && c.config.favorites == ["shop"])
}

@Test func cloneAndWorktree() throws {
    let tmp = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    #expect(Corral.cloneFolder("git@github.com:acme/blog.git") == "blog" && Corral.cloneFolder("https://x.y/acme/shop/") == "shop")
    #expect(Corral.cloneFolder("") == nil && Corral.cloneFolder("https://x.y/..") == nil)

    let git = { (args: [String], dir: String) in _ = try Corral.sh("/usr/bin/git", ["-C", dir, "-c", "user.name=t", "-c", "user.email=t@t"] + args) }
    let origin = tmp + "/origin"
    try FileManager.default.createDirectory(atPath: origin + "/public", withIntermediateDirectories: true)
    try ".env\n/vendor\n/public/storage\n/storage/*.sqlite\n*.log\n/public/hot\n".write(toFile: origin + "/.gitignore", atomically: true, encoding: .utf8)
    try #"{"aliases": ["store"]}"#.write(toFile: origin + "/.corral.json", atomically: true, encoding: .utf8)
    try "<?php".write(toFile: origin + "/public/index.php", atomically: true, encoding: .utf8)
    try git(["init", "-q", "-b", "main"], origin)
    try git(["add", "-A"], origin)
    try git(["commit", "-qm", "init"], origin)

    let c = Corral(home: tmp + "/home"), sites = tmp + "/Sites"
    c.config.parked = [sites]
    let step = { (argv: [String], dir: String) in _ = try Corral.sh("/usr/bin/env", ["-C", dir] + argv) }
    let site = try c.clone(origin, folder: "shop", into: sites, setUp: true, step: step).site
    #expect(site.path == sites + "/shop" && c.config.links.isEmpty) // parked: no link
    #expect(throws: CorralError.self) { try c.clone(origin, folder: "shop", into: sites, setUp: false, step: step) }
    #expect(throws: CorralError.self) { try c.clone(origin, folder: "../x", into: sites, setUp: false, step: step) }

    // The files that Git ignores: some go along, some do not.
    try FileManager.default.createDirectory(atPath: site.path + "/vendor/bin", withIntermediateDirectories: true)
    try FileManager.default.createDirectory(atPath: site.path + "/storage/app/public", withIntermediateDirectories: true)
    try "APP_URL=http://shop.test\nDB_CONNECTION=sqlite\nDB_DATABASE=\(site.path)/storage/db.sqlite\n".write(toFile: site.path + "/.env", atomically: true, encoding: .utf8)
    for file in ["vendor/autoload.php", "storage/db.sqlite", "debug.log", "public/hot"] { try "x".write(toFile: site.path + "/" + file, atomically: true, encoding: .utf8) }
    try FileManager.default.createSymbolicLink(atPath: site.path + "/public/storage", withDestinationPath: site.path + "/storage/app/public")

    #expect(throws: (any Error).self) { try c.addWorktree(site, branch: "--detach") }
    let (tree, notes) = try c.addWorktree(site, branch: "feature/login")
    let read = { try String(contentsOfFile: tree.path + "/" + $0, encoding: .utf8) }
    #expect(tree.name == "feature-login.shop" && tree.path == site.path + "/.worktrees/feature-login" && notes.isEmpty)
    #expect(try read(".env") == "APP_URL=http://feature-login.shop.test\nDB_CONNECTION=sqlite\nDB_DATABASE=\(tree.path)/storage/db.sqlite\n")
    for file in ["vendor/autoload.php", "storage/db.sqlite"] { #expect(try read(file) == "x") }
    #expect(!FileManager.default.fileExists(atPath: tree.path + "/debug.log") && !FileManager.default.fileExists(atPath: tree.path + "/public/hot"))
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: tree.path + "/public/storage") == tree.path + "/storage/app/public")
    #expect(try Corral.sh("/usr/bin/git", ["-C", site.path, "status", "--porcelain"]).isEmpty) // .worktrees does not show
    #expect(throws: CorralError.self) { try c.addWorktree(site, branch: "feature/login") }
    #expect(c.deleteProblem(site)?.contains("worktree") == true && c.deleteProblem(tree)?.contains("worktree:remove") == true)

    try "new".write(toFile: tree.path + "/work.php", atomically: true, encoding: .utf8)
    #expect(throws: CorralError.self) { try c.removeWorktree(tree, dropDatabase: false) } // work that is not committed
    try FileManager.default.removeItem(atPath: tree.path + "/work.php")
    #expect(try c.removeWorktree(tree, dropDatabase: false).isEmpty && !c.sites().contains { $0.name == tree.name })
    #expect(!FileManager.default.fileExists(atPath: tree.path))
}

@Test func valetDriverConfig() throws {
    let tmp = try tempDir()
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let c = Corral(home: tmp + "/home"), site = Site(name: "multi", path: tmp + "/multi"), plain = Site(name: "plain", path: tmp + "/plain")
    for s in [site, plain] { try FileManager.default.createDirectory(atPath: s.path, withIntermediateDirectories: true) }
    try "<?php".write(toFile: site.path + "/LocalValetDriver.php", atomically: true, encoding: .utf8)
    c.drivers = c.findDrivers([site, plain], [:]).drivers
    #expect(c.drivers == ["multi": site.path + "/LocalValetDriver.php"]) // no PHP run without shared drivers
    let conf = c.nginxConf(sites: [site, plain], installed: ["8.4": "/x"])
    #expect(conf.components(separatedBy: "fastcgi_param CORRAL_DRIVER").count == 2 && conf.contains("location ^~ /corral-static/ { internal;"))
    #expect(conf.components(separatedBy: "try_files $uri $uri/ /index.php?$query_string;").count == 2) // the plain site keeps nginx's own rules
    #expect(!conf.contains("autoindex on;"))
    c.config.directoryListing = true
    #expect(c.nginxConf(sites: [plain], installed: [:]).contains("autoindex on;"))
}
