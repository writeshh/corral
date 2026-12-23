# Corral

Corral is a local PHP development environment for macOS.
It serves each project folder at its own domain, for example `http://blog.test`.
Corral is a menu bar app and a command-line tool in one binary.

Corral does not collect telemetry.
Corral connects to the internet only to install a PHP version and to look for a new release of Corral on GitHub.

## Features

- Serve every subfolder of a "parked" folder as `<folder>.test`.
- Link a single folder to a domain name.
- Serve sites over HTTPS with certificates from a local certificate authority (CA).
- Use one global PHP version, or pin a different version to a site.
- Answer subdomains, for example `api.blog.test`.
- Serve each Git worktree of a site as a subdomain, for example `feature-login.blog.test`.
- Control everything from the menu bar or from the `corral` command.
- Include nginx and dnsmasq. Install PHP with one command.
- Move from Laravel Herd in one step, or run next to Herd.
- Change PHP and PHP-FPM settings in a settings window.
- Debug with Xdebug in a separate PHP-FPM pool. Normal requests run without Xdebug.
- See `dump()` output, logs, and caught mail in Insights. Herd has these features only in Herd Pro.
- Open at login, and restart a service that stops.

## Requirements

- macOS 14 or later
- Apple silicon
- Xcode or the Xcode Command Line Tools, to build Corral

## Installation

1. Build the app. The first build compiles nginx and dnsmasq from source. This takes approximately one minute.

   ```sh
   ./bundle.sh
   ```

2. Install PHP. This step also adds the `corral` and `php` commands to `~/Library/Application Support/Corral/bin`.

   ```sh
   ./Corral.app/Contents/MacOS/Corral php:install 8.5
   ```

3. Open a new terminal. Corral adds this line to the end of `~/.zshrc` when it starts:

   ```sh
   export PATH="$HOME/Library/Application Support/Corral/bin:$PATH"
   ```

   The line comes after the Herd and Homebrew lines, so `php` runs Corral's build.
   Corral moves an older Corral line to the end and keeps the first original file as `~/.zshrc.corral.bak`.

4. Configure macOS networking. Corral asks for your administrator password one time:

   ```sh
   corral install
   ```

5. Start the services:

   ```sh
   corral start
   ```

6. Open `Corral.app` to show the menu bar icon.

Corral creates the folder `~/Corral` on first launch.
Each subfolder of `~/Corral` becomes a site.

## Usage

| Command | Effect |
|---|---|
| `corral park [dir]` | Serve each subfolder of `dir` as `<folder>.test`. |
| `corral forget [dir]` | Stop serving the subfolders of `dir`. |
| `corral link [name]` | Serve the current folder as `<name>.test`. It applies the PHP version, HTTPS, and database of the folder's `.corral.json`. See [Site settings](#site-settings). |
| `corral init` | Write the PHP version, HTTPS setting, and MySQL database of the site in the current folder to its `.corral.json`. |
| `corral unlink [name]` | Remove a linked site. |
| `corral proxy <name> <url>` | Serve a development server as `<name>.test`. |
| `corral unproxy <name>` | Remove a proxy site. |
| `corral run [--name n] [--port p] <command>` | Run a development server and serve it at `https://<folder>.test` while it runs. |
| `corral dev [site]`, `corral dev:stop [site]` | Start or stop the `dev` command of a PHP site in the background. See [Dev servers of PHP sites](#dev-servers-of-php-sites). |
| `corral dev:list` | List the sites with a `dev` command, when the command starts, and if it runs. |
| `corral dev:when <corral\|visit\|manual> [site]` | Choose when `dev` commands start, for all sites or for one site. `corral dev:when default <site>` removes the choice of a site. |
| `corral sites` | List all sites with their URL, PHP version, and document root. Also lists portless apps. |
| `corral parked`, `corral links`, `corral proxies` | List the parked folders, the linked folders, or the proxy sites. |
| `corral which [folder]` | Show the site that serves a folder (the current folder by default), with its document root. |
| `corral which-php [site]` | Show the `php` binary of a site. |
| `corral site:env [list]` | List the values in the `.env` file of the site in the current folder. `site:env get <KEY>`, `site:env set <KEY> <value>`, and `site:env unset <KEY>` read or change one value. |
| `corral check` | Request every PHP site and show each site that does not work, with the likely cause, for example a missing database. |
| `corral secure [site]` | Serve a site over HTTPS. |
| `corral unsecure [site]` | Serve a site over HTTP. |
| `corral secured` | List secured sites with the expiry date of each certificate. |
| `corral use <version>` | Set the global PHP version, for example `8.4`. |
| `corral isolate <version> [site]` | Pin a PHP version to one site. |
| `corral unisolate [site]` | Use the global PHP version for a site again. |
| `corral php:list` | List the installed PHP versions. |
| `corral php:install <version>` | Download and install a PHP version, for example `8.4`. |
| `corral php:update [version\|all]` | Install the newest build of a PHP version, or of every installed version. |
| `corral ini [version]` | Open `php.ini` of a version in the editor of `$VISUAL` or `$EDITOR`, or in the default app. Without a version, Corral uses the PHP of the site in the current folder. |
| `corral ini:get [key] [--php ver]` | Show a `php.ini` value. Without a key, show the values of Settings > PHP. |
| `corral ini:set <key> <value> [--php ver]` | Change a `php.ini` value after PHP accepts it, then reload PHP-FPM. `upload_max_filesize` also sets `post_max_size`. |
| `corral fpm [--php ver] [--pm p] [--max-children n] [--timeout s] [--slowlog s]` | Set the PHP-FPM pool of a version, as in Settings > PHP. Without options, show it. |
| `corral php:uninstall <version>` | Remove a PHP version that Corral installed. |
| `corral node:list` | List the Node.js versions that Corral and nvm installed. See [Node.js versions](#nodejs-versions). |
| `corral node:install [version]` | Download a Node.js version, for example `24`, `22.11.0`, or `lts/*`. Without a version, Corral uses the `.nvmrc` of the current folder, else the newest LTS version. |
| `corral node:uninstall <version>` | Remove a Node.js version that Corral installed, with its global npm packages. |
| `corral node:use <version\|system>` | Set the global Node.js version. `system` (the default) uses your own Node.js. |
| `corral isolate-node <version> [site]` | Give a site its own Node.js version, in its `.nvmrc`. |
| `corral unisolate-node [site]` | Remove the `.nvmrc` of a site. |
| `corral isolated-node` | List the sites with a `.nvmrc` and the version that each one uses. |
| `corral which-node [site]` | Show the `node` binary of a site, or of the current folder. |
| `corral xdebug [on\|off]` | Turn the Xdebug debug pool on or off. See [Xdebug](#xdebug). |
| `corral wp:setup [name]` | Set up WordPress in the current folder. See [WordPress setup](#wordpress-setup). |
| `corral profile <url>` | Profile one request with Xdebug and print the cachegrind file. See [Profiler](#profiler). |
| `corral profiles` | List the profiler files. |
| `corral queries [on\|off]` | Record the SQL queries, HTTP calls, and cache and queue events of Laravel and WordPress requests. See [Insights](#insights). |
| `corral dumps [on\|off]` | Send `dump()` and `dd()` output to Insights > Dumps, not to the page. |
| `corral queries:list [n]` | Print what the newest `n` requests recorded. |
| `corral queries:watch [--json]` | Print each new request as Corral records it, until you press Ctrl-C. With `--json`, each request is one JSON line. |
| `corral queries:analyze [n] [--json]` | Show the problems in the newest `n` requests (20 by default): N+1 queries, duplicate queries, slow queries (100 ms or more), and slow HTTP calls (1 s or more). |
| `corral wp:defaults [options]` | Show or change the admin user, password, email, locale, and table prefix of `wp:setup`. |
| `corral wp:import <dump> [name]` | Import a SQL dump into a WordPress site and change its address to `<name>.test`. See [WordPress setup](#wordpress-setup). |
| `corral new <name> [options]` | Create a Laravel project in the parked folder and serve it over HTTPS. See [New Laravel projects](#new-laravel-projects). |
| `corral laravel:setup [name] [--seed]` | Set up a cloned Laravel project in the current folder. See [Laravel setup](#laravel-setup). |
| `corral mail [inbox] [--to t] [--from f] [--subject s]` | List the mail that Corral caught, newest first. The filters match a part of the header, in any case. The numbers stay the same as in the full list. See [Insights](#insights). |
| `corral mail:show [n] [--format f]` | Print message `n` (1 is the newest) as a raw `.eml` file. `--format text` or `--format html` prints only that part. `--format json` prints the headers, both parts, the links, and the attachment names. |
| `corral mail:latest [inbox] [filters] [--format f]` | Print the newest message that matches, like `mail:show`. |
| `corral mail:delete <n>` | Delete message `n`. |
| `corral mail:links [n]` | Print the links in message `n`, for example a link to verify an email address. |
| `corral mail:wait [inbox] [--timeout s]` | Wait for the next mail, for example in a test after a sign-up, and print it like `corral mail`. Without an inbox, any new mail counts. It fails after 60 seconds, or after `--timeout`. |
| `corral mail:attachments [n] [folder]` | Save the attachments of message `n` in a folder (the current folder by default). |
| `corral mail:use [name]` | Send the mail of a Laravel or WordPress site to Corral, like "Send Mail to Corral" in the site menu of the main window. |
| `corral mail:clear` | Delete all caught mail. |
| `corral mail:catch [on\|off]` | Catch mail on 127.0.0.1:2525 while the menu bar app runs. |
| `corral tinker [site]` | Run `php artisan tinker` in a Laravel site with the site's PHP version. |
| `corral edit [site]` | Open the site folder (the current folder by default) in the editor of `$VISUAL` or `$EDITOR`. |
| `corral debug <script> [args]` | Run a PHP script with Xdebug, for example `corral debug artisan migrate`. Corral uses the PHP version and `php.ini` values of the site in the current folder, and the Xdebug settings of `corral xdebug`. |
| `corral coverage <script> [args]` | Run a PHP script with `xdebug.mode=coverage`, for example `corral coverage vendor/bin/pest --coverage`. |
| `corral share [site] [--with tool]` | Share a site on a public URL through `cloudflared`, `ngrok`, or `expose`. Install one first, for example `brew install cloudflared`, which needs no account. Without `--with`, Corral uses the first of these in PATH. While you share, Corral replaces the `.test` address with the public one in pages, CSS, scripts, redirects, and cookies, so WordPress and Laravel sites work for visitors. Files from a Vite dev server do not load for visitors. Stop Vite and run `npm run build` first. |
| `corral db [name]` | Open a database in the app for `mysql://` links, for example TablePlus. Without a name, Corral uses the database of the site in the current folder: `DB_DATABASE` in `.env`, or `DB_NAME` in `wp-config.php`. |
| `corral db:list` | List the databases on the MySQL server of `corral db:config`. |
| `corral db:config [--host h] [--port p] [--user u] [--password p]` | Set the MySQL server of the `db` commands, `wp:setup`, and `laravel:setup`. The default is `127.0.0.1`, port 3306, user `root`, with no password. Without options, the command shows the settings. Use `--password ''` to remove the password. The same settings are in Settings > Tools > MySQL. |
| `corral db:create [name]` | Create a database. Without a name, Corral uses the database of the site in the current folder. |
| `corral db:drop [name] [--yes]` | Drop a database. Corral asks first, unless you add `--yes`. |
| `corral mcp` | Run an MCP server for coding agents. See [MCP server](#mcp-server). |
| `corral tools` | Show the versions of `composer`, `wp`, `laravel`, and `cpx`. See [Bundled tools](#bundled-tools). |
| `corral tools:update [name]` | Update `composer`, `wp`, `laravel`, or `cpx` (all by default). |
| `corral open [site]` | Open a site in the browser. |
| `corral start` | Start nginx, dnsmasq, and PHP-FPM. |
| `corral stop` | Stop all services. |
| `corral restart` | Stop and start all services. |
| `corral status` | Show the state of each service. |
| `corral trust` | Add the local CA to your login keychain. |
| `corral update` | Install the newest release from GitHub. |
| `corral app [--login on\|off] [--dock on\|off] [--auto-update on\|off] [--editor name\|default]` | Open Corral at login, show it in the Dock, install updates automatically, and choose the editor that Insights opens files in, as in Settings. Without options, show them. |
| `corral install` | Configure DNS and ports 80 and 443. |
| `corral takeover` | Send `.test` to Corral in place of Laravel Herd. |
| `corral tld [name] [--extra a,b]` | Set the main TLD and the extra TLDs, as in Settings > General. Without options, show them. |
| `corral handback` | Give `.test` back to Laravel Herd. |
| `corral migrate:herd` | Move from Laravel Herd. Add `--dry-run` to see the changes first, or `--undo` to give `.test` back to Herd. |
| `corral uninstall:herd [--dry-run]` | Remove Herd after the move. Herd.app and its folder go to the Trash. See [Uninstall Herd](#uninstall-herd). |
| `corral import:herd` | Copy the settings from Laravel Herd only. This is the first part of `migrate:herd`. |
| `corral uninstall` | Remove the system configuration. |

If you do not give a site name, Corral uses the site in the current folder.

Add `--json` to `status`, `sites`, `secured`, or `php:list` to get JSON output for scripts and coding agents, for example `corral sites --json`.

## Updates

Corral looks for a new release in the GitHub releases of this repository when it starts and then once a day.
Corral downloads `Corral.zip`, checks its SHA-256 checksum against the checksum of the release, replaces the app, and opens it again.
The services keep running during the update.
Settings > About has a switch to turn off the automatic install. Then the "Update to" button installs the release when you click it.
`corral update` does the same from a terminal. Quit and open Corral to use the new version.

## PHP

`corral php:install` downloads a static PHP build that Corral builds itself.
The builds come from the `php-builds` release of this repository.
Corral checks the SHA-256 checksum of each download. If the checksum is not correct, Corral does not install the build.

The builds use [static-php-cli](https://static-php.dev), the same tool that Laravel Herd uses. They include these extensions:

bcmath, bz2, calendar, ctype, curl, dba, dom, exif, ffi, fileinfo, filter, ftp, gd (with FreeType, JPEG, and WebP), gmp, iconv, igbinary, imap, intl, ldap, lz4, mbregex, mbstring, mysqli, mysqlnd, opcache, openssl, pcntl, pdo, pdo_mysql, pdo_pgsql, pdo_sqlite, pgsql, phar, posix, readline, redis, session, shmop, simplexml, soap, sockets, sodium, sqlite3, sysvmsg, sysvsem, sysvshm, tokenizer, xml, xmlreader, xmlwriter, xsl, zip, zlib.

imagick and mongodb are shared extensions (`imagick.so` and `mongodb.so` next to `php`). Corral loads them in PHP-FPM and in the `php` command. Older builds have neither. Update the PHP version in Settings > PHP to get them.

Older builds have no dba, ffi, imap, ldap, or lz4. Run `corral php:install <version>` again to get them. `corral php:update` skips a build with the same PHP version. PHP allows ffi only in the `php` command and in preloaded files, unless you set `ffi.enable = true` in `php.ini`.

The builds do not include sqlsrv and pdo_sqlsrv. See [More PHP extensions](#more-php-extensions).

Each build also has Xdebug as a shared extension (`xdebug.so` next to `php`): version 3.5.3, or 3.6.0alpha1 for PHP 8.6. PHP does not load it unless `php.ini` or a command line option asks for it.
Corral uses only its own builds. It ignores Homebrew PHP, Herd PHP, and other PHP installs.
To make `php` in a terminal run Corral's build, put Corral's `bin` folder first in `PATH` (see the install steps).

Each PHP version that Corral installed has a `php.ini` file in `~/Library/Application Support/Corral/php/<version>/`.
Corral keeps your changes to this file when you update the version.
Run `corral restart` after a change.

Settings > PHP shows the common `php.ini` values and the PHP-FPM settings of each version:

- `memory_limit`, the maximum upload size, `max_execution_time`, `max_input_vars`, `display_errors`, `error_reporting`, `date.timezone`, OPcache, and `output_buffering`
- The process manager, the maximum number of processes, the request timeout, and the slow log

Corral checks the values with PHP and with `php-fpm -t` before it saves them.
If a value is not valid, Corral shows the PHP message and changes nothing.
Then Corral reloads PHP-FPM. Requests that run at that time can finish.

### More PHP extensions

You can load an extension that is not in the build. Compile it with Homebrew's PHP of the same version, then name the file in `php.ini`.
Corral still runs its own PHP. Homebrew's PHP only compiles the extension.

This example adds msgpack to PHP 8.5:

1. Install Homebrew's PHP. The newest version has the name `php`, and older versions have names such as `php@8.5`.

   ```sh
   brew install php@8.5
   ```

2. Compile the extension. `pecl` uses the first PHP in `PATH`, so put the correct version there.

   ```sh
   PATH="/opt/homebrew/opt/php@8.5/bin:$PATH" pecl install msgpack
   ```

3. Find the file. The folder name is a number that is different for each PHP version.

   ```sh
   ls /opt/homebrew/lib/php/pecl/*/msgpack.so
   ```

4. Run `corral ini 8.5` and add a line with the full path:

   ```ini
   extension=/opt/homebrew/lib/php/pecl/20250925/msgpack.so
   ```

5. Run `corral restart`, then check that `php85 -m` lists the extension.

Corral keeps these lines when you update PHP within the same version. Do not put the file in Corral's `php/<version>` folder, because an update replaces that folder.

**APCu, pcov, and other extensions that use PCRE.** Homebrew's PHP uses a PCRE2 library with other function names. Without the options below, PHP reports `symbol not found in flat namespace '_pcre2_match_8'`, or the compiler does not find `pcre2.h`. Run `brew install pcre2` first, then:

```sh
export CPPFLAGS="-I/opt/homebrew/include \
  -Dpcre2_match_8=php_pcre2_match \
  -Dpcre2_match_data_create_8=php_pcre2_match_data_create \
  -Dpcre2_match_data_create_from_pattern_8=php_pcre2_match_data_create_from_pattern \
  -Dpcre2_match_data_free_8=php_pcre2_match_data_free"
PATH="/opt/homebrew/opt/php@8.5/bin:$PATH" pecl install apcu
```

**SQL Server (sqlsrv and pdo_sqlsrv).** Microsoft publishes these extensions ready to use, for PHP 8.4 to 8.6 and macOS 26 or newer. They need Microsoft's own ODBC driver, which has a proprietary licence, so Corral does not include them.

1. Install the [ODBC driver](https://learn.microsoft.com/en-us/sql/connect/odbc/linux-mac/install-microsoft-odbc-driver-sql-server-macos) from Microsoft.
2. Download `Mac_<version>RTW.tar.gz` from the [msphpsql releases](https://github.com/microsoft/msphpsql/releases) and unpack it into a folder that you keep.
3. Add the two files for your PHP version to `php.ini` as in step 4 above. Use the files with `NTS` in the name, for example `SQLSRV_8.5_NTS.so` and `PDO_SQLSRV_8.5_NTS.so`.

### Node.js versions

Corral downloads official Node.js builds from nodejs.org and checks their SHA-256 checksum. The builds for Apple silicon start at version 16.
Corral also finds the versions that nvm installed, in `~/.nvm` (or `NVM_DIR`) and in Herd's folder. It reads them only and never changes them.

```sh
corral node:install 24
corral isolate-node 24 shop
```

`node`, `npm`, and `npx` in Corral's `bin` folder choose the version each time they run, in this order:

1. The `.nvmrc` of the current folder, or of the nearest folder above it. Corral reads `22`, `v22.3.0`, `lts/*`, `lts/jod`, and `node`, and uses the newest installed version that matches.
2. The global version of `corral node:use`.
3. Your own Node.js: the next one in `PATH`. nvm, fnm, Volta, and Homebrew keep working, and `nvm use` too.
4. The newest version that Corral finds.

Dev servers, `corral run`, and `corral laravel:setup` use the same order.

- `corral isolate-node`, and Node.js Version in the site menu, write the version to the `.nvmrc` of the site, as Herd does. nvm, fnm, and CI read the same file. Commit it to give your team the same version.
- If no installed version matches the `.nvmrc`, the next step in the list applies. `corral dev`, `corral run`, and `corral link` then show the `node:install` command.
- In a folder with a `.nvmrc`, `node` ignores `nvm use` while Corral comes first in `PATH`. Change the `.nvmrc` instead.
- `corral node:install 24` installs the newest 24 release next to an older one. Global npm packages belong to one version, so the older one stays until you remove it.
- A command of a global npm package is also in Corral's `bin` folder, if you installed the package with a version of Corral.
- Settings > Tools has the versions and the global version.

### Xdebug

Each PHP build has Xdebug, but PHP does not load it for normal requests.
Xdebug slows PHP down, and Corral keeps it out of the way.
Turn on the debug pool in Settings > PHP > Xdebug, or run `corral xdebug on`.
Then Corral starts a second PHP-FPM for each PHP version that is in use. Only this PHP-FPM loads Xdebug.

nginx sends a request to the debug pool when it has one of these:

- an `XDEBUG_SESSION` or `XDEBUG_TRIGGER` cookie
- an `XDEBUG_SESSION`, `XDEBUG_SESSION_START`, or `XDEBUG_TRIGGER` query argument

A browser extension for Xdebug sets the cookie. Other requests use the normal pool.

You do not need the cookie while your editor listens for Xdebug.
The menu bar app checks every 2 seconds whether a program listens on the client port (9003) on this Mac, for example PhpStorm after "Start Listening for PHP Debug Connections", or a VS Code debug session.
While one listens, every PHP request goes to the debug pool, and the quick menu says so. When the editor stops listening, requests use the normal pool again.
Turn this off in Settings > PHP > Xdebug, or with `corral xdebug --detect off`. Corral does not detect an editor on another computer (a client host other than `127.0.0.1`).
The debug pool reads the same `php.ini` as the normal pool.
It starts processes on demand, and it has no request time limit, because a session waits at a breakpoint.

Xdebug connects to your editor at `127.0.0.1` on port 9003. Start listening for debug connections in the editor.
Settings > PHP > Xdebug changes the mode (`debug,develop` by default), the client host, the client port,
and whether every request in the pool starts a session or only requests with `XDEBUG_TRIGGER`.
`corral xdebug` has the options `--mode`, `--host`, `--port`, `--start`, `--profile`, and `--detect`.
Corral restarts the debug pool after a change.
The status line counts the debug pool as a service. Its tooltip shows the pool as `php 8.4 debug`. Corral restarts the pool if it stops.

A PHP build from before Corral had Xdebug has no `xdebug.so`. Update the PHP version in Settings > PHP.

#### Profiler

Turn on the profiler in Insights > Profiles, in Settings > PHP > Xdebug, or with `corral xdebug on --profile on`.
The profiler runs in the debug pool, so this also turns on the debug pool.

- A request with an `XDEBUG_PROFILE` cookie or query argument goes to the debug pool, and Xdebug writes a cachegrind file for it. Add `?XDEBUG_PROFILE=1` to a URL, or run `corral profile <url>`.
- Each trigger starts only its own mode: `XDEBUG_SESSION` debugs, `XDEBUG_PROFILE` profiles, and `XDEBUG_TRIGGER` does both. While the profiler is on, the "start a session" setting is always `trigger`.
- The files go to `profiles` in Corral's folder. The name holds the time, the host, and the path, for example `cachegrind.out.1794246235.436050.shop_test__checkout`.
- Corral deletes profiles that are older than 7 days, and the oldest profiles when all of them use more than 1 GB.
- Insights > Profiles lists the files. "Open" uses the app that your Mac uses for the file. To read cachegrind files, install qcachegrind (`brew install qcachegrind`), or use PhpStorm (Tools > Analyze Xdebug Profiler Snapshot).
- Corral writes the files uncompressed, so all of these tools can read them.

## Menu bar app

Click the Corral icon in the menu bar to open the quick menu. The quick menu shows:

- The state of the services in one line, with a Start button or a stop button. A stopped service shows by name.
- Three buttons: restart the services, park a folder, and show the config folder in Finder
- **Open Corral** (⌘O): the main window
- **Insights** (⌘I): the Insights view that you used last. See [Insights](#insights).
- The global PHP version, and a menu to install more versions
- **Settings** (⌘,): open at login, domains, `.test` and Herd, PHP versions and settings, parked folders, links, proxies, certificates, and licences.
- Errors and setup steps

### Main window

The main window has a sidebar with **Sites**, **Commands**, and the Insights views.

- **Sites** lists all sites in groups, one group for each parked folder. Each row shows the favicon, the kind of project (Laravel, WordPress, Payload, Next.js, and more), the framework version or the PHP version, and the folder. Click a site to select it. Double-click it to open it in the browser.
- Type in the search field to filter the sites. Return opens the first match.
- Site actions: copy the URL, show the folder in Finder, serve over HTTPS, and select the PHP version
- Hold the pointer over a site to show its buttons: open in the browser, and "..." for the site actions. A right-click shows the same actions.
- **Commands** lists every `corral` command in groups, with what it does and an example. Edit the command line, then click **Copy** or **Run**. Run shows the output below the command. Commands that ask questions, run until you stop them, or use the current folder open in a new Terminal window. Corral asks first before it runs a command that removes or stops something. Type in the search field to filter the commands. `corral help` shows the same list.

While the main window is open, Corral has an app menu. The **Services** menu starts, stops and restarts the services and sets the global PHP version. The **View** menu changes the view (⌘1 to ⌘6, and ⌘K for Commands).

### Background service

When you start the services, Corral remembers it.
Then the app starts the services again when it opens, for example after a restart of the Mac.
The app also checks the services every 15 seconds and starts a service that stopped. The quick menu shows each restart.
`corral stop` turns this off until the next `corral start`.
To open Corral at login, turn on Settings > General > "Open Corral at login".

## Insights

Insights shows information from your sites. All of it stays on your Mac.

A click on a file in Dumps, Logs, or Requests opens it in your editor at the line. Corral uses the app that opens `.php` files on your Mac. To use another one, choose it in Settings > General > Open files in, or run `corral app --editor Cursor`. The line works with VS Code and the editors made from it (Cursor, Windsurf, VSCodium, Antigravity), PhpStorm and other JetBrains editors, Sublime Text, Zed, and Xcode. Other apps open the file without the line.

- **Dumps**: turn on "Send dump() to Corral". Then `dump()` and `dd()` in Laravel and Symfony sites show in Insights, not in the page. Corral uses the server mode of Symfony VarDumper on port 9912. Insights keeps the newest 1000 dumps.
- **Logs**: the Laravel logs in `storage/logs`, the WordPress `wp-content/debug.log`, and the nginx and PHP-FPM logs. Insights reads the file again every 2 seconds. Each entry shows its time, level and message, and a filter shows only warnings or only errors. The search field (⌘F) searches all log files of the selected site and Corral's own logs, up to the newest 16 MB of each file. Group Equal shows equal entries as one, with a count and the details of the newest.
- **Mail**: turn on "Catch mail on 127.0.0.1:2525". Corral receives each message that a site sends with SMTP to this address, and keeps the newest 1000. Select a message and press Space to preview it, or double-click it. Delete moves it to the Trash. For a Laravel or WordPress site, click "Send Mail to Corral" in the site menu, or run `corral mail:use` in the site folder. The menu item also turns on mail capture.
  - Laravel: Corral changes the `MAIL_` values in `.env`, and keeps the original file as `.env.corral.bak`.
  - WordPress: Corral adds the must-use plugin `wp-content/mu-plugins/corral-mail.php`. It sends every `wp_mail()` to Corral, also when an SMTP plugin is active. Delete the file to send mail as before.
  - The site name is the inbox, so you can see which site sent a message.

  In a terminal, `corral mail` lists the messages, `corral mail:links` prints the links of the newest one, and `corral mail:attachments` saves its attachments. In a test, `corral mail:wait <inbox>` waits until the site sends the next message.
- **Requests**: turn on "Record requests", or run `corral queries on`. Each request of a Laravel or WordPress site then records its SQL queries (with the time and the code that ran each one) and its outgoing HTTP calls (with status and time). Laravel sites also record cache events (hits, misses, writes, deletes, grouped by key) and queue events (jobs queued, and jobs that run or fail in the request). Insights shows the newest 200 requests, marks queries slower than 100 ms and HTTP calls slower than 1 s, and counts repeated queries (often an N+1 problem). `corral queries:list [n]` prints the newest `n` requests.

Commands that you run with Corral's `php` (for example `php artisan migrate`) record too, as one entry when the command ends. Insights shows them as `CLI <folder>: <command>`.

How the recording works:

- Corral adds `auto_prepend_file` to each PHP-FPM pool. The file runs before the site's code.
- For the command line, the `php`, `composer`, `wp`, and `laravel` commands in Corral's `bin/` folder add an ini folder to `PHP_INI_SCAN_DIR`. Child processes keep the variable, so `php artisan test` records the PHPUnit process too.
- In Laravel, it listens for the query, HTTP client, cache, and queue events. In WordPress, it turns on `SAVEQUERIES` and reads `$wpdb->queries` at the end of the request, and it adds the `pre_http_request` and `http_api_debug` hooks before WordPress loads.
- Each request with something to show adds one line to `logs/queries.jsonl` in Corral's folder. The file starts again at 20 MB.
- Other PHP code records nothing. A site that sets its own `auto_prepend_file` (for example in `.user.ini`) keeps it, and records nothing.
- If `wp-config.php` defines `SAVEQUERIES`, Corral uses that value and does not define the constant itself. With `false`, Corral records no queries for that site.
- Limits on the command line:
  - A Laravel test run (PHPUnit or Pest) writes one entry for each test that has something to show, for example `CLI shop: Tests\Feature\CartTest::testTotal`. A large test run can fill the list of the newest 200 requests.
  - A queue worker writes its entry when it stops, with 5000 queries at most.
  - WP-CLI commands do not record queries. `SAVEQUERIES` keeps each query in memory, and a command such as `wp search-replace` runs one query for each row.

## Document root

Corral selects the document root in this order:

1. The `root` value in the `.corral.json` file of the site
2. The `pub` folder, for Magento 2 (a site with `bin/magento`)
3. The `public` folder, for Laravel, Symfony, and Statamic
4. The `web` folder, for Craft CMS, Drupal, and Bedrock
5. The site folder, for Joomla and older Drupal

Corral sends requests for missing files to `index.php`.
This works for most PHP frameworks.
A URL such as `/update.php/selection` (Drupal) or `/index.php/admin` (Craft, Joomla) runs that PHP file, with the rest of the URL in `PATH_INFO`.

Some frameworks get more rules:

- Magento 2: versioned URLs under `/static/` serve the file, `static.php` makes a missing static file, and `get.php` serves missing files under `/media/`. These are the rules of Magento's `nginx.conf.sample`.
- Statamic: with full static caching, Corral serves the page from `public/static` before PHP runs.

## WordPress

Corral finds WordPress when the document root contains `wp-load.php` or `wp-config.php`.

### Bundled tools

`Corral.app` includes Composer, WP-CLI, the Laravel installer, and [CPX](https://cpx.dev) as PHP archives (phars). CPX runs a command of a Composer package without an install, for example `cpx laravel/pint`. Corral writes the commands `composer`, `wp`, `laravel`, and `cpx` to its `bin` folder. They run on the global PHP version, so they need at least one installed PHP. `cpx` needs PHP 8.3 or newer. Run `corral tools` to see their versions.

- **Composer, WP-CLI, and CPX:** the build downloads a pinned version of each and checks its SHA-256.
- **Laravel installer:** a GitHub workflow (`.github/workflows/tools.yml`) builds it into one phar with Box, as Herd does. It publishes the phar to the `tools` release with its SHA-256. The app build bundles the newest one. If the release does not exist yet, the app builds without it.

Settings > Tools and `corral tools:update [composer|wp|laravel|cpx]` fetch a newer version. The app checks the SHA-256 from the publisher before it installs the file. Composer, WP-CLI, and CPX come from their own sites. The Laravel installer comes from the `tools` release. The new copy goes to Corral's `tools` folder. The commands use it in place of the copy inside the app. `corral laravel:update` is the same as `corral tools:update laravel`. Do not use `cpx self-update` or `composer self-update`: they change the copy inside the app.

The `wp` command hides PHP deprecation notices, because WP-CLI 2.12 prints some of its own on PHP 8.5.

### WordPress setup

Run `corral wp:setup [name]` in a folder that holds a WordPress project, for example a clone that tracks only `wp-content`.
The name defaults to the folder name. The command uses Corral's own `wp` (WP-CLI) and `php`. It does not need the `mysql` client.

1. Serve the folder as `<name>.test` over HTTPS.
2. Create the database `wp_<name>` on the MySQL server of `corral db:config`, with Corral's PHP (`mysqli`). The default server is `127.0.0.1`, port 3306, user `root`, with no password.
3. Download WordPress core with `wp core download --skip-content`. Corral skips this step when `wp-load.php` exists.
4. Create `wp-config.php`. Corral skips this step when the file exists.
5. Install WordPress with the user `admin` and the password `admin`, in the locale `en_US`. Change these values in Settings > Tools > New WordPress sites, or with `corral wp:defaults`.
6. Turn on `WP_DEBUG`, `WP_DEBUG_LOG`, `WP_DEBUG_DISPLAY`, `SCRIPT_DEBUG`, and `DISABLE_WP_CRON`, and set `ENVIRONMENT` to `DEV`.
7. Open `/wp-admin` in the browser.

Use this command for local development only. The admin password is not secret.

`corral wp:defaults` changes the values for new sites, for example:

```sh
corral wp:defaults --user dev --password dev --email dev@example.com --locale sv_SE --prefix wp_
```

Without options, the command shows the values. An empty email means `admin@<site>.test`.
The database name is always `wp_<name>`, whatever the table prefix is.

The main window runs the same steps. Open the site's "..." menu and choose "Set Up WordPress". The entry shows only for a site that has `wp-content` or `wp-load.php` but no `wp-config.php`.
If a step fails, Corral shows the end of its output.

#### Import a database

After a clone, the site usually needs the database from production or staging.
Export it there, for example with `wp db export`, then run this in the site folder:

```sh
corral wp:import ~/Downloads/shop.sql.gz
```

1. Corral reads the connection from `wp-config.php`. It creates the database when it does not exist.
2. Corral imports the dump (`.sql` or `.sql.gz`) with its own PHP (`mysqli`). It does not need the `mysql` client.
3. Corral reads `siteurl` from the imported data, and replaces the old address with `https://<name>.test` in all tables with the WordPress table prefix. It uses `wp search-replace`, which also changes serialized data. It does not change the `guid` column.

The tables in the dump replace the tables in the database. In the main window, choose "Import Database…" in the site's "..." menu. The entry shows for a site with `wp-config.php`.
Corral cannot import a dump with `DELIMITER` blocks (stored procedures). Use the `mysql` client for such a file.

### Laravel setup

Run `corral laravel:setup [name]` in a fresh clone of a Laravel project.
The name defaults to the folder name. The command uses Corral's own `composer` and `php`. It creates the database with `mysqli`, so it does not need the `mysql` client.

1. Serve the folder as `<name>.test` over HTTPS.
2. Run `composer install` when the `vendor` folder is missing.
3. Copy `.env.example` to `.env`. Set `APP_URL` to the HTTPS address, and set `DB_*` to a local MySQL database. The database name is the site name, with `_` in place of dots and dashes. The server, port, user, and password come from `corral db:config`.
4. Run `php artisan key:generate`, create the database, and run `php artisan migrate`. Add `--seed` to seed the database.
5. Run `npm install` and `npm run build` when `package.json` exists.
6. Open the site in the browser.

In the main window, choose "Set Up Laravel" in the site's "..." menu. The entry shows for a site that has `artisan` and lacks a `.env` or a `vendor` folder. The main window does not seed the database.

If the folder already has a `.env`, Corral does not change it. In this case the command runs only `composer install` and the npm build, because the file can point to a database that Corral must not change.
For WordPress sites, Corral adds the nginx rules for multisite in subdirectories.
Multisite with subdomains also works, because each site answers `*.<site>.test`.

### New Laravel projects

Run `corral new <name>` to create a Laravel project with the bundled Laravel installer.

1. Corral runs `laravel new <name>` in the current folder if it is parked, else in the first parked folder (`~/Corral` by default). The installer asks for the starter kit, the database, and the other choices.
2. Corral serves the project at `https://<name>.test`, and sets `APP_URL` in `.env` to that address.
3. Corral opens the site in the browser.

Options after the name go to the installer, for example `corral new shop --vue --database=mysql`.
Corral adds `--no-boost`, because Laravel Boost is an AI add-on. Pass `--boost` to install it.

## Move from Laravel Herd

To move all your Herd sites to Corral, run:

```sh
corral migrate:herd --dry-run
corral migrate:herd
```

The first command shows the changes and changes nothing.
The second command does these steps. It asks before it quits Herd or removes the Herd login item.

1. It copies the parked folders and links.
2. It makes Corral certificates for the sites that Herd serves over HTTPS. The first certificate asks you to trust the Corral CA.
3. It copies the global PHP version, the PHP version of each site, and the proxies. It downloads each PHP version that is missing.
4. It copies the `php.ini` values of Herd into the PHP builds of Corral. Lines that work only in Herd stay out.
5. It quits Herd, and it can remove Herd from your login items.
6. It sends `.test` to Corral, starts the services, and opens each site.
7. It shows each site that does not work, with the likely cause. For example: a missing database, a wrong database password, or missing Composer packages.

You can run the same check later with `corral check`.

The menu bar app shows the same steps when it finds Herd. The "..." menu also has "Move from Herd…".
Corral reads the Herd files and does not change them. Sites with a `.nvmrc` use the Node.js versions in Herd's nvm. See [Node.js versions](#nodejs-versions).

To use Herd again, run this command, then start Herd:

```sh
corral migrate:herd --undo
```

### Problems after the move

- **The URL has `:1355`.** Port 1355 is the proxy of portless, not Corral. The old URL comes from the browser history. Open `https://<name>.test` with no port. Do not start portless on `.test`.
- **No `.test` site opens, and `corral check` says that nothing answers on 127.0.0.2.** Another app turned off the pf redirect to nginx with `set skip on lo0`. VPN and Docker apps such as OrbStack can do this. Run `sudo pfctl -f /etc/pf.conf`. If the sites still do not open, run `corral install`.
- **`wp:setup` or `db:create` cannot connect to MySQL.** Your MySQL server uses a different port, user, or password. Set them with `corral db:config`, for example `corral db:config --port 3307`.

### Uninstall Herd

After the move, run `corral uninstall:herd --dry-run` to see what goes, then `corral uninstall:herd`.
In the quick menu, choose "Uninstall Herd…". The entry shows when Corral serves `.test` and `/Applications/Herd.app` exists.

The steps follow Herd's own uninstall script (`Herd.app/Contents/Resources/uninstall`) and Herd's docs page "Uninstalling":

1. Quit Herd, and stop Herd's processes.
2. Remove Herd's privileged helper, its LaunchDaemon, and `/etc/sudoers.d/herd`. This needs your password once.
3. Remove `/etc/resolver/test` only when it is Herd's file. When it sends `.test` to Corral, it stays.
4. Remove Herd from the login items, and remove Herd's lines from `~/.zshrc`, `~/.bashrc`, and `~/.bash_profile`. Corral keeps a copy of each changed file as `<file>.corral-herd.bak`.
5. Delete Herd's settings (`defaults delete de.beyondco.herd`).
6. Move `~/Library/Application Support/Herd` and `Herd.app` to the Trash. Corral does not delete them, so you can get them back until you empty the Trash.

Read the list before you confirm:

- Herd Pro databases and storage are in `config/services` in Herd's folder. When this folder has data, Corral asks again. `--yes` alone does not accept it. Export the data first, or pass `--include-services`.
- Herd's folder also holds Herd's nvm, with its Node.js versions and global npm packages. Corral moves it to `~/.nvm` first, and adds the standard nvm lines to the shell file. When Herd's shell file switched Node from `.nvmrc`, Corral adds nvm's hook that does the same. If `~/.nvm` exists already, Corral does not touch it, and Herd's Node versions go to the Trash with the folder. (`herd isolate-node` only writes `.nvmrc` files in your projects, so those stay.)
- The "Laravel Valet CA" stays in the System keychain unless you agree, or pass `--remove-ca`. Laravel Valet uses the same CA.
- After this step, `corral migrate:herd --undo` no longer works.

### Use Corral next to Laravel Herd

New installations use `.test`, like Herd. Only one tool can get `.test` at a time.
To run both tools, give Corral a second TLD in Settings > General, for example `internal`.
Each site then also answers `<site>.internal`, and these names always go to Corral.

`corral takeover` sends `.test` to Corral, and `corral handback` gives it back to Herd.
Quit Herd first, because Herd takes `.test` back while it runs.
`corral status` shows which tool gets `.test`.
Herd and Corral do not use the same IP addresses or ports, so both can run at the same time.

A `config.json` from an earlier Corral build keeps `.internal` as the main TLD, with `.test` as the second TLD.

## Manage sites

Right-click a site in the main window for these commands. Each one is also a `corral` command.

- **Clone**: `corral clone <repository> [folder]` clones a Git repository into the first parked folder and serves it. It applies the `.corral.json` of the project, and it sets up a Laravel or WordPress project. This runs the project's own install scripts, so clone only code that you trust. `--no-setup` skips the setup. In the app, use **Clone…** (⇧⌘N).
- **Delete**: `corral delete [site]` moves the site folder to the Trash and removes the settings of the site. The database stays. Corral refuses a folder that contains another site, a parked folder, or your home folder.
- **Favorites and groups**: `corral favorite [site]` puts a site first in the list. `corral group <name> [site]` puts it in your own group. A site shows in one group only.
- **Recent sites**: the menu bar menu lists the sites that you opened last from Corral.

### Custom Valet drivers

A site with a `LocalValetDriver.php` works as in Valet and Herd. For a driver that serves more than one site, put `<Name>ValetDriver.php` in `~/Library/Application Support/Corral/Drivers`. Then run `corral restart`.
`corral drivers` lists the sites that use a driver, and the problems in a driver file.

Corral has its own versions of `ValetDriver`, `BasicValetDriver`, `BasicWithPublicValetDriver`, `LaravelValetDriver`, and `WordPressValetDriver`. A driver that extends another Valet class does not load.
With a driver, PHP answers every request of the site, also for static files. A site without a driver is faster.

## Git worktrees

Corral serves each linked Git worktree of a parked or linked site as a subdomain of that site.
The subdomain is the branch name, with `/` and `.` changed to `-`. A worktree with no branch uses its folder name.

```bash
cd ~/Sites/blog
git worktree add -b feature/login ../blog-login
corral restart
```

The worktree is now at `feature-login.blog.test`.
A worktree uses the HTTPS setting and the PHP version of its site, and its own `.corral.json`.
Corral finds new worktrees when the services start, like new folders in a parked folder.

### Worktree with its own database

`corral worktree` makes a worktree that works at once:

```bash
corral worktree feature/login blog
```

1. Git makes the worktree in `blog/.worktrees/feature-login`. If the branch does not exist, Git makes it. The folder does not show in `git status`.
2. Corral copies the files that Git ignores, such as `.env`, `vendor`, `node_modules`, and uploads. The copies use no disk space until they change.
3. Corral copies the MySQL database to `<database>_feature_login` and sets the new name and address in `.env` or `wp-config.php`. In a WordPress database, it also replaces the address. A SQLite file in the project is copied with the other files. Triggers and procedures are not copied.

`--shared-database` keeps the database of the site. In the app, use **New Worktree…** in the menu of the site.

`corral worktree:remove feature-login.blog` removes the worktree and the database that Corral made for it. The branch stays. Git refuses when the worktree has changes that are not committed.

## MCP server

`corral mcp` is an MCP server for coding agents, such as Claude Code, Cursor, or Codex. It uses stdin and stdout.
Add it to Claude Code with this command:

```bash
claude mcp add corral -- corral mcp
```

Other agents need the command `corral mcp` in their MCP settings.
The agent can then list sites, show the service status, restart the services, check the sites, change PHP versions and HTTPS, read the recorded queries and the caught mail, and list and create databases.
Each tool runs one `corral` command. Commands that ask questions, open a shell, or delete data are not tools.
Without a site name, a tool uses the site in the folder where the agent starts the server.

## Development servers and portless

A proxy site sends requests for `<name>.test` to a development server, for example Next.js or Vite.
WebSocket connections also go through the proxy, so hot reload works.
You can use `corral secure <name>` to serve a proxy site over HTTPS.

```sh
corral proxy shop http://127.0.0.1:3000
```

`corral run` does the same for one command, with no port to choose.
Corral picks a free port, sets `PORT`, and serves the app at `https://<folder>.test` until the command stops.
Then it removes the proxy again. If a PHP site has the same name, that site comes back.

```sh
cd ~/Code/shop
corral run npm run dev
```

- Use `--name` to choose another name than the folder name.
- Vite and Astro do not read `PORT`. Corral adds `--port` and `--host 127.0.0.1` to `vite` and `astro dev`, also when a `package.json` script (`npm run dev`) runs them. Corral prints the flags that it adds.
- Use `--port` for another server that does not read `PORT`, and give the same port to the server: `corral run --port 8000 python3 -m http.server 8000`.
- A server can listen on `127.0.0.1` or only on `::1`. nginx tries `127.0.0.1` first, then `::1`.
- If the `corral run` process is killed (`kill -9`), it cannot remove its proxy. The menu bar app removes it within 15 seconds, and `corral start` removes it too.
- Next.js 15.2 and later allow hot reload only from `localhost` origins. For the `/_next` paths of a proxy site, Corral sends a `localhost` origin when the page comes from the site itself. You do not need `allowedDevOrigins`.

### Dev servers of PHP sites

A PHP site can need a second process, for example Vite for a Laravel site.
Put the command in the `dev` key of the site's `.corral.json`:

```json
{ "dev": "npm run dev" }
```

Corral runs the command in the site folder, in the background, through a login shell. Corral's `bin/` folder comes first in `PATH`, so the command uses the site's [Node.js version](#nodejs-versions). The output goes to `logs/dev-<site>.log`.

Choose when the command starts. The choice applies to all sites, and a site can have its own choice:

| Choice | `corral dev:when` | When the command starts and stops |
|---|---|---|
| Manually (the default) | `manual` | `corral dev`, or Start Dev Server in the site menu. `corral dev:stop` or Stop Dev Server stops it. |
| With Corral | `corral` | With the services. It also starts on each change while Corral runs. |
| On First Visit | `visit` | On the first request to the site. It stops after 30 minutes without requests. |

- `corral stop` stops all dev servers. A restart does not stop them.
- On First Visit needs the menu bar app. The app checks for requests every 3 seconds. Without the app, the command does not start or stop on its own.
- On First Visit counts requests to the site through nginx. Hot reload goes straight to the dev server and does not count. Reload the page if the dev server stopped while you edited.
- The first page can load before the dev server is ready. Then reload the page.
- The login shell reads `~/.zprofile`, not `~/.zshrc`. If nvm is only in `~/.zshrc`, Corral still finds its versions, but not the version of `nvm use`. Choose one with a `.nvmrc` in the site or with `corral node:use`.
- Settings > Sites has the global choice. The site menu has the site's choice (Dev Server Starts), Start Dev Server or Stop Dev Server, and Show Dev Server Output.

[portless](https://github.com/vercel-labs/portless) gives each app a name such as `shop.localhost`.
If Laravel Herd uses ports 80 and 443, portless must use a different port, for example 1355.
Corral can serve the same app without a port:

```sh
corral proxy shop https://shop.localhost:1355
```

Then open `http://shop.test`.
If Herd has `.test`, give Corral a second TLD, for example `internal`, and open `http://shop.internal`.
For `.localhost` URLs, Corral connects to `127.0.0.1` (or `::1`) and sends the original name.
portless needs the name to select the app.

Corral also lists the apps that portless serves.
The Sites view shows them in a "portless" section, and `corral sites` prints them with the word `portless`.
Click an app to open its address.
Corral reads the route file `~/.portless/routes.json` (or the folder in `PORTLESS_STATE_DIR`) and the proxy settings next to it.
It does not start portless, and it does not serve these apps.
It hides an app when its process has stopped.

## Site settings

To change the settings of one site, add a `.corral.json` file to the site folder:

```json
{
  "root": "dist",
  "nginx": "add_header X-Frame-Options DENY;",
  "domains": ["shop.local"],
  "php": { "memory_limit": "2048M" }
}
```

| Key | Effect |
|---|---|
| `root` | The document root, relative to the site folder |
| `nginx` | Extra nginx directives for the server block of the site |
| `domains` | More names for the site. Run `corral install` after you add a new TLD. |
| `php` | `php.ini` values for this site only. The site gets its own small PHP-FPM pool. |
| `dev` | A command that runs next to the site, for example `npm run dev` for Vite. See [Dev servers of PHP sites](#dev-servers-of-php-sites). |
| `phpVersion` | The PHP version for the site. `corral link` isolates it. |
| `secure` | `true` serves the site over HTTPS. `corral link` applies it. |
| `database` | A MySQL database. `corral link` creates it if it does not exist. |

Run `corral restart` after a change.
If the file is not valid JSON, `corral start` shows an error.

To give the team the same setup, run `corral init` in the site folder and commit `.corral.json`. The command keeps the other keys and adds `phpVersion`, `secure`, and `database`. The database comes from `DB_DATABASE` in `.env` or `DB_NAME` in `wp-config.php`. A SQLite file is not included. On a new clone, run `corral link`:

1. If the PHP version is installed, Corral isolates it for the site. If it is not installed, Corral shows the `php:install` command.
2. Corral turns HTTPS on or off as `secure` says.
3. Corral creates the database on the MySQL server of `corral db:config`.

Link Folder in the app (Settings > Sites) does the same. A site in a parked folder gets the values when you link its folder.

### Your own certificate

`corral secure shop --cert shop.pem --key shop-key.pem` serves the site with your own PEM certificate, for example from a company CA. Corral copies the files. It does not renew this certificate. `corral secure shop` goes back to a certificate from Corral.

### Names with other letters

A folder name such as `blåbär` works: the site is `blåbär.test`. Browsers send it as `xn--blbr-noae.test`, and the `corral` command shows that form.

### Folders without an index file

`corral directory-listing on` shows the files of a folder that has no index file. By default, it gives the error 403.

### Loopback address

Sites use the address `127.0.0.2`. In a container, that address is the container itself. `corral loopback 10.200.10.1` moves all sites to a private address that a container can also reach. Corral asks for your password.

## Configuration

Corral keeps its state in `~/Library/Application Support/Corral`:

| Path | Contents |
|---|---|
| `config.json` | Parked folders, links, secured sites, and PHP versions |
| `conf/` | Generated nginx and PHP-FPM configuration |
| `run/` | Process IDs and PHP-FPM sockets |
| `logs/` | nginx and PHP-FPM logs |
| `certs/` | Local CA and site certificates |
| `php/` | PHP versions that Corral installed |
| `node/` | Node.js versions that Corral installed |
| `bin/` | `php` (global version), `php84`-style commands for each version, `composer`, `wp`, `laravel`, `cpx`, `node`, `npm`, and `npx` |
| `mail/` | Mail that Corral caught, as `.eml` files |

To change the TLD, use Settings > General. The main TLD is in the URLs.
Each extra TLD gives every site one more name.
Corral then updates `/etc/resolver` and asks for your administrator password.
Certificates get the new names the next time the services start.

These environment variables change the defaults:

| Variable | Effect |
|---|---|
| `CORRAL_HOME` | Use a different state folder. Keep the path short. Socket paths must be shorter than 104 bytes. |
| `CORRAL_NGINX` | Use a different nginx binary. |
| `CORRAL_DNSMASQ` | Use a different dnsmasq binary. |
| `CORRAL_NODE_SOURCE` | Download Node.js from a mirror with the layout of `https://nodejs.org/dist`. |
| `NVM_DIR` | Look for the versions of nvm in a different folder. The default is `~/.nvm`. |
| `HOMEBREW_PREFIX` | Look for Homebrew nginx and dnsmasq in a different folder. The default is `/opt/homebrew`. |

## Uninstall

1. Stop the services and remove the system configuration:

   ```sh
   corral uninstall
   ```

2. Remove the local CA from the login keychain. Use the Keychain Access app and search for "Corral Local CA".
3. Delete `~/Library/Application Support/Corral`.
4. Delete `Corral.app`.
5. `corral uninstall` removes the Corral line from `~/.zshrc`. Remove it yourself if you skip that step.

## Limitations

- Corral downloads Node.js on demand. It is not in `Corral.app`.
- Corral has special rules for WordPress only. Use `.corral.json` for frameworks such as Magento.
- Corral does not manage databases.
- Insights does not show database queries.
- The debug pool does not detect an editor that is listening. Use the browser extension or a query argument.
- Xdebug profiling is not set up yet.

## Documentation

- [How Corral works](docs/architecture.md)
- [Contributing](CONTRIBUTING.md)
- [Changelog](CHANGELOG.md)

## License

Corral is available under the [MIT License](LICENSE).

`Corral.app` includes nginx, OpenSSL, PCRE2, zlib, dnsmasq, Composer, WP-CLI, CPX, and the Laravel installer.
Their licenses are in `Corral.app/Contents/Resources/licenses/`.
dnsmasq is GPL software. Its source code is in the same folder.
