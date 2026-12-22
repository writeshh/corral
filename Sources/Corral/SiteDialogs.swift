import SwiftUI

/// The questions that the site commands ask, and the sites opened last.
extension Model {
    /// Opens a site in the browser and puts it first in Recent Sites.
    func open(_ row: Snapshot.Row) {
        NSWorkspace.shared.open(row.url)
        let names = [row.id] + Self.recentNames.filter { $0 != row.id }
        UserDefaults.standard.set(names.prefix(8).joined(separator: "\n"), forKey: "recentSites")
        objectWillChange.send()
    }

    private static var recentNames: [String] { (UserDefaults.standard.string(forKey: "recentSites") ?? "").split(separator: "\n").map(String.init) }

    /// The newest first, without sites that are gone.
    var recentSites: [Snapshot.Row] { Self.recentNames.compactMap { name in snap.rows.first { $0.id == name } } }

    /// A dialog with one text field, and optional extras under it. The field is the accessory's first view.
    static func question(_ title: String, _ text: String, placeholder: String, button: String, extras: [NSView] = []) -> (alert: NSAlert, field: NSTextField) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        let field = NSTextField(string: "")
        field.placeholderString = placeholder
        field.setAccessibilityLabel(title)
        let stack = NSStackView(views: [field] + extras)
        stack.orientation = .vertical
        stack.alignment = .leading
        field.widthAnchor.constraint(equalToConstant: 320).isActive = true
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize) // an alert reads the frame, not the constraints
        alert.accessoryView = stack
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        return (alert, field)
    }

    /// The text, or nil after Cancel or for an empty text.
    private func answer(_ question: (alert: NSAlert, field: NSTextField)) -> String? {
        NSApp.activate()
        guard question.alert.runModal() == .alertFirstButtonReturn else { return nil }
        let answer = question.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return answer.isEmpty ? nil : answer
    }

    private func confirmed(_ title: String, _ text: String, button: String) -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func cloneQuestion(_ folders: [String]) -> (question: (alert: NSAlert, field: NSTextField), picker: NSPopUpButton, setUp: NSButton) {
        let picker = NSPopUpButton()
        folders.forEach { picker.addItem(withTitle: ($0 as NSString).abbreviatingWithTildeInPath) }
        picker.setAccessibilityLabel("Folder")
        picker.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true
        let setUp = NSButton(checkboxWithTitle: "Set up Laravel or WordPress (runs install scripts)", target: nil, action: nil)
        setUp.state = .on
        return (question("Clone a Repository", "Corral clones it with Git, serves it, and applies its .corral.json.", placeholder: "git@github.com:acme/blog.git",
                            button: "Clone", extras: (folders.count > 1 ? [picker] : []) + [setUp]), picker, setUp)
    }

    func cloneRepository() {
        let folders = snap.parked
        guard !folders.isEmpty else { error = "Park a folder first. Corral clones the repository into it."; return }
        let (question, picker, setUp) = Self.cloneQuestion(folders)
        guard let url = answer(question) else { return }
        let dir = folders[max(0, picker.indexOfSelectedItem)], wantsSetUp = setUp.state == .on
        run("Cloning \(Corral.cloneFolder(url) ?? "")") { c in
            // The app has no terminal, so Git must fail and not wait for a password or a host key.
            let quiet = ["env", "GIT_TERMINAL_PROMPT=0", "GIT_SSH_COMMAND=ssh -o BatchMode=yes"]
            let (site, notes) = try c.clone(url, into: dir, setUp: wantsSetUp) { try c.runStep(($0.first == "git" ? quiet : []) + $0, in: $1) }
            let text = (["\(c.host(site)) is ready."] + notes).joined(separator: " ")
            Task { @MainActor in self.notice = text }
        }
    }

    func newWorktree(_ row: Snapshot.Row) {
        let copy = NSButton(checkboxWithTitle: "Copy the MySQL database", target: nil, action: nil)
        copy.state = .on
        guard let branch = answer(Self.question("New Worktree of \(row.host)", "Corral makes the branch if it does not exist, and serves it as <branch>.\(row.host).", placeholder: "feature/login",
                               button: "Create", extras: [copy])) else { return }
        let site = row.site, database = copy.state == .on
        run("Making the worktree \(branch)") { c in
            let (tree, notes) = try c.addWorktree(site, branch: branch, database: database)
            let text = (["\(c.host(tree)) is ready."] + notes).joined(separator: " ")
            Task { @MainActor in self.notice = text }
        }
    }

    func removeWorktree(_ row: Snapshot.Row) {
        let site = row.site
        guard confirmed("Remove the worktree \(row.host)?", "Its folder and the database that Corral made for it are deleted. This cannot be undone. The branch stays. "
            + "Git refuses when the worktree has changes that are not committed.", button: "Remove") else { return }
        run("Removing \(row.host)") { c in
            let notes = try c.removeWorktree(site, dropDatabase: true)
            if !notes.isEmpty { Task { @MainActor in self.notice = notes.joined(separator: " ") } }
        }
    }

    func deleteSite(_ row: Snapshot.Row) {
        let site = row.site
        let ok = site.proxy == nil
            ? confirmed("Move \(row.host) to the Trash?", "The folder \((site.path as NSString).abbreviatingWithTildeInPath) goes to the Trash. The site's database stays.", button: "Move to Trash")
            : confirmed("Remove the proxy \(row.host)?", "The server that it points to is not changed.", button: "Remove")
        if ok { run(site.proxy == nil ? "Moving \(row.host) to the Trash" : "Removing \(row.host)") { try $0.deleteSite(site) } }
    }

    func setFavorite(_ row: Snapshot.Row, _ on: Bool) {
        let name = row.id
        run("Saving") { c in if on { c.config.favorites.insert(name) } else { c.config.favorites.remove(name) }; try c.save() }
    }

    func setGroup(_ row: Snapshot.Row, _ group: String?) {
        let name = row.id
        run("Saving") { c in c.config.groups[name] = group; try c.save() }
    }

    func newGroup(_ row: Snapshot.Row) {
        if let name = answer(Self.question("New Group", "The group shows above the parked folders in the site list. It goes away with its last site.", placeholder: "Clients", button: "Create")) { setGroup(row, name) }
    }
}

/// The favorite, group, worktree and delete commands of a site.
struct SiteOrganize: View {
    let row: Snapshot.Row
    @ObservedObject var model: Model

    var body: some View {
        let favorite = model.snap.favorites.contains(row.id), group = model.snap.groups[row.id]
        Button(favorite ? "Remove from Favorites" : "Add to Favorites", systemImage: favorite ? "star.slash" : "star") { model.setFavorite(row, !favorite) }
        Menu("Group", systemImage: "tray") {
            ForEach(Set(model.snap.groups.values).sorted(), id: \.self) { name in
                Toggle(name, isOn: Binding(get: { group == name }, set: { model.setGroup(row, $0 ? name : nil) }))
            }
            if group != nil { Button("Remove from Group") { model.setGroup(row, nil) } }
            Divider()
            Button("New Group…") { model.newGroup(row) }
        }
        if row.site.parent != nil {
            Button("Remove Worktree…", systemImage: "trash", role: .destructive) { model.removeWorktree(row) }
        } else {
            if row.site.proxy == nil && FileManager.default.fileExists(atPath: row.site.path + "/.git/HEAD") {
                Button("New Worktree…", systemImage: "arrow.triangle.branch") { model.newWorktree(row) }
            }
            Button(row.site.proxy == nil ? "Move to Trash…" : "Remove Proxy…", systemImage: "trash", role: .destructive) { model.deleteSite(row) }
        }
    }
}

/// The sites opened last, for the quick menu and the app menu.
struct RecentSitesMenu: View {
    @ObservedObject var model: Model

    var body: some View {
        if model.recentSites.isEmpty { Text("No site opened yet") }
        ForEach(model.recentSites) { row in Button(row.host) { model.open(row) } }
    }
}
