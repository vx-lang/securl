# Options

securl takes these options of curl, with curl's syntax, messages and exit codes:

`-A` `-b` `-c` `-j` `-d` `--data-ascii` `--data-raw` `--data-binary` `--data-urlencode` `--json`
`-F` `--form-string` `--form-escape` `-D` `-e` `-f` `--fail-with-body` `-G` `-H` `-I` `-i` `-k`
`--cacert` `--capath` `-E` `--cert-type` `--key` `--key-type` `--pass` `-L` `--location-trusted`
`--max-redirs` `-o` `-O` `--remote-name-all` `--output-dir` `-g` `-r` `-s` `-S` `-T` `-u`
`--digest` `--basic` `--anyauth` `-v` `-w` `-X` `-x` `-U` `-p` `--proxytunnel`
`--suppress-connect-headers` `--proxy-insecure` `--proxy-cacert` `--proxy-capath` `--socks4`
`--socks4a` `--socks5` `--socks5-hostname` `--socks5-basic` `--hsts` `--proxy-digest` `--proxy-basic`
`--proxy-anyauth` `--noproxy` `--resolve` `--connect-to` `--unix-socket` `--path-as-is` `--raw`
`-0` `--http1.1` `--http2` `--http2-prior-knowledge` `--http3` `--http3-only` `--url` `-m`
`--connect-timeout`
`--compressed` `--tr-encoding` `--keepalive` `--keepalive-time` `--keepalive-cnt`
`--tcp-nodelay` `--limit-rate` `-Y` `-y` `--crlf` `--max-filesize` `--remove-on-error` `--next` `-K` `--stderr`
`--retry` `--retry-delay` `--retry-max-time` `--retry-connrefused` `--retry-all-errors` `-C`
`-J` `-M` `-h` `-V` `-q` `--trace` `--trace-ascii` `--trace-time` `--trace-ids` `-z` `--etag-save` `--etag-compare` `-n`
`--netrc-optional` `--netrc-file` `--variable` and `--expand-` before any option with a value, `--follow` `--post301` `--post302`
`--post303` `--request-target` `--url-query` `--fail-early` `--disallow-username-in-url`
`--oauth2-bearer` `--aws-sigv4` `--proxy-header` `--proxy1.0` `--http0.9` `--expect100-timeout`
`--ignore-content-length` `--proto-default` `--proto` `--proto-redir` `-4` `-6` `--out-null`
`--skip-existing` `--clobber`
`--no-clobber`
`--rate` `--trace-config` `--libcurl` `-1` `--tlsv1.0` `--tlsv1.1`
`--tlsv1.2` `--tlsv1.3` `--tls-max` `--proxy-tlsv1` `--ciphers` `--tls13-ciphers` `--curves`
`--sigalgs` `--no-alpn` `--no-sessionid` `-#` `--no-progress-meter` `--styled-output`
`--preproxy` `-Z` `--parallel-max` `--parallel-immediate` `--parallel-max-host` `-R`
`--create-dirs` `--interface`
`--local-port` `--haproxy-protocol` `--haproxy-clientip` `--pinnedpubkey` `--crlfile`
`--cert-status` `--proxy-cert` `--proxy-cert-type` `--proxy-key` `--proxy-key-type` `--proxy-pass`
`--proxy-ciphers` `--proxy-tls13-ciphers` `--proxy-crlfile` `--proxy-pinnedpubkey` `--doh-url`
`--doh-insecure` `--doh-cert-status` `--alt-svc` `--happy-eyeballs-timeout-ms` `--ip-tos`
`--vlan-priority`, and
`--proxy-service-name` `--socks5-gssapi-service` `--service-name` (for GSS-API, which securl
does not have).

## Notes

- **`--next` and `-K`:** groups and config files work as in curl. The tool reads `-K` files,
  and hands their lines to the parser, which cannot open a file.
- **Globs:** `{a,b}` and `[1-10:2]` in a URL or a `-T` name, `#1` and `#<name>` in `-o`.
  Each URL takes the `-o`, `-O` and `-T` of its position, as in curl.
- **`--url @FILE`, `-H @FILE`:** one URL or header on each line. Each URL goes as with `-O`.
- **`-4` and `-6`:** securl looks the name up and connects to its first address of that family.
- **`--doh-url`:** DNS over HTTPS as in curl: AAAA and A over one connection, HTTP/2 when ALPN
  picks it, cached for the run. The two questions go one after the other, not at once.
- **`--alt-svc`:** curl's cache file and rules. With no HTTP/3, an entry can move a request
  to another host, port, HTTP/1.1 or HTTP/2.
- **`-F`:** text, files, `name=@a,b` for several files as multipart/mixed, `type=`,
  `filename=`, `encoder=` and `headers=`, and nested parts with `(` and `)`.
- **`--libcurl`:** the C source that curl writes, with the options in curl's order.
- **`-w`:** curl's variables, `%header{}`, `%output{}`, and `%{json}`. securl has no
  `%{certs}` or `%{num_certs}`, so `%{json}` gives them as for a transfer with no certificate.
- **`--retry` and `-C`:** curl's retry rules and waits, and its resume checks.
- **`-Z`:** the transfers run at the same time, each in a task of its own, with
  `--parallel-max` and `--parallel-max-host`. They share the cookies, HSTS, TLS sessions and
  the idle connections, and they multiplex on HTTP/2 connections, as curl does: a transfer
  waits for the connection that another one opens, unless `--parallel-immediate`. A proxy,
  HTTP/3, `-T` of a file, `--limit-rate`, `--speed-limit` and a trace keep a transfer on a
  connection of its own. `--libcurl`, `--rate`, an upload from standard input, a trace file
  and `--doh-url` make the transfers run one after another.
- **`--ip-tos` and `--vlan-priority`:** curl sets them before the connect. Over TCP, securl
  sets them after it, because Vx's `std::net` connects in one call (Vx #4634). So the
  handshake goes without them, and only the connection that securl keeps can warn. Over
  HTTP/3, they come before the connect, as in curl.
- **`--speed-limit` and `--speed-time`:** curl's check, while securl reads. An upload that
  stops waits for `-m`.
- **Progress meter and `-#`:** curl's meter and bar, also each second while no bytes come.
  A send that waits on the server draws nothing until it ends.
- **`-v`:** curl's lines, also for TLS, HTTP/2, SOCKS, cookies and the bind. A CA file that
  does not load fails before the handshake, with curl's message; curl sends its client hello
  first. Over HTTP/2, a `[N bytes data]` line can come at another place, as securl sends its
  frames at other times than nghttp2. `--trace-ids` puts curl's ids on each line, and
  `--trace-time` the local time. `--trace` and `--trace-ascii` write curl's dump.
- **Trace parts:** `--trace-config`, `-vv` and on add curl's `[NAME]` lines of SETUP,
  HTTPS-CONNECT, HTTP/2, SSL, SSL-PROXY, TCP, UNIX, H1-PROXY, HTTP-PROXY, HAPROXY, SOCKS, READ
  and WRITE, at the steps securl shares with curl. securl has no MULTI, TIMER, DNS or
  HAPPY-EYEBALLS steps to trace, and other names change nothing.
- **Output to a terminal:** as in curl, no meter or bar, no `[N bytes data]` lines in `-v`,
  bold header names and a linked Location with `-i`, and no binary bytes unless `-o -`. curl
  then treats every later transfer as one to the terminal; securl decides for each transfer.
- **`-z`:** a date, or the time of a file.
- **`--oauth2-bearer`:** the token goes where `-u` may go, and stops the `.netrc` as `-u` does.
- **`.netrc`:** the entry for each host of a transfer, also after a redirect, goes only to
  that host, as in curl.
- **`--variable`:** `NAME=TEXT`, `NAME@FILE`, `%ENV` and byte ranges, and the functions
  `trim`, `json`, `url`, `b64` and `64dec` in `{{NAME:...}}`.
- **HSTS:** as in curl, one cache for the whole run, also without `--hsts`, so an HTTPS
  response's Strict-Transport-Security header holds for the later URLs and redirects of the run.
  `--hsts` reads and writes the cache with a file.
- **Proxies:** `-x`, the proxy variables of the environment, `--noproxy`, and SOCKS 4, 4a, 5
  and 5h, also over a Unix-domain socket. `--preproxy` is a SOCKS proxy before the HTTP proxy.
- **`--interface`:** an interface, a host name or an address, as in curl. securl binds the
  socket to the interface, and where the system does not allow that, an address of it.
- **`--proto` and `--proto-redir`:** as in a curl built with only HTTP and HTTPS: another
  protocol name is an error, and a redirect to another scheme cannot be parsed.
- **`--crlfile` and `--pinnedpubkey`:** securl reads the files once, when the run starts. curl
  reads them again for each connection.

securl accepts all of the top 20 options of the 2025 curl user survey.
