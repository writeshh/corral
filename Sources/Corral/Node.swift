import Foundation

/// Node.js versions: official builds from nodejs.org in `<home>/node/v22.24.0`, and the versions that nvm installed.
/// Corral reads nvm's folder and never changes it.
///
/// `node`, `npm` and the others in bin/ choose the version on each run, in this order:
/// 1. the .nvmrc of the folder or of a folder above it
/// 2. `config.node`, set by `corral node:use`
/// 3. the user's own Node.js: the next one in PATH, so nvm, fnm, Volta and Homebrew keep working
/// 4. the newest version that Corral found
struct NodeVersion: Equatable, Sendable {
    let version: String      // "v22.24.0", as nodejs.org and nvm write it
    var lts: String?         // "Jod"
    var path = ""            // the folder with bin/. Empty for a release that is not installed.
    var own = false          // installed by Corral, not by nvm

    var major: String { String(version.dropFirst().prefix { $0 != "." }) }
}

extension Corral {
    var nodeDir: String { home + "/node" }

    /// The newest version that a .nvmrc or a command asks for: "22", "v22.3", "22.3.0", "lts/*", "lts/jod" or "node".
    /// A pre-release counts only with its full name.
    static func matchNode(_ spec: String, _ list: [NodeVersion]) -> NodeVersion? {
        let spec = spec.lowercased(), stable = list.filter { !$0.version.contains("-") }
        func newest(_ versions: [NodeVersion]) -> NodeVersion? {
            versions.max { $0.version.compare($1.version, options: .numeric) == .orderedAscending }
        }
        if ["node", "stable", "latest", "current"].contains(spec) { return newest(stable) }
        if spec == "lts/*" || spec == "lts" { return newest(stable.filter { $0.lts != nil }) }
        if spec.hasPrefix("lts/") { return newest(stable.filter { $0.lts?.lowercased() == String(spec.dropFirst(4)) }) }
        let v = spec.hasPrefix("v") ? spec : "v" + spec
        return list.first { $0.version == v } ?? newest(stable.filter { $0.version.hasPrefix(v + ".") })
    }

    /// The installed versions, oldest first. Corral's copy wins when nvm has the same version.
    func nodeVersions() -> [NodeVersion] {
        var out: [String: NodeVersion] = [:]
        for dir in nvmDirs + [nodeDir] {
            for v in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where v.hasPrefix("v") {
                let path = "\(dir)/\(v)"
                guard FileManager.default.isExecutableFile(atPath: path + "/bin/node") else { continue }
                // The build names its own LTS line, so lts/* needs no network.
                let header = (try? String(contentsOfFile: path + "/include/node/node_version.h", encoding: .utf8)) ?? ""
                let lts = header.firstMatch(of: /NODE_VERSION_LTS_CODENAME "(\w+)"/).map { String($0.1) }
                out[v] = NodeVersion(version: v, lts: lts, path: path, own: dir == nodeDir)
            }
        }
        return Self.sortVersions(out.keys).compactMap { out[$0] }
    }

    // MARK: The version of a folder

    /// The .nvmrc of a folder, or of the nearest folder above it, as nvm finds it.
    static func nvmrc(_ dir: String) -> String? {
        var dir = URL(fileURLWithPath: dir).standardizedFileURL.path
        while true {
            let file = (dir as NSString).appendingPathComponent(".nvmrc")
            if FileManager.default.fileExists(atPath: file) { return file }
            if dir == "/" || dir.isEmpty { return nil }
            dir = (dir as NSString).deletingLastPathComponent
        }
    }

    /// The version that a .nvmrc asks for: its first line that is not a comment.
    static func nodeSpec(_ file: String) -> String? {
        guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return nil }
        let line = text.split(whereSeparator: \.isNewline).lazy
            .map { $0.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        return line.flatMap { $0.wholeMatch(of: /[A-Za-z0-9.*\/_-]+/) == nil ? nil : $0 }
    }

    /// The file that `name` (node, npm, …) runs in a folder: from its .nvmrc, else from the global version.
    /// Nil: Corral has no answer, and the shim looks in PATH.
    func nodeBin(_ name: String, in dir: String) -> String? {
        let installed = nodeVersions()
        return [Self.nvmrc(dir).flatMap(Self.nodeSpec), config.node].lazy
            .compactMap { $0.flatMap { Self.matchNode($0, installed) } }
            .map { "\($0.path)/bin/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// A folder asks for a version that is not here. Its commands then run on another version.
    func nodeNote(_ dir: String) -> String? {
        guard let file = Self.nvmrc(dir), let spec = Self.nodeSpec(file), spec != "system", Self.matchNode(spec, nodeVersions()) == nil else { return nil }
        return "\(file) asks for Node.js \(spec), and Corral did not find it. Install it with: corral node:install \(spec)"
    }

    /// Writes the version to the site's .nvmrc, which nvm, fnm and CI read too. Nil removes the file.
    func isolateNode(_ site: Site, _ spec: String?) throws {
        guard site.proxy == nil else { throw CorralError("\(site.name) is a proxy site. It has no folder.") }
        let file = site.path + "/.nvmrc"
        guard let spec else {
            guard FileManager.default.fileExists(atPath: file) else { throw CorralError("\(site.name) has no .nvmrc.") }
            return try FileManager.default.removeItem(atPath: file)
        }
        guard Self.matchNode(spec, nodeVersions()) != nil else { throw CorralError("Node.js \(spec) is not installed. Run corral node:install \(spec).") }
        try (spec + "\n").write(toFile: file, atomically: true, encoding: .utf8)
    }

    /// Sets the global version. Nil gives the terminal its own Node.js back.
    func useNode(_ spec: String?) throws {
        if let spec, Self.matchNode(spec, nodeVersions()) == nil { throw CorralError("Node.js \(spec) is not installed. Run corral node:install \(spec).") }
        config.node = spec
        try save()
        try writeShims(phpVersions())
    }

    // MARK: Install

    /// The releases of nodejs.org that have a build for this Mac.
    func nodeReleases() throws -> [NodeVersion] {
        guard let text = try? sh("/usr/bin/curl", ["-fsSL", nodeSource + "/index.json"]),
              let list = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [[String: Any]] else {
            throw CorralError("Corral could not read the Node.js release list at \(nodeSource)/index.json.")
        }
        return list.compactMap { r in
            guard let v = r["version"] as? String, v.wholeMatch(of: /v[0-9A-Za-z.-]+/) != nil,
                  (r["files"] as? [String])?.contains("osx-arm64-tar") == true else { return nil }
            return NodeVersion(version: v, lts: r["lts"] as? String) // "lts" is false for the other releases
        }
    }

    /// The releases that Settings offers: the newest of the last three LTS lines, and a newer line that is not LTS yet.
    static func nodeOffers(_ releases: [NodeVersion]) -> [NodeVersion] {
        let majors = sortVersions(Set(releases.filter { !$0.version.contains("-") }.map(\.major))).reversed()
        let newest = majors.compactMap { matchNode($0, releases) }
        let lts = newest.filter { $0.lts != nil }.prefix(3)
        return newest.prefix(1).filter { $0.lts == nil } + lts
    }

    /// Downloads the newest release for "22", "lts/*" and so on, and checks its SHA-256.
    /// Older releases of the same major version stay: they hold their own global npm packages.
    @discardableResult
    func installNode(_ spec: String) throws -> NodeVersion {
        #if !arch(arm64)
        throw CorralError("Corral installs Node.js for Apple silicon only.")
        #endif
        let fm = FileManager.default
        guard let release = Self.matchNode(spec, try nodeReleases()) else {
            throw CorralError("nodejs.org has no Node.js \(spec) for Apple silicon. The builds start at version 16.")
        }
        let v = release.version, file = "node-\(v)-darwin-arm64.tar.xz"
        if let have = nodeVersions().first(where: { $0.version == v }) { return have }

        let tmp = "\(nodeDir)/.download-\(v)", tarball = tmp + ".tar.xz"
        defer { for f in [tmp, tarball] { try? fm.removeItem(atPath: f) } }
        try? fm.removeItem(atPath: tmp)
        try mkdirs(tmp)
        let sums = try sh("/usr/bin/curl", ["-fsSL", "\(nodeSource)/\(v)/SHASUMS256.txt"])
        let sha256 = sums.split(separator: "\n").map { $0.split(separator: " ") }.first { $0.last == file[...] }?.first
        try sh("/usr/bin/curl", ["-fsSL", "\(nodeSource)/\(v)/\(file)", "-o", tarball])
        guard let sha256, try sh("/usr/bin/shasum", ["-a", "256", tarball]).split(separator: " ").first == sha256 else {
            throw CorralError("Checksum mismatch for \(file). Corral did not install it.")
        }
        try sh("/usr/bin/tar", ["xJf", tarball, "-C", tmp, "--strip-components", "1"])
        try fm.moveItem(atPath: tmp, toPath: "\(nodeDir)/\(v)")
        try writeShims(phpVersions())
        return NodeVersion(version: v, lts: release.lts, path: "\(nodeDir)/\(v)", own: true)
    }

    /// Removes a version that Corral installed, with its global npm packages. Returns the version.
    @discardableResult
    func uninstallNode(_ spec: String) throws -> String {
        guard let v = Self.matchNode(spec, nodeVersions().filter(\.own)) else {
            throw CorralError("Corral did not install Node.js \(spec). To remove a version of nvm, run nvm uninstall.")
        }
        try FileManager.default.removeItem(atPath: v.path)
        if let node = config.node, Self.matchNode(node, nodeVersions()) == nil { config.node = nil }
        try save()
        try writeShims(phpVersions())
        return v.version
    }

    // MARK: Shims

    /// The second line of each script. A script skips a file in PATH with this line, so two copies never call each other.
    static let nodeShimMark = "# Corral Node.js shim"

    /// bin/node, bin/npm and bin/npx, and the commands of global npm packages. The header of this file has the order.
    /// The scripts find the user's own Node.js without Corral, so it still works after Corral.app is gone.
    func writeNodeShims() throws {
        let fm = FileManager.default, installed = nodeVersions()
        guard !installed.isEmpty else { return }
        let global = config.node.flatMap { Self.matchNode($0, installed) }
        func commands(_ v: NodeVersion) -> [String] {
            ((try? fm.contentsOfDirectory(atPath: v.path + "/bin")) ?? []).filter { $0.wholeMatch(of: /[A-Za-z0-9_][A-Za-z0-9._-]*/) != nil }
        }
        // nvm's own packages stay with nvm, unless the global version is one of its versions.
        let names = Set(["node", "npm", "npx"] + installed.filter { $0.own || $0 == global }.flatMap(commands))
        let corral = "CORRAL_HOME=\"\(home)\" \"\(binDir)/corral\""
        for name in names {
            let path = "\(binDir)/\(name)"
            guard !fm.fileExists(atPath: path) else { continue } // a package must not replace php, composer or corral
            let newest = installed.last { fm.isExecutableFile(atPath: "\($0.path)/bin/\(name)") }
            // npm install -g adds commands, so the scripts for them are written again.
            let global = ["npm", "corepack"].contains(name) ? """
            case "$p $* " in "\(nodeDir)/"*" -g"*|"\(nodeDir)/"*global*|"\(nodeDir)/"*" enable "*)
              "$p" "$@"; s=$?; \(corral) node:shims; exit $s;;
            esac

            """ : ""
            try """
            #!/bin/sh
            \(Self.nodeShimMark)
            p=$(\(corral) node:bin \(name) 2>/dev/null)
            if [ -z "$p" ]; then
              IFS=:
              for d in $PATH; do
                [ -f "$d/\(name)" ] && [ -x "$d/\(name)" ] || continue
                { read -r m; read -r m; } <"$d/\(name)" 2>/dev/null
                [ "$m" = "\(Self.nodeShimMark)" ] || { p=$d/\(name); break; }
              done
              unset IFS
            fi
            [ -n "$p" ] || p="\(newest.map { "\($0.path)/bin/\(name)" } ?? "")"
            [ -x "$p" ] || { echo "\(name): not found. Run: corral node:list" >&2; exit 127; }
            \(global)exec "$p" "$@"

            """.write(toFile: path, atomically: true, encoding: .utf8)
            chmod(path, 0o755)
        }
    }
}
