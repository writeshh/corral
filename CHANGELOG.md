# Changelog

All notable changes to this project are in this file.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
The project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Node.js versions: `corral node:install`, `node:uninstall`, `node:list`, and `node:use` manage official builds from nodejs.org. Corral also uses the versions that nvm installed, and does not change them. Settings > Tools has the same choices.
- A Node.js version for each site: `corral isolate-node`, or Node.js Version in the site menu, writes it to the site's `.nvmrc`. Dev servers, `corral run`, `corral laravel:setup`, and `node` in the terminal use that version. In other folders, your own Node.js runs as before, unless you choose a global version.
- `corral isolated-node` lists the sites with a `.nvmrc`, and `corral which-node` shows the `node` binary of a site. `corral sites --json` has the version as `node`.
- `cpx` runs a command of a Composer package without an install, for example `cpx laravel/pint`. Corral includes CPX, and Settings > Tools and `corral tools:update cpx` update it. It needs PHP 8.3 or newer.
- The PHP builds include dba, ffi, imap, ldap, and lz4. Run `corral php:install <version>` to get them, also for a version that you have. It keeps `php.ini`.
- The README explains how to load other extensions: from PECL, and Microsoft's sqlsrv and pdo_sqlsrv.

### Changed

- Commands that `corral` starts, for example with `corral run`, always find Corral's `php`, `composer`, `node`, and `npm` first, also when Corral is not in `PATH`.
- PHP 8.6 has the stable phpredis 6.4.0 in place of a pre-release.

### Fixed

- The app starts dev servers when nvm is only in `~/.zshrc`. Before, it did not find `npm`.

## [0.14.0] - 2026-12-22

### Added

- PHP 8.6. Its Xdebug (3.6.0alpha1) and phpredis (6.4.0RC3) are pre-releases, because no stable version supports PHP 8.6 yet.
- A click on a file in Insights opens it in your editor at the line: the source of a dump, the code that ran a query, and now also the files in log messages and stack frames. Before, only the file opened, and files in logs were plain text.
- Settings > General > Open files in, and `corral app --editor`, choose the editor. By default, Corral uses the app that opens `.php` files.
- Clone… in the main window (⇧⌘N) and `corral clone` clone a Git repository into the parked folder, serve it, apply its `.corral.json`, and set up a Laravel or WordPress project.
- New Worktree… in the menu of a site and `corral worktree` make a Git worktree with its own address, its own copy of the MySQL database, and copies of `.env`, `vendor`, and `node_modules`. `corral worktree:remove` removes the worktree and its database.
- Custom Valet drivers work: `LocalValetDriver.php` in a site folder, and `<Name>ValetDriver.php` in the Drivers folder of Corral. `corral drivers` lists them.
- Move to Trash… in the menu of a site and `corral delete` move the site folder to the Trash and remove the site's settings.
- Favorites and your own groups in the site list, also with `corral favorite` and `corral group`. The menu bar menu has Recent Sites.
- `corral secure --cert <file> --key <file>` serves a site with your own certificate.
- `corral directory-listing on`, and a switch in Settings > General, show the files of a folder that has no index file.
- `corral loopback <address>` moves the sites to another private address, for example one that a container can reach.

### Changed

- A folder name with other letters keeps them: `blåbär` is now `blåbär.test`. Before, it was `bl-b-r.test`. Isolate and secure such a site again.
- A new PHP version does not become the global version by itself. Before, all sites moved to the highest installed version if you never chose a global one.

### Fixed

- `corral share` with Expose works. Expose asked the wrong DNS server for the site, so the public URL never answered.
- A shared WordPress or Laravel site loads its CSS, scripts, and images for visitors, and its links work. Before, these addresses pointed to the `.test` name, which works only on your Mac. `corral share` now replaces them with the public address.

## [0.13.0] - 2026-12-22

### Added

- Link Folder in the app applies the `.corral.json` of the folder, like `corral link`: the PHP version, HTTPS, and the database. A notice shows the result.
- Insights > Requests records every test of a Laravel test run (PHPUnit or Pest), each as its own entry with the name of the test. Before, it recorded only the first test.
- Insights > Logs has a search field (⌘F). It searches all log files of the selected site and Corral's own logs, and lists the matches by file.
- Group Equal in Insights > Logs shows equal entries as one, with a count.

### Changed

- Insights > Logs reads a log file about 16 times faster, so the window stays smooth while a large log grows.

### Fixed

- The toolbar of Insights > Logs fits in a small window. Long site and file names get shorter there. Before, the Clear button was cut off.
- nginx errors that differ only in the connection number count as equal in Insights > Logs.
- A link to a folder with an invalid `.corral.json` is refused. Before, Corral saved the link, and then every later change failed until the file was correct.
- Some Laravel test runs with Pest recorded nothing in Insights > Requests. Composer's class loader ran before the one that Corral uses to find Laravel.

## [0.12.0] - 2026-12-22

### Added

- A Commands page in the main window (⌘K) lists every `corral` command in groups, with what it does and an example to edit. Copy copies the command line. Run runs it in the app and shows the output, or opens it in Terminal when it asks questions, runs until you stop it, or uses the current folder. Corral asks first before a command that removes or stops something. `corral help` shows the same list, in groups.
- Every setting of the app now has a command: `corral tld` (main and extra TLDs), `corral ini:get` and `corral ini:set` (php.ini values), `corral fpm` (the PHP-FPM pool), `corral dumps`, `corral mail:catch`, and `corral app` (open at login, show in the Dock, install updates automatically).
- `corral help` shows the commands in groups, such as Setup, Sites, PHP, and Databases.
- `corral db:config` sets the MySQL host, port, user, and password. The `db` commands, `wp:setup`, `laravel:setup`, the panel's setup actions, and `corral link` (for the database of `.corral.json`) use them. Before, Corral always used `127.0.0.1`, port 3306, user `root`, with no password.
- Settings > Tools has a MySQL section with the same host, port, user, and password as `corral db:config`.
- `corral check` tells you when the pf redirect to nginx is off, for example after a VPN or Docker app sets `skip on lo0`, and gives the command that fixes it.
- Dev servers for PHP sites: the `dev` command of `.corral.json` (for example `npm run dev`) runs in the background. It starts manually (`corral dev`), with Corral, or on the first request to the site, and then stops after 30 minutes without requests. The choice applies to all sites, or to one site. Commands: `dev`, `dev:stop`, `dev:list`, `dev:when`.
- `corral init` writes the PHP version, HTTPS setting, and MySQL database of a site to its `.corral.json`. On a new clone, `corral link` applies them: it isolates the PHP version, turns HTTPS on or off, and creates the database.
- Commands that run with Corral's `php` (for example `php artisan migrate`) record their queries for Insights, as `CLI <folder>: <command>`.
- `corral queries:watch` prints each request as Corral records it. `corral queries:analyze` shows N+1 queries, duplicate queries, slow queries, and slow HTTP calls in the newest requests, with the caller to fix. Both have `--json`. The MCP server has a `queries_analyze` tool.
- Magento 2 and Statamic sites work without `.corral.json`. Magento 2 is served from `pub/`, with the `/static` and `/media` rules of Magento's `nginx.conf.sample`. Statamic serves pages from its full static cache.
- `corral mail` has the filters `--to`, `--from`, and `--subject`. `corral mail:show` has `--format text|html|json`. `corral mail:latest` prints the newest message that matches, and `corral mail:delete` deletes one message. The MCP server has a `mail_latest` tool with JSON output.
- `corral php:update [version|all]` installs the newest build of each installed PHP version. It keeps `php.ini`.
- `corral ini [version]` opens `php.ini` in the editor of `$VISUAL` or `$EDITOR`, or in the default app.
- `corral parked`, `links`, and `proxies` list one kind of site setting. `corral which` shows the site that serves a folder, also from a subfolder. `corral which-php` shows the `php` binary of a site.
- `corral site:env` lists the `.env` values of the site in the current folder. `get`, `set`, and `unset` read or change one value. `set` quotes a value with spaces, `#`, or quotes.
- `--json` for `status`, `sites`, `secured`, and `php:list`. Scripts and coding agents can read the output without parsing tabs. Other commands reject the option.
- `corral tinker` runs `php artisan tinker` with the PHP version of the site.
- `corral edit` opens a site folder in the editor of `$VISUAL` or `$EDITOR`.
- `corral debug <script>` runs a PHP script with Xdebug, and `corral coverage <script>` runs it with `xdebug.mode=coverage`. Both use the PHP version and `php.ini` values of the site in the current folder, also from a subfolder.
- `corral share` shares a site on a public URL through `cloudflared`, `ngrok`, or `expose`. The tunnel sends the site's name to nginx, so nginx picks the site, also when the site uses HTTPS.
- `corral mcp` runs an MCP server for coding agents. Its tools list sites, show the status, restart the services, check the sites, change PHP versions and HTTPS, read queries and mail, and list and create databases.
- Corral serves each Git worktree of a site as a subdomain, for example `feature-login.blog.test` for the branch `feature/login`. A worktree uses the HTTPS setting and the PHP version of its site.
- The PHP builds have imagick and mongodb as shared extensions. Corral loads them in PHP-FPM and in the `php` command. Update each PHP version in Settings > PHP to get them.
- `corral db:list`, `db:create`, and `db:drop` manage the databases on the local MySQL server, with no `mysql` client. `corral db` opens a database in the app for `mysql://` links, for example TablePlus. Without a name, each command uses the database of the site in the current folder.

### Fixed

- The text fields in Settings have the design style and a fixed width again. A lost line break had put the style in a comment.
- In a folder that Corral serves through a symlink, `which`, `init`, `site:env`, and the `db` commands found no site. They now compare the real paths.
- PHP URLs with a path after the script, such as `/update.php/selection` in Drupal or `/index.php/admin` in Craft and Joomla, gave 404 or the front page. They now run that script and set `PATH_INFO`.

## [0.11.1] - 2026-11-26

### Security

- nginx 1.30.8 replaces 1.30.6. It fixes 11 vulnerabilities, for example CVE-2026-123007 and CVE-2026-123633 in HTTP/2 and CVE-2026-125283 in `try_files` with `alias`.
- nginx links OpenSSL 3.5.9 (LTS) in place of 3.6.5. OpenSSL 3.6 reached its end of life in November 2026 and gets no more security fixes.
- The bundled Composer is 2.11.3 in place of 2.11.1. 2.11.2 and 2.11.3 fix arbitrary code execution and credential leaks (GHSA-374h-4mh9-7rpm, GHSA-jhfp-4ppm-crmm, GHSA-w6hj-6587-3jh5, GHSA-x82q-x274-r6pq).
- PHP builds link OpenSSL 3.5.9 and SQLite 3.54.1. Before, the pre-built libraries of static-php-cli gave them OpenSSL 3.6.2 and SQLite 3.45.2, which miss many security fixes. Update each PHP version in Settings > PHP after the next PHP build.

## [0.11.0] - 2026-11-23

### Added

- The site list shows the favicon of each site. Corral reads `/favicon.ico` from the running site. A redirect stays on the local host, so no request leaves the Mac.
- The site list shows the kind of each project: Laravel, WordPress, Payload, Next.js, Tauri, React Native, Swift, Rust, Go, Flutter, Python, PHP, Node or HTML.
- The site list shows the version of WordPress, Laravel, Payload, Next.js, Tauri and React Native. The PHP version of the site is in the tooltip.

### Changed

- The favicon replaces the kind tile at the start of each row. The kind shows as a colored label next to the version.
- A site that does not run on PHP shows no PHP version. A pinned PHP version stays visible as a badge.

## [0.10.0] - 2026-11-23

### Added

- Logs shows each entry as time, level and message. A filter shows all entries, only warnings, or only errors, with a count of the errors.
- Equal log entries that follow each other show as one entry with a count.

### Changed

- Log messages show without HTML tags, and paths show without the site folder. The time is local time. The full time stamp is in the tooltip.
- The Logs toolbar shows the file name, not the full path, and "Follow Browser" has a label.
- The Insights views use the buttons, switches and status colors of the Corral design system.
- ⌘Q in the main window or Settings closes the Corral windows, and Corral stays in the menu bar. "Quit Corral" in the quick menu quits Corral.

## [0.9.0] - 2026-11-10

### Added

- A main window with a sidebar: Sites, and the Insights views (Dumps, Requests, Profiles, Logs, Mail). "Open Corral" (⌘O) in the menu bar opens it.
- The site list shows the PHP version and the folder of each site.
- An app menu while the main window is open. The Services menu starts, stops and restarts the services and sets the global PHP version. The View menu changes the view (⌘1 to ⌘6).

### Changed

- The menu bar icon opens a quick menu: the status, three buttons (Restart, Park Folder, Config), and the commands. The site list and its filter moved to the main window.
- A click selects a site, and a double-click opens it. Before, a click opened it.
- The main window and the Settings window use the Corral design system in light and dark mode: its colors, tabs, cards, switches, fields and buttons.
- In Settings, the help text is in the row that it explains, and the "No changes" label is gone. Apply is off until a value changes.
- The Insights window is now part of the main window. ⌘I opens the Insights view that you used last.
- The quick menu header has a quiet stop button while the services run, and a Start button when they are stopped. It names a stopped service in yellow. The row of service names is gone.
- Status colors are separate from the orange accent: teal for running, yellow for a stopped service.
- Site type tiles have a neutral background, and only the letter or symbol has a color.

## [0.8.0] - 2026-11-10

### Added

- In the panel's filter, Return opens the first matching site.
- "Copy URL" says "Copied <url>" in the panel header.
- Settings > Sites has "Link Folder…", and the setup banner has "Quit Herd" while Herd holds `.test`.
- The mail list in Insights works like Finder: arrows, Space for Quick Look, Delete, and Return or a double-click to preview.
- Requests shows the HTTP status of each request, orange for 4xx and red for 5xx.

- `corral check` requests every PHP site and shows each one that does not work, with the likely cause. It is the same check as the last step of `migrate:herd`.

### Changed

- Panel rows are one line, with a tile for the site type: L for Laravel, W for WordPress, an arrow for a proxy, </> for other PHP sites. About 10 sites fit instead of 6. The path is in the tooltip, and only a pinned PHP version shows.
- The panel header sums up the services with one colored dot and says how many stopped. Services show as a dot and a name, and a stopped one turns orange.
- Requests reads as a table: method and status have fixed columns, so the URLs line up.
- Mail in Insights shows the sending site as a tag, and times such as "2 min ago" for today's mail.
- Mail and profiles go to the Trash instead of being deleted. "Clear" now only clears a view. The buttons that remove files say "Move All to Trash".
- "Remove" in Settings > PHP is "Remove…" and asks first. The alert names the sites that use the version, and the version they switch to.
- Settings and Insights show when a job is done, and show notices too. The panel header shows "<job>: done".
- "Send Mail to Corral" turns on mail capture.
- One name for each action: "Show in Finder", "Park Folder…", "Show Config Folder in Finder". "Set Up WordPress" and "Set Up Laravel" have no "…", because they start at once.

### Fixed

- Two jobs at once ended the spinner when the first one ended.
- A notice from the app, such as "Restarted nginx", could replace the result of a user action, such as the password of a new WordPress site.
- The mail and dump switches showed "on" while a taken port kept Corral from listening.
- "Settings for" in Settings > PHP dropped edits that were not applied. It now asks first, and Apply says that it saves both sections.
- A filter that matched no site showed an empty list. The panel now says so, and the filter clears when the panel closes.
- The log view jumped to the last line every 2 seconds, also while you read earlier lines.
- "Serve .test instead of Herd" showed without Herd, and the panel and Settings used different rules for it.
- Adding a proxy cleared the fields before the save, so an error lost the text.
- The Xdebug fields stayed editable while the pool was off.
- VoiceOver read empty labels on the Apply rows and the browser toggle.
- The site check at the end of `migrate:herd` no longer reports slow sites as "no response". A site that does not answer within 20 seconds, while other sites load, gets one more request alone, with 60 seconds.

## [0.7.0] - 2026-11-10

### Added

- `corral mail:wait [inbox] [--timeout s]` waits for the next caught mail and prints it. A test can sign up a user, then wait for the welcome mail.
- `corral mail:attachments [n] [folder]` saves the attachments of a caught message, with their original names.
- "Send Mail to Corral" and the new `corral mail:use` also work for WordPress. Corral adds a must-use plugin that sends `wp_mail()` to Corral, with the site name as the inbox.

### Fixed

- An empty box no longer shows in front of the menu bar panel when it first opens after a launch. macOS password AutoFill took the "Filter sites" field for a login field and opened its suggestion window. The field is now a search field, which AutoFill skips.

## [0.6.1] - 2026-11-10

### Fixed

- A proxy site works when its server listens only on `::1`. Vite, Astro, and other Node servers do this for `localhost`. nginx tries `127.0.0.1` first, then `::1`.
- `corral run` gives the port to Vite and Astro with `--port` and `--host 127.0.0.1`, also through a `package.json` script. They do not read `PORT`.
- A `corral run` that was killed with SIGKILL no longer leaves its proxy. The menu bar app puts the old proxy back within 15 seconds, and `corral start` does it too.
- `corral run` prints its address before the server output, also when the output goes to a pipe.

## [0.6.0] - 2026-11-10

### Added

- The PHP builds include Xdebug 3.5.3 as a shared extension (`xdebug.so` next to `php`). PHP loads it only when `php.ini` asks for it.
- A debug pool for Xdebug. A second PHP-FPM for each PHP version loads Xdebug. nginx sends a request to it only with an `XDEBUG_SESSION` or `XDEBUG_TRIGGER` cookie or query argument. Normal requests run without Xdebug.
- Settings > PHP > Xdebug and `corral xdebug [on|off]` turn the pool on or off. They set the mode, client host, client port, and when a session starts.
- Settings > PHP shows "Get Xdebug" next to an installed PHP version whose build has no Xdebug. It installs the same version again from the newest builds. `corral xdebug` says to run `corral php:install` in this case.
- The panel shows each debug pool as `php <version> debug`, and Corral restarts a debug pool that stops.
- `corral run <command>` runs a development server on a free port and serves it at `https://<folder>.test` while it runs. `--name` and `--port` change the name and the port.
- `corral new <name>` creates a Laravel project with the bundled installer in the parked folder, serves it over HTTPS, and sets `APP_URL`. Corral adds `--no-boost` unless you pass `--boost`.
- `corral mail`, `mail:show`, `mail:links`, and `mail:clear` list, print, and delete the mail that Corral caught. `mail:links` undoes quoted-printable, so a wrapped link prints whole.
- `corral wp:import <dump>` and "Import Database…" in the site menu import a SQL dump (`.sql` or `.sql.gz`) into a WordPress site with `mysqli`, then replace the old address with `https://<site>.test` through `wp search-replace`.
- Insights > Queries, `corral queries [on|off]`, and `corral queries:list`: Laravel and WordPress sites record each SQL query with its time and caller. Insights marks slow queries and counts repeated ones.
- The Xdebug profiler: with `--profile on` (or the switch in Insights > Profiles or Settings), an `XDEBUG_PROFILE` cookie or query argument sends a request to the debug pool, which writes a cachegrind file to `profiles`. Insights > Profiles lists, opens, and deletes the files. `corral profile <url>` profiles one request. Corral deletes profiles after 7 days, and the oldest ones above 1 GB.
- Settings > Tools > New WordPress sites and `corral wp:defaults` set the admin user, password, email, locale, and table prefix that `wp:setup` and "Set Up WordPress…" use. The locale also selects the WordPress download and the site language.
- `corral uninstall:herd` and "Uninstall Herd…" in the panel remove Herd after a move, following Herd's own uninstall script. Herd.app and its folder go to the Trash. Herd Pro data and the Laravel Valet CA each need their own confirmation, and `/etc/resolver/test` stays when it points to Corral.
- Editor detection: while a program listens on the Xdebug client port on this Mac, every PHP request goes to the debug pool, with no cookie. The app checks every 2 seconds and says when this changes. `corral xdebug --detect on|off` and Settings > PHP > Xdebug turn it on or off.
- `corral uninstall:herd` moves Herd's nvm (Node.js versions and global npm packages) to `~/.nvm` and loads it from the shell file, so `node`, `npm`, and global CLIs keep working without Herd.
- Insights > Requests (before: Queries) also records outgoing HTTP calls for Laravel and WordPress, and cache and queue events for Laravel. Each request shows them in sections, with failed and slow HTTP calls marked, and cache events grouped by key.
- Proxy sites send a `localhost` origin to the `/_next` paths when the page comes from the site itself. Next.js hot reload then works on `.test` names without `allowedDevOrigins`.

### Changed

- "Check for Updates" in Settings > About shows its result next to the button: checking, up to date, or the new version with an "Update and Restart" button. A manual check no longer installs by itself. Before, the result showed only in the menu bar panel.
- After an automatic update, the panel says which version Corral updated to.
- Settings > About no longer shows the "Telemetry" row. Corral still sends no telemetry.
- `corral wp:setup`, `corral laravel:setup`, and the panel's setup actions create the database with Corral's PHP (`mysqli`). They no longer need the `mysql` client.

### Fixed

- The menu bar app reads `config.json` again after a `corral` command changes it. Before, the app kept the copy it read at launch. It did not see changes such as `corral xdebug on` or `corral link`, and a later change in the app wrote the old copy back.
- Recording requests no longer causes a "Constant SAVEQUERIES already defined" warning in a WordPress site whose `wp-config.php` defines `SAVEQUERIES`. The site's own value counts.
- Section footers in Settings are aligned to the leading edge. The Settings window aligned multi-line footers to the right.
- Settings > General no longer shows the main TLD as an extra TLD. Corral drops an extra TLD that is the same as the main TLD, for example after the main TLD changed from `internal` to `test`.
- The menu bar app no longer changes `~/.zshrc` when it runs with a Corral home other than the default one (`CORRAL_HOME`, tests). Before, it put that home's `bin` folder first in `PATH`.
- The Insights window shows errors from its dumps and mail switches. Before, they showed only in the menu bar panel.
- The PHP build script uses the PHP version that it is asked for. Before, a cached source of another version was reused, and the weekly build did not pick up new patch releases.

## [0.5.0] - 2026-11-04

### Added

- `corral wp:setup [name]` sets up WordPress in the current folder: database, core files, `wp-config.php`, HTTPS, and debug settings.
- `corral laravel:setup [name] [--seed]` sets up a cloned Laravel project: Composer packages, `.env`, app key, database, migrations, npm build, and HTTPS.
- Corral.app includes Composer, WP-CLI, and the Laravel installer. The commands `composer`, `wp`, and `laravel` are in Corral's `bin` folder and run on the global PHP version.
- Settings > Tools and `corral tools:update` update these tools. Each download is checked against a SHA-256. `corral tools` shows the versions.
- A GitHub workflow builds the Laravel installer into one phar and publishes it to the `tools` release.
- The site menu in the panel has "Set Up WordPress…" and "Set Up Laravel…". They run the steps of `corral wp:setup` and `corral laravel:setup`.
- The panel and `corral sites` list the apps that portless serves, with their addresses.

## [0.4.0] - 2026-11-03

### Added

- Corral looks for a new release on GitHub when it starts and then once a day. It downloads the release, checks the SHA-256 checksum, replaces the app, and opens it again. Settings > About has a switch to turn off the automatic install, a "Check for Updates" button, and an "Update to" button.
- `corral update` installs the newest release.

### Fixed

- The `corral` command in a terminal finds the nginx and dnsmasq inside Corral.app. Before, it failed with "nginx not found" when it ran through the `bin/corral` link, and it could break that link.

## [0.3.1] - 2026-11-02

### Fixed

- A site address without a trailing slash, for example `https://shop.test/wp-admin`, redirects to the same host. Before, the redirect added the internal port 8543 or 8180, and the page did not load.

## [0.3.0] - 2026-11-02

### Added

- The Logs tab has a "Follow browser" button. It picks the site that your browser shows. It works with Safari, Chrome, Brave, Edge, Arc, Dia, and Vivaldi.
- The Logs tab has a search field for the site list. Return picks the first match.

### Fixed

- The Logs tab keeps its site, its file, and the Clear state after a switch to another tab. The site and file also stay after a restart.
- The Logs tab shows the newest line when a log opens.

## [0.2.0] - 2026-10-29

### Added

- The panel shows the progress of the site check after a move from Herd, for example "Checking sites 12/133".

### Changed

- The site check after a move from Herd requests the sites in parallel. With 133 sites, the check takes approximately 33 seconds, not several minutes.

### Fixed

- The site check after a move from Herd uses the browser address, 127.0.0.2. Before, a pf rule dropped the direct requests to nginx, and each site showed "no response".
- Only one menu bar app runs at a time. Before, `corral` without arguments in a terminal started a second app. Now it shows the help.

## [0.1.0] - 2026-10-29

### Added

- Menu bar app with service status, a site list, HTTPS toggles, and PHP version pickers.
- `corral` command-line interface.
- Parked folders and linked sites on the `.internal` domain, with subdomain support.
- HTTPS with a local certificate authority.
- Global PHP version and PHP versions for each site.
- `corral install` and `corral uninstall` for DNS and ports 80 and 443. They use one administrator prompt.
- `bundle.sh` to build `Corral.app`.
- nginx and dnsmasq inside `Corral.app`, compiled from source by `scripts/build-deps.sh`. Homebrew is not necessary.
- `corral php:install` and `corral php:uninstall` for static PHP builds from static-php-cli.
- `php`, `php84`-style, and `corral` commands in `~/Library/Application Support/Corral/bin`.
- "Install PHP" menu in the menu bar app.
- WordPress detection with nginx rules for multisite in subdirectories.
- `web/` document root for Craft CMS, Drupal, and Bedrock.
- `.corral.json` site settings for the document root and extra nginx directives.
- `corral proxy` and `corral unproxy` for development servers, with WebSocket support. This includes portless apps on `*.localhost`.
- Each site also answers `<site>.test`. `corral takeover` sends `.test` to Corral, and `corral handback` gives it back to Laravel Herd. The menu bar app has the same switch.
- `corral import:herd` copies the parked folders, links, secured sites, and global PHP version from Laravel Herd.
- `corral start` renews site certificates that expire within 30 days. `corral secured` lists the expiry date of each certificate.
- Settings window (⌘,) with tabs for General, PHP, Sites, Certificates, and About. Sites lists parked folders, links, and proxies, with add and remove buttons.
- "Open Corral at login" switch. The app starts the services again if they ran before, and restarts a service that stops.
- Extra TLDs (`aliases` in `config.json`, Settings > General) and extra names for each site (`domains` in `.corral.json`).
- PHP and PHP-FPM settings for each version in Settings > PHP. Corral checks the values with PHP and `php-fpm -t` before it saves them.
- `php` values in `.corral.json` for one site. The site gets its own PHP-FPM pool.
- `corral migrate:herd` and "Move from Herd…" in the app: copy the Herd setup, quit Herd, take over `.test`, and check each site. `--dry-run` shows the changes first. `--undo` gives `.test` back.
- Insights window (⌘I) with dumps from `dump()` and `dd()`, site and service logs, and caught mail on `127.0.0.1:2525`.
- "Send Mail to Corral" in the menu of a Laravel site. It changes the `MAIL_` values in `.env` and keeps a backup.
- App icon: a hexagon "C" with an orange site, in a light and a dark version. The Dock icon follows the system appearance.
- The menu bar and the panel header show the app icon. The menu bar icon dims when the services stop.
- Corral shows in the Dock and in ⌘-Tab while a Corral window is open. "Show Corral in the Dock" keeps it there.
- Corral writes its `bin` folder to the end of `~/.zshrc`, so `php` in a terminal runs Corral's build. `corral uninstall` removes the line.
- Settings shows the full PHP version, for example 8.4.27. "Update to" shows only when a newer build exists.
- The panel groups sites by parked folder. Each group opens and closes.
- Insights colours dumps by token type and logs by level. A dump shows its request method and a link to its source file.

### Changed

- New installations use `.test` as the main TLD, like Herd. A `config.json` from an earlier build keeps `.internal`, with `.test` as the second TLD.
- `corral install` writes one resolver file for each TLD in use. `corral uninstall` removes each resolver file that points to Corral.
- `corral import:herd` also copies the PHP version of each site, proxies, and `php.ini` values.
- `corral php:install` uses Corral's own PHP builds, with a SHA-256 checksum check. The builds include mysqli, intl, and sodium, so WordPress works. `scripts/build-php.sh` and `.github/workflows/php.yml` make the builds.
- The menu bar app is now a panel with a site list, service status, inline errors, and an empty state. Slow work, such as a PHP download, runs in the background, so the panel does not freeze.
- Corral uses only its own PHP builds. It ignores Homebrew PHP and other PHP installs. A site on a Homebrew version uses the global version until you install Corral's build of that version.
- The app uses Corral orange as its accent colour. Errors, notices, and empty states have one shared look. The Insights tabs are in the window toolbar.

### Fixed

- PHP-FPM starts again after its master process stopped. Before, the old workers kept the socket and the start failed.
- The default `php.ini` for Corral's PHP builds uses the values of Laravel Herd: `memory_limit` 1024M, `max_execution_time` 600, and `output_buffering` 4096. Before, early deprecation notices could break redirects and hide the real HTTP status.
- A Herd resolver file for the same domain no longer counts as a Corral installation.
- `corral uninstall` removes only resolver files that point to Corral.
- Sites with `DB_HOST=localhost` find the MySQL socket of DBngin and Herd.
- Folder names keep their dots, as in Herd and Valet. `crm.pigment` is `crm.pigment.internal`.
- A `config.json` from an older version no longer resets the settings. Corral does not overwrite a `config.json` that is not valid.
- Dumps from sites with symfony/var-dumper 5.4 or 6.0 show in Insights. Before, PHP deprecation notices broke the decoder output.
- PHP updates read a fresh build list. Before, GitHub's cache could serve an old list, and the update said that no build existed.
- The menu bar panel shrinks after a banner closes, and the site list text is sharp.
- Port numbers show without a thousands separator, for example 2525.

[Unreleased]: https://github.com/writeshh/corral/compare/v0.14.0...HEAD
[0.14.0]: https://github.com/writeshh/corral/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/writeshh/corral/compare/v0.12.0...v0.13.0
[0.12.0]: https://github.com/writeshh/corral/compare/v0.11.1...v0.12.0
[0.11.1]: https://github.com/writeshh/corral/compare/v0.11.0...v0.11.1
[0.11.0]: https://github.com/writeshh/corral/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/writeshh/corral/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/writeshh/corral/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/writeshh/corral/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/writeshh/corral/compare/v0.6.1...v0.7.0
[0.6.1]: https://github.com/writeshh/corral/compare/v0.6.0...v0.6.1
[0.6.0]: https://github.com/writeshh/corral/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/writeshh/corral/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/writeshh/corral/compare/v0.3.1...v0.4.0
[0.3.1]: https://github.com/writeshh/corral/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/writeshh/corral/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/writeshh/corral/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/writeshh/corral/releases/tag/v0.1.0
