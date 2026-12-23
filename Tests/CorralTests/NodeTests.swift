import Foundation
import Testing
@testable import Corral

@Test func matchesNodeVersions() {
    let list = [("v9.11.2", nil), ("v20.20.2", "Iron"), ("v22.3.0", nil), ("v22.24.0", "Jod"), ("v24.9.0", nil), ("v24.24.0", "Krypton"),
                ("v25.9.0", nil), ("v27.0.0-alpha.0.4.0", nil)].map { NodeVersion(version: $0.0, lts: $0.1) }
    let cases: [(String, String?)] = [
        ("22", "v22.24.0"), ("v22", "v22.24.0"), ("22.3", "v22.3.0"), ("v22.3.0", "v22.3.0"), ("22.3.0", "v22.3.0"),
        ("lts/*", "v24.24.0"), ("lts/jod", "v22.24.0"), ("lts/Iron", "v20.20.2"), ("node", "v25.9.0"), ("stable", "v25.9.0"),
        ("2", nil), ("22.30", nil), ("27", nil), ("27.0.0-alpha.0.4.0", "v27.0.0-alpha.0.4.0"), ("lts/argon", nil), ("system", nil), ("", nil),
    ]
    for (spec, version) in cases { #expect(Corral.matchNode(spec, list)?.version == version, "\(spec)") }
    #expect(Corral.nodeOffers(list).map(\.version) == ["v25.9.0", "v24.24.0", "v22.24.0", "v20.20.2"])
}

/// Fake Node.js versions whose commands print their name, version and arguments.
private func fakeNode(_ dir: String, lts: String = "", tools: [String] = []) throws {
    let fm = FileManager.default
    for sub in ["/bin", "/include/node"] { try fm.createDirectory(atPath: dir + sub, withIntermediateDirectories: true) }
    try "#define NODE_VERSION_LTS_CODENAME \"\(lts)\"\n".write(toFile: dir + "/include/node/node_version.h", atomically: true, encoding: .utf8)
    for tool in ["node", "npm", "npx"] + tools {
        fm.createFile(atPath: "\(dir)/bin/\(tool)", contents: Data("#!/bin/sh\necho \(tool) \((dir as NSString).lastPathComponent) \"$@\"\n".utf8), attributes: [.posixPermissions: 0o755])
    }
}

@Test func nodeVersionOfAFolder() throws {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("corral-node-\(UUID().uuidString)").path
    defer { try? fm.removeItem(atPath: tmp) }
    let c = Corral(home: tmp + "/home"), shop = tmp + "/sites/shop"
    c.nvmDirs = [tmp + "/nvm"]
    c.config.parked = [tmp + "/sites"]
    try fm.createDirectory(atPath: shop + "/src", withIntermediateDirectories: true)
    try c.writeShims([:])
    #expect(!fm.fileExists(atPath: c.binDir + "/node")) // nothing to run, so nothing to hide

    try fakeNode(tmp + "/nvm/v18.20.8", lts: "Hydrogen", tools: ["nvm-only"])
    try fakeNode(tmp + "/nvm/v22.24.0", lts: "Jod")
    try fakeNode(c.nodeDir + "/v22.24.0", lts: "Jod", tools: ["tsc", "php", "corral"])
    try fakeNode(c.nodeDir + "/v24.24.0", lts: "Krypton")
    #expect(c.nodeVersions().map(\.version) == ["v18.20.8", "v22.24.0", "v24.24.0"])
    #expect(c.nodeVersions().map(\.own) == [false, true, true]) // Corral's copy wins

    // .nvmrc: comments, the folder above, and a version that is not here.
    try "# the version of production\n\nlts/hydrogen # old\n".write(toFile: shop + "/.nvmrc", atomically: true, encoding: .utf8)
    #expect(c.nodeBin("node", in: shop + "/src") == tmp + "/nvm/v18.20.8/bin/node")
    #expect(c.nodeNote(shop) == nil && c.nodeBin("node", in: tmp) == nil)
    let site = try c.site(named: "shop")
    #expect(throws: CorralError.self) { try c.isolateNode(site, "20") }
    try c.isolateNode(site, "22")
    #expect(try String(contentsOfFile: shop + "/.nvmrc", encoding: .utf8) == "22\n")
    #expect(c.nodeBin("node", in: shop) == c.nodeDir + "/v22.24.0/bin/node")
    try "20\n".write(toFile: shop + "/.nvmrc", atomically: true, encoding: .utf8)
    #expect(c.nodeNote(shop)?.contains("corral node:install 20") == true && c.nodeBin("node", in: shop) == nil)
    c.config.node = "24" // the global version is next in line
    #expect(c.nodeBin("node", in: shop) == c.nodeDir + "/v24.24.0/bin/node")
    #expect(c.nodeBin("tsc", in: shop) == nil)
    try c.isolateNode(site, nil)
    #expect(!fm.fileExists(atPath: shop + "/.nvmrc"))

    // The scripts. bin/corral is the test runner here, so a stand-in answers node:bin.
    c.config.node = nil
    try c.writeShims([:])
    #expect(!fm.fileExists(atPath: c.binDir + "/nvm-only"))
    func run(_ name: String, path: [String], answer: String = "") throws -> String {
        try? fm.removeItem(atPath: c.binDir + "/corral")
        fm.createFile(atPath: c.binDir + "/corral", contents: Data("#!/bin/sh\necho \"\(answer)\"\n".utf8), attributes: [.posixPermissions: 0o755])
        return try c.sh("/usr/bin/env", ["PATH=" + (path + ["/usr/bin", "/bin"]).joined(separator: ":"), c.binDir + "/" + name, "a b", "c"])
    }
    let own = tmp + "/other tools/v1" // the user's own Node.js, in a folder with a space
    try fakeNode(own)
    #expect(try run("node", path: [c.binDir, own + "/bin"]) == "node v1 a b c\n")
    #expect(try run("node", path: [c.binDir, own + "/bin"], answer: c.nodeDir + "/v22.24.0/bin/node") == "node v22.24.0 a b c\n")
    #expect(try run("node", path: [c.binDir, c.binDir]) == "node v24.24.0 a b c\n") // no other Node.js: the newest version
    #expect(try run("tsc", path: [c.binDir]) == "tsc v22.24.0 a b c\n")

    // Removing a version: only Corral's own.
    #expect(throws: CorralError.self) { try c.uninstallNode("18") }
    c.config.node = "24"
    #expect(try c.uninstallNode("24") == "v24.24.0" && c.config.node == nil)
}
