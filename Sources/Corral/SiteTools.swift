import Foundation

/// Work on whole sites: delete one, clone one, and Git worktrees with their own database.
extension Corral {
    // MARK: Delete

    /// Why the folder of a site cannot go to the Trash, or nil. A link can point anywhere, also at a home folder.
    func deleteProblem(_ site: Site) -> String? {
        if site.parent != nil { return "\(site.name) is a Git worktree. Use corral worktree:remove, so Git knows about it too." }
        if site.proxy != nil { return nil }
        let real = { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
        let path = real(site.path), all = sites()
        let holds = { (other: String) in (real(other) + "/").hasPrefix(path + "/") }
        if holds(NSHomeDirectory()) || holds(home) { return "\(site.path) holds your home folder or Corral's own files." }
        if let parked = config.parked.first(where: holds) { return "\(site.path) holds the parked folder \(parked)." }
        if let tree = all.first(where: { $0.parent == site.name }) { return "\(site.name) has the worktree \(tree.name). Remove its worktrees first." }
        if let other = all.first(where: { $0.name != site.name && $0.proxy == nil && holds($0.path) }) { return "\(site.path) also holds the site \(other.name)." }
        return nil
    }

    /// Moves the folder of a site to the Trash and forgets the site's settings. A proxy has no folder: only its setting goes.
    /// The database stays, because the Trash cannot bring it back.
    func deleteSite(_ site: Site) throws {
        if let problem = deleteProblem(site) { throw CorralError(problem) }
        stopDev(site.name)
        if site.proxy == nil { try FileManager.default.trashItem(at: URL(fileURLWithPath: site.path), resultingItemURL: nil) }
        forgetSettings(site)
        try apply()
    }

    private func forgetSettings(_ site: Site) {
        let name = site.name
        (config.links[name], config.proxies[name], config.isolated[name], config.devStartSites[name], config.groups[name]) = (nil, nil, nil, nil, nil)
        config.secured.remove(name)
        config.ownCerts.remove(name)
        config.favorites.remove(name)
        for ext in ["crt", "key", "csr", "ext"] { try? FileManager.default.removeItem(atPath: "\(certs)/\(host(site)).\(ext)") }
    }

    // MARK: Clone

    /// The folder that `git clone` makes: "blog" from git@github.com:acme/blog.git.
    static func cloneFolder(_ url: String) -> String? {
        var name = url.trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasSuffix("/") { name.removeLast() }
        if name.hasSuffix(".git") { name.removeLast(4) }
        name = String(name.split(whereSeparator: { "/:".contains($0) }).last ?? "")
        return name.isEmpty || name.hasPrefix(".") || slug(name).isEmpty ? nil : name
    }

    /// Clones a repository into `dir`, serves it, applies its .corral.json, and sets up a WordPress or Laravel project.
    /// `step` runs one command in a folder: live on the terminal, or captured in the app.
    func clone(_ url: String, folder: String? = nil, into dir: String, setUp: Bool, step: @escaping ([String], String) throws -> Void) throws -> (site: Site, notes: [String]) {
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let folder = folder ?? Self.cloneFolder(url), !folder.contains("/"), !folder.hasPrefix(".") else { throw CorralError("\(url) is not the address of a Git repository.") }
        let path = dir + "/" + folder
        if FileManager.default.fileExists(atPath: path) { throw CorralError("\(path) exists already.") }
        try mkdirs(dir)
        try step(["git", "clone", "--", url, folder], dir)
        let parked = config.parked.contains(dir)
        let (site, projectNotes) = try link(Self.slug(folder), path, saveLink: !parked)
        var notes = projectNotes
        guard setUp else { return (site, notes) }
        if Self.needsLaravelSetup(path) {
            try setUpLaravel(site) { try step($0, path) }
            notes.append("Laravel is set up.")
        } else if Self.needsWordPressSetup(path) {
            try setUpWordPress(site) { try step($0, path) }
            notes.append("WordPress is ready at \(host(site))/wp-admin (user \(config.wordpress.adminUser), password \(config.wordpress.adminPassword)).")
        }
        return (site, notes)
    }

    // MARK: Worktrees

    /// Files that Git ignores but that must not go to a worktree: they hold paths, a running server, or only old output.
    static func skipsInWorktree(_ file: String) -> Bool {
        file.hasPrefix(".worktrees/") || file.hasPrefix("bootstrap/cache/") || file.hasPrefix("storage/framework/") || file == "public/hot"
            || file.hasSuffix(".log") || file.hasSuffix(".DS_Store")
    }

    /// shop + feature-login -> shop_feature_login. MySQL allows 64 characters.
    static func worktreeDatabase(_ database: String, _ label: String) -> String { String(CLI.dbName(database + "_", label).prefix(64)) }

    private func git(_ args: [String], in dir: String) throws -> String { try sh("/usr/bin/git", ["-C", dir] + args) }

    /// Makes a worktree of the site in <site>/.worktrees and serves it as <branch>.<site>.<tld>, ready to use: it gets the files that Git
    /// ignores (.env, vendor, node_modules, uploads) as copy-on-write clones, which take no space until they change, and
    /// its own copy of the MySQL database. The branch is made when it does not exist.
    func addWorktree(_ site: Site, branch: String, database: Bool = true) throws -> (site: Site, notes: [String]) {
        let fm = FileManager.default
        guard site.proxy == nil, site.parent == nil else { throw CorralError("\(site.name) is not a site with its own repository.") }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: site.path + "/.git", isDirectory: &isDir), isDir.boolValue else { throw CorralError("\(site.path) is not the top folder of a Git repository.") }
        guard (try? git(["check-ref-format", "--branch", branch], in: site.path)) != nil else { throw CorralError("\(branch) is not a valid branch name.") }
        let label = Self.worktreeLabel(branch), name = "\(label).\(site.name)", path = "\(site.path)/.worktrees/\(label)"
        guard !label.isEmpty else { throw CorralError("\(branch) has no letters or digits for a site name.") }
        if fm.fileExists(atPath: path) || sites().contains(where: { $0.name == name }) { throw CorralError("The site \(name) exists already.") }

        // A local exclude, so the folder never shows in `git status` and the project's .gitignore does not change.
        let exclude = site.path + "/.git/info/exclude", old = (try? String(contentsOfFile: exclude, encoding: .utf8)) ?? ""
        if !old.components(separatedBy: "\n").contains("/.worktrees/") {
            try mkdirs(site.path + "/.git/info")
            try (old + (old.isEmpty || old.hasSuffix("\n") ? "" : "\n") + "/.worktrees/\n").write(toFile: exclude, atomically: true, encoding: .utf8)
        }
        let has = { (ref: String) in (try? self.git(["show-ref", "--verify", "--quiet", ref], in: site.path)) != nil }
        _ = try git(["worktree", "add"] + (has("refs/heads/" + branch) ? [path, branch]
            : has("refs/remotes/origin/" + branch) ? ["--track", "-b", branch, path, "origin/" + branch] : ["-b", branch, path]), in: site.path)

        try copyIgnoredFiles(from: site.path, to: path)
        guard let tree = sites().first(where: { $0.name == name }) else { throw CorralError("Corral cannot find the new worktree \(path).") }
        var notes: [String] = []
        // Before the names change: the old .env still names the database of the site.
        let source = CLI.configuredDatabase(tree)
        try moveEnv(of: tree, from: site)
        if let source { notes += moveDatabase(of: tree, from: site, source, to: Self.worktreeDatabase(source, label), copy: database) }
        try apply()
        return (tree, notes)
    }

    private func copyIgnoredFiles(from site: String, to tree: String) throws {
        let fm = FileManager.default
        let files = try git(["ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory"], in: site)
            .split(separator: "\0").map(String.init).filter { !Self.skipsInWorktree($0) }
        for (folder, group) in Dictionary(grouping: files, by: { ($0.hasSuffix("/") ? String($0.dropLast()) : $0).folder }) {
            let target = folder.isEmpty ? tree : tree + "/" + folder
            try mkdirs(target)
            let fresh = group.map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 }.filter { !fm.fileExists(atPath: tree + "/" + $0) }
            for start in stride(from: 0, to: fresh.count, by: 200) { // an argument list has a maximum length
                _ = try sh("/bin/cp", ["-cRp"] + fresh[start..<min(start + 200, fresh.count)].map { site + "/" + $0 } + [target + "/"])
            }
            for file in fresh { // Laravel's public/storage is an absolute link into the site. Point it at the worktree.
                let link = tree + "/" + file
                guard let to = try? fm.destinationOfSymbolicLink(atPath: link), to.hasPrefix(site + "/") else { continue }
                try fm.removeItem(atPath: link)
                try fm.createSymbolicLink(atPath: link, withDestinationPath: tree + to.dropFirst(site.count))
            }
        }
    }

    /// The worktree's .env: its own address, and its own SQLite file when the path is absolute.
    private func moveEnv(of tree: Site, from site: Site) throws {
        let file = tree.path + "/.env"
        guard let env = try? String(contentsOfFile: file, encoding: .utf8) else { return }
        let moved = env.replacingOccurrences(of: host(site), with: host(tree)).replacingOccurrences(of: site.path + "/", with: tree.path + "/")
        if moved != env { try moved.write(toFile: file, atomically: true, encoding: .utf8) }
    }

    /// Copies the database and points the worktree at the copy. A problem is a note: the worktree itself works, but it then
    /// shares the database of the site, and the note says so.
    private func moveDatabase(of tree: Site, from site: Site, _ source: String, to target: String, copy: Bool) -> [String] {
        let env = (try? String(contentsOfFile: tree.path + "/.env", encoding: .utf8)) ?? "", wordPress = Self.wordPressContent(tree.path) != nil
        let shared = "\(tree.name) uses the same database as \(site.name)."
        let driver = Self.envValues(env).last { $0.key == "DB_CONNECTION" }?.value ?? "mysql"
        if !wordPress && driver == "sqlite" { return [] } // a file in the project: copied with the other files
        guard copy else { return [shared] }
        guard wordPress || ["mysql", "mariadb"].contains(driver) else { return ["Corral copies only MySQL databases. " + shared] }
        do {
            let made = try sh("/usr/bin/env", CLI.copyDatabase(phpCommand(for: site), config.mysql, source, target)).trimmingCharacters(in: .whitespacesAndNewlines)
            if wordPress {
                try runStep(["wp", "config", "set", "DB_NAME", target, "--skip-plugins", "--skip-themes"], in: tree.path)
                try Self.wpReplaceHost(host(tree), secure: isSecured(tree)) { try self.runStep($0, in: tree.path) }
            } else {
                try Self.setEnv(env, "DB_DATABASE", target).write(toFile: tree.path + "/.env", atomically: true, encoding: .utf8)
            }
            return [made]
        } catch {
            return ["The database is not copied. \(error.localizedDescription.replacingOccurrences(of: "env failed: ", with: "")) \(CLI.configuredDatabase(tree) == target ? "" : shared)"]
        }
    }

    /// The database that addWorktree made for the worktree, or nil when the worktree uses another one.
    func ownDatabase(_ tree: Site) -> String? {
        guard let parent = tree.parent.flatMap({ name in sites().first { $0.name == name } }), let mine = CLI.configuredDatabase(tree), let source = CLI.configuredDatabase(parent),
              mine != source, mine == Self.worktreeDatabase(source, String(tree.name.dropLast(parent.name.count + 1))) else { return nil }
        return mine
    }

    /// Removes a worktree and, with `dropDatabase`, the database that Corral made for it. The branch stays.
    /// Git refuses when the worktree has changes that are not committed.
    func removeWorktree(_ tree: Site, dropDatabase: Bool) throws -> [String] {
        guard let parent = tree.parent.flatMap({ name in sites().first { $0.name == name } }) else { throw CorralError("\(tree.name) is not a Git worktree.") }
        let database = dropDatabase ? ownDatabase(tree) : nil
        let php = database == nil ? [] : try phpCommand(for: parent) // before Git removes anything
        do { _ = try git(["worktree", "remove", tree.path], in: parent.path) } catch {
            throw CorralError("Git did not remove the worktree. Commit or discard its changes first. \(error.localizedDescription)")
        }
        stopDev(tree.name)
        forgetSettings(tree)
        try apply()
        guard let database else { return [] }
        do { return [try sh("/usr/bin/env", CLI.database(php, config.mysql, "drop", database)).trimmingCharacters(in: .whitespacesAndNewlines)] }
        catch { return ["The database \(database) is not dropped. \(error.localizedDescription)"] }
    }
}

private extension String {
    var folder: String { (self as NSString).deletingLastPathComponent }
}
