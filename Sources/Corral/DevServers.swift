import Foundation

/// Dev servers: the `dev` command of a site's .corral.json (for example "npm run dev"), run in the background.
/// When it starts comes from `config.devStart`, or from `config.devStartSites` for one site:
/// - corral: with the services (`corral start`, and each change while Corral runs)
/// - visit: on the first request to the site. It stops after `devIdle` without requests. The menu bar app watches.
/// - manual: only `corral dev` or "Start Dev Server"
/// `corral stop` stops them all. A restart leaves them running.
enum DevStart: String, Codable, CaseIterable, Sendable {
    case corral, visit, manual

    var title: String {
        switch self {
        case .corral: "With Corral"
        case .visit: "On First Visit"
        case .manual: "Manually"
        }
    }
}

extension Corral {
    // ponytail: a fixed idle time. Make it a setting if 30 minutes is wrong for someone.
    static let devIdle: TimeInterval = 30 * 60

    var devDir: String { run + "/dev" } // not in run/: stop() sends SIGTERM to each pid file there, not to the process group
    func devPid(_ name: String) -> String { "\(devDir)/\(name).pid" }
    func devLog(_ name: String) -> String { "\(logs)/dev-\(name).log" }
    /// nginx adds a line for each request of a site in visit mode. devTick empties it.
    func devVisits(_ name: String) -> String { "\(devDir)/\(name).visits" }

    func devStart(_ site: Site) -> DevStart { config.devStartSites[site.name] ?? config.devStart }

    /// The site has a dev command, and the command starts on a visit.
    func watchesVisits(_ site: Site) -> Bool { site.proxy == nil && site.overrides.dev != nil && devStart(site) == .visit }

    /// The process group of the command still has a process. npm can stop while its node child runs on.
    func isDevRunning(_ name: String) -> Bool { readPid(devPid(name)).map { kill(-$0, 0) == 0 } ?? false }

    func startDev(_ site: Site) throws {
        guard let command = site.overrides.dev, !command.isEmpty else {
            throw CorralError("\(site.name) has no dev command. Add \"dev\": \"npm run dev\" to \(site.path)/.corral.json.")
        }
        if isDevRunning(site.name) { return }
        try mkdirs(devDir)
        try mkdirs(logs)
        touchVisits(site.name) // a start counts as a visit, so the idle time starts now
        // A login shell, so the app gets the PATH of ~/.zprofile (nvm in ~/.zshrc is not read). Corral's bin/ comes first,
        // and its node and npm use the version in the site's .nvmrc.
        // set -m gives the command its own process group: stopDev stops npm and the node processes it starts.
        // The command runs in the background of this sh, which exits at once, so launchd reaps it, not Corral.
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        try sh("/bin/sh", ["-c", #"set -m; cd "$1" || exit 1; [ -z "$7" ] || echo "$7" >>"$4"; CORRAL_BIN="$5" "$2" -lc 'export PATH="$CORRAL_BIN:$PATH"; '"$3" </dev/null >>"$4" 2>&1 & echo $! >"$6""#,
                           "sh", site.path, shell, command, devLog(site.name), binDir, devPid(site.name), nodeNote(site.path) ?? ""])
    }

    func stopDev(_ name: String) {
        guard let pid = readPid(devPid(name)) else { return }
        kill(-pid, SIGTERM)
        for _ in 0..<30 where kill(-pid, 0) == 0 { usleep(100_000) }
        if kill(-pid, 0) == 0 { kill(-pid, SIGKILL) }
        try? FileManager.default.removeItem(atPath: devPid(name))
    }

    func stopAllDev() {
        for f in (try? FileManager.default.contentsOfDirectory(atPath: devDir)) ?? [] where f.hasSuffix(".pid") {
            stopDev(String(f.dropLast(4)))
        }
    }

    /// Starts the dev servers of the sites in corral mode. `start()` calls it.
    func startDevWithCorral(_ sites: [Site]) {
        for site in sites where site.proxy == nil && site.overrides.dev != nil && devStart(site) == .corral {
            try? startDev(site)
        }
    }

    private func touchVisits(_ name: String) {
        let file = devVisits(name)
        if !FileManager.default.fileExists(atPath: file) { FileManager.default.createFile(atPath: file, contents: nil) }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file)
    }

    /// Visit mode, a few seconds apart: a request since the last tick starts the command, and a site with no request
    /// for `devIdle` stops it. The file time is the time of the last request. Returns true when something started or stopped.
    @discardableResult
    func devTick(now: Date = Date()) -> Bool {
        var changed = false
        for site in sites() where watchesVisits(site) {
            let file = devVisits(site.name)
            let attributes = try? FileManager.default.attributesOfItem(atPath: file)
            if (attributes?[.size] as? Int ?? 0) > 0 {
                truncate(file, 0) // nginx appends (O_APPEND), so its next line starts at 0
                if !isDevRunning(site.name) { changed = (try? startDev(site)) != nil || changed }
            } else if isDevRunning(site.name), let last = attributes?[.modificationDate] as? Date, now.timeIntervalSince(last) > Self.devIdle {
                stopDev(site.name)
                changed = true
            }
        }
        return changed
    }
}
