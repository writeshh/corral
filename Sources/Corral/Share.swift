import Foundation

/// `corral share`: a tunnel tool, and a small nginx between the tunnel and the site.
///
/// WordPress and Laravel write their own address (https://shop.test/…) into every page. That name works only on this Mac, so
/// without this nginx a visitor gets the page but no CSS, no images and dead links. It puts the public address there.
/// It runs only while the site is shared, so requests on this Mac do not pay for it.
extension CLI {
    static let shareTools = ["cloudflared", "ngrok", "expose"]

    /// The tunnels send the public name in Host, or in X-Forwarded-Host when they change Host (Expose).
    /// Expose takes the subdomain from the name in the URL. It does not read /etc/resolver: without --dns it asks 127.0.0.1 on
    /// port 53, where Corral's dnsmasq does not listen, and the public URL never answers.
    static func shareCommand(_ tool: String, host: String, port: Int, loopback: String = Corral.defaultLoopback) -> [String] {
        switch tool {
        case "cloudflared": return ["cloudflared", "tunnel", "--url", "http://\(loopback):\(port)"]
        case "ngrok": return ["ngrok", "http", "http://\(loopback):\(port)"]
        default: return ["expose", "share", "http://\(host):\(port)", "--dns=127.0.0.1:\(Corral.dnsPort)"]
        }
    }

    /// It reaches the site through the loopback address like a browser does. Not nginx's own ports: some pf rules (for example
    /// from Herd) drop direct connections to them.
    static func shareConf(hosts: [String], secured: Bool, port: Int, loopback: String) -> String {
        let host = hosts[0], scheme = secured ? "https" : "http"
        let any = "(?:" + hosts.map(NSRegularExpression.escapedPattern).joined(separator: "|") + ")"
        // Also in JSON (https:\/\/shop.test) and in a query string (%2F%2Fshop.test). http becomes https: every tunnel has HTTPS,
        // and a browser blocks a stylesheet over http there.
        let filters = hosts.flatMap { h in
            [("http://", "https://"), ("//", "//"), (#"http:\/\/"#, #"https:\/\/"#), (#"\/\/"#, #"\/\/"#), ("%2F%2F", "%2F%2F")]
                .map { "sub_filter '\($0)\(h)' '\($1)$public';" }
        }
        return """
        daemon off;
        master_process off;
        pid nginx.pid;
        error_log stderr error;
        events {}
        http {
            access_log off;
            client_max_body_size 0;
            client_body_temp_path tmp-body;
            proxy_temp_path tmp-proxy;
            fastcgi_temp_path tmp-fastcgi;
            map $http_upgrade $connection_upgrade { default upgrade; '' ''; }
            # Only a plain host name goes into the pages.
            map $http_x_forwarded_host $public { default $host; "~^[A-Za-z0-9.-]+$" $http_x_forwarded_host; }
            map $http_origin $site_origin { default ''; "~." \(scheme)://\(host); }
            map $http_referer $site_referer { default ''; "~^https?://[^/]+(?<rest>/.*)?$" \(scheme)://\(host)$rest; }
            server {
                listen \(loopback):\(port);
                location / {
                    proxy_pass \(scheme)://\(loopback);
                    proxy_http_version 1.1;
                    proxy_ssl_server_name on;
                    proxy_ssl_name \(host);
                    proxy_set_header Host \(host);
                    proxy_set_header Origin $site_origin;
                    proxy_set_header Referer $site_referer;
                    proxy_set_header Upgrade $http_upgrade;
                    proxy_set_header Connection $connection_upgrade;
                    proxy_set_header Accept-Encoding ""; # nginx cannot replace text in a compressed page
                    proxy_buffer_size 64k;
                    proxy_buffers 8 64k;
                    proxy_read_timeout 1h;
                    proxy_redirect ~*^https?://\(any)(?::\\d+)?(/.*)?$ https://$public$1;
                    proxy_cookie_domain ~^\\.?\(any)$ $public;
                    sub_filter_once off;
                    sub_filter_types text/css text/javascript application/javascript application/json application/ld+json application/manifest+json text/xml application/xml application/rss+xml;
                    \(filters.joined(separator: "\n            "))
                }
            }
        }
        """
    }

    /// Runs the tunnel in the terminal, and nginx next to it until the tunnel ends.
    static func share(_ corral: Corral, _ site: Site, with tool: String) throws -> Int32 {
        let port = try freePort(), nginx = try corral.tool("nginx"), host = corral.host(site)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("corral-share-\(UUID().uuidString)").path
        try corral.mkdirs(dir)
        try shareConf(hosts: corral.hostnames(site), secured: corral.isSecured(site), port: port, loopback: corral.config.loopback)
            .write(toFile: dir + "/nginx.conf", atomically: true, encoding: .utf8)
        let run = ["-p", dir + "/", "-c", dir + "/nginx.conf", "-e", "stderr"]
        do { _ = try corral.sh(nginx, ["-t"] + run) } catch { try? FileManager.default.removeItem(atPath: dir); throw error }
        // The tunnel takes the place of the shell ($$). The part in ( ) waits until it is gone, for any reason: a trap in the shell
        // does not run when the terminal window closes.
        let script = #"D=$1; N=$2; shift 2; "$N" -p "$D/" -c "$D/nginx.conf" -e stderr & P=$!; (trap '' HUP INT TERM; while kill -0 $$; do sleep 1; done; kill $P; rm -rf "$D") >/dev/null 2>&1 </dev/null & exec "$@""#
        return try exec(["/bin/sh", "-c", script, "corral-share", dir, nginx, "/usr/bin/env"] + shareCommand(tool, host: host, port: port, loopback: corral.config.loopback))
    }
}
