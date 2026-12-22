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
