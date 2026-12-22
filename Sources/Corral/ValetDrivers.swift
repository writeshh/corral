import Foundation

/// Custom Valet and Herd drivers: LocalValetDriver.php in a site folder, or <Name>ValetDriver.php in <home>/Drivers for every site
/// that the driver serves. nginx sends each request of such a site to a small router. The router loads the driver and asks it for the
/// static file or the PHP file, as Valet does. All other sites keep Corral's own nginx rules, which are faster.
extension Corral {
    var driversDir: String { home + "/Drivers" }
    var driverRouter: String { conf + "/valet-driver.php" }

    /// The driver files for every site, without LocalValetDriver.php and Valet's own sample.
    var sharedDrivers: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: driversDir)) ?? []).sorted()
            .filter { $0.hasSuffix("ValetDriver.php") && !["LocalValetDriver.php", "SampleValetDriver.php"].contains($0) }.map { driversDir + "/" + $0 }
    }

    static func localDriver(_ site: Site) -> String? {
        let file = site.path + "/LocalValetDriver.php"
        return site.proxy == nil && FileManager.default.fileExists(atPath: file) ? file : nil
    }

    /// Site name -> driver file. The site's own driver wins. The shared drivers answer serves() in one PHP run, only when there are some.
    func findDrivers(_ sites: [Site], _ installed: [String: String]) -> (drivers: [String: String], problems: [String]) {
        var found: [String: String] = [:], rest: [Site] = []
        for site in sites where site.proxy == nil { if let own = Self.localDriver(site) { found[site.name] = own } else { rest.append(site) } }
        let shared = sharedDrivers
        guard !shared.isEmpty, !rest.isEmpty else { return (found, []) }
        guard let php = globalPHP(installed).flatMap({ installed[$0] }).map(cliPath) else { return (found, ["No PHP is installed, so the drivers in \(driversDir) do not run."]) }
        do {
            let input = String(decoding: try JSONSerialization.data(withJSONObject: ["drivers": shared, "sites": rest.map { [$0.path, $0.name] }]), as: UTF8.self)
            let output = try sh(php, ["-n", driverRouter, input])
            // A driver can print something of its own. The answer is the last line.
            guard let line = output.split(separator: "\n").last, let answer = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { throw CorralError("No answer.") }
            found.merge(answer["found"] as? [String: String] ?? [:]) { own, _ in own }
            return (found, answer["problems"] as? [String] ?? [])
        } catch { return (found, ["The drivers in \(driversDir) do not run: \(error.localizedDescription)"]) }
    }

    /// Written for Corral after the public driver interface of Laravel Valet, so drivers made for Valet or Herd run unchanged.
    static let driverRouterPHP = #"""
    <?php
    // Written by Corral. Changes are lost at the next start.
    namespace Valet\Drivers {
        abstract class ValetDriver
        {
            abstract public function serves(string $sitePath, string $siteName, string $uri): bool;
            abstract public function isStaticFile(string $sitePath, string $siteName, string $uri);
            abstract public function frontControllerPath(string $sitePath, string $siteName, string $uri): ?string;

            public function mutateUri(string $uri): string { return $uri; }
            public function beforeLoading(string $sitePath, string $siteName, string $uri): void {}
            public function logFilesPaths(): array { return []; }
            public function siteInformation(string $sitePath, string $phpBinary): array { return []; }

            /** nginx sends the file, so ranges, sizes and types work as for every other site. */
            public function serveStaticFile(string $staticFilePath, string $sitePath, string $siteName, string $uri): void
            {
                header('Content-Type: text/html');
                header_remove('Content-Type'); // PHP adds its default type, unless a type was set and removed
                header('X-Accel-Redirect: /corral-static' . implode('/', array_map('rawurlencode', explode('/', $staticFilePath))));
            }

            protected function isActualFile(string $path): bool { return !is_dir($path) && file_exists($path); }

            /** .valet-env.php returns ['*' => [...], '<site>' => [...]]. */
            public function loadServerEnvironmentVariables(string $sitePath, string $siteName): void
            {
                if (!file_exists($file = $sitePath . '/.valet-env.php')) return;
                $all = include $file;
                foreach (array_merge($all['*'] ?? [], $all[$siteName] ?? []) as $key => $value) {
                    if (!is_string($key)) continue;
                    $_SERVER[$key] = $_ENV[$key] = $value;
                    putenv($key . '=' . $value);
                }
            }

            protected function composerRequires(string $sitePath, string $package): bool
            {
                $composer = json_decode((string) @file_get_contents($sitePath . '/composer.json'), true) ?: [];
                return isset($composer['require'][$package]);
            }
        }

        class BasicValetDriver extends ValetDriver
        {
            public function serves(string $sitePath, string $siteName, string $uri): bool
            {
                return file_exists($sitePath . '/index.php') || file_exists($sitePath . '/index.html');
            }

            public function beforeLoading(string $sitePath, string $siteName, string $uri): void
            {
                $_SERVER['PHP_SELF'] = $uri;
                $_SERVER['SERVER_ADDR'] = $_SERVER['SERVER_ADDR'] ?? '127.0.0.1';
                $_SERVER['SERVER_NAME'] = $_SERVER['HTTP_HOST'];
            }

            public function isStaticFile(string $sitePath, string $siteName, string $uri)
            {
                $file = $sitePath . rtrim($uri, '/');
                if ($this->isActualFile($file)) return $file;
                return file_exists($file . '/index.html') && !file_exists($file . '/index.php') ? $file . '/index.html' : false;
            }

            public function frontControllerPath(string $sitePath, string $siteName, string $uri): ?string
            {
                $uri = rtrim($uri, '/');
                foreach ([$sitePath . $uri, $sitePath . $uri . '/index.php', $sitePath . '/index.php', $sitePath . '/index.html'] as $file) {
                    if (!$this->isActualFile($file)) continue;
                    $_SERVER['SCRIPT_FILENAME'] = $file;
                    $_SERVER['SCRIPT_NAME'] = substr($file, strlen($sitePath));
                    $_SERVER['DOCUMENT_ROOT'] = $sitePath;
                    return $file;
                }
                return null;
            }
        }

        class BasicWithPublicValetDriver extends BasicValetDriver
        {
            public function serves(string $sitePath, string $siteName, string $uri): bool { return is_dir($sitePath . '/public'); }

            public function isStaticFile(string $sitePath, string $siteName, string $uri) { return parent::isStaticFile($sitePath . '/public', $siteName, $uri); }

            public function frontControllerPath(string $sitePath, string $siteName, string $uri): ?string
            {
                return parent::frontControllerPath($sitePath . '/public', $siteName, $uri);
            }
        }

        class LaravelValetDriver extends BasicWithPublicValetDriver
        {
            public function serves(string $sitePath, string $siteName, string $uri): bool
            {
                return file_exists($sitePath . '/public/index.php') && file_exists($sitePath . '/artisan');
            }

            public function isStaticFile(string $sitePath, string $siteName, string $uri)
            {
                if ($this->isActualFile($file = $sitePath . '/public' . $uri)) return $file;
                $storage = preg_replace('#^/storage/#', '/', $uri);
                return $storage !== $uri && $this->isActualFile($file = $sitePath . '/storage/app/public' . $storage) ? $file : false;
            }

            public function frontControllerPath(string $sitePath, string $siteName, string $uri): ?string
            {
                $_SERVER['SCRIPT_FILENAME'] = $sitePath . '/public/index.php';
                $_SERVER['SCRIPT_NAME'] = '/index.php';
                $_SERVER['DOCUMENT_ROOT'] = $sitePath . '/public';
                return $sitePath . '/public/index.php';
            }
        }
    }

    namespace Valet\Drivers\Specific {
        class WordPressValetDriver extends \Valet\Drivers\BasicValetDriver
        {
            public function serves(string $sitePath, string $siteName, string $uri): bool
            {
                return file_exists($sitePath . '/wp-config.php') || file_exists($sitePath . '/wp-config-sample.php');
            }

            public function frontControllerPath(string $sitePath, string $siteName, string $uri): ?string
            {
                if (str_ends_with($uri, '/wp-admin')) { // WordPress needs the slash for its relative links
                    header('Location: ' . $uri . '/', true, 301);
                    exit;
                }
                return parent::frontControllerPath($sitePath, $siteName, $uri);
            }
        }
    }

    namespace {
        foreach (['ValetDriver', 'BasicValetDriver', 'BasicWithPublicValetDriver', 'LaravelValetDriver'] as $name) {
            class_alias('Valet\\Drivers\\' . $name, $name); // drivers from Valet 3 use no namespace
            if ($name !== 'ValetDriver') class_alias('Valet\\Drivers\\' . $name, 'Valet\\Drivers\\Specific\\' . $name);
        }
        class_alias('Valet\\Drivers\\Specific\\WordPressValetDriver', 'WordPressValetDriver');

        function corral_driver(string $file): object
        {
            require_once $file;
            $name = basename($file, '.php');
            foreach ([$name, 'Valet\\Drivers\\Custom\\' . $name, 'Valet\\Drivers\\' . $name] as $class) {
                if (class_exists($class, false)) return new $class;
            }
            throw new RuntimeException("$file has no class $name.");
        }

        if (PHP_SAPI === 'cli') { // Corral asks which shared driver serves which site
            $in = json_decode($argv[1], true);
            $found = $problems = [];
            foreach ($in['drivers'] as $file) {
                try {
                    $driver = corral_driver($file);
                    foreach ($in['sites'] as [$path, $name]) {
                        if (!isset($found[$name]) && $driver->serves($path, $name, '/')) $found[$name] = $file;
                    }
                } catch (Throwable $e) { $problems[] = $file . ': ' . $e->getMessage(); }
            }
            echo PHP_EOL, json_encode(['found' => (object) $found, 'problems' => $problems], JSON_UNESCAPED_SLASHES);
            exit;
        }

        // The site's own code runs in the global scope after this, so nothing of the router stays behind in it.
        $corral = (static function (): ?string {
            [$path, $name, $file, $uri] = [$_SERVER['CORRAL_PATH'], $_SERVER['CORRAL_NAME'], $_SERVER['CORRAL_DRIVER'], $_SERVER['CORRAL_URI']];
            unset($_SERVER['CORRAL_PATH'], $_SERVER['CORRAL_NAME'], $_SERVER['CORRAL_DRIVER'], $_SERVER['CORRAL_URI']);
            $driver = corral_driver($file);
            $uri = $driver->mutateUri($uri);
            if ($uri !== '/' && pathinfo($uri, PATHINFO_EXTENSION) !== 'php' && $static = $driver->isStaticFile($path, $name, $uri)) {
                $driver->serveStaticFile($static, $path, $name, $uri);
                return null;
            }
            $driver->loadServerEnvironmentVariables($path, $name);
            $driver->beforeLoading($path, $name, $uri);
            $front = $driver->frontControllerPath($path, $name, $uri);
            if (!$front) {
                http_response_code(404);
                echo '404: the driver ', basename($file), ' found no file for this address.';
                return null;
            }
            if ($_SERVER['SCRIPT_FILENAME'] === __FILE__) { // the driver did not set them
                $_SERVER['SCRIPT_FILENAME'] = $front;
                $_SERVER['SCRIPT_NAME'] = '/' . basename($front);
            }
            chdir(dirname($front));
            return $front;
        })();
        if ($corral !== null) require $corral;
    }
    """#
}
