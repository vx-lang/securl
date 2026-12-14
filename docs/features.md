# Features

- **HTTPS:** TLS from OpenSSL 4.1, with certificate checks, CRLs, OCSP stapling,
  pinned public keys, client certificates, TLS session reuse, and HTTPS proxies.
- **HTTP/1.1:** keep-alive, chunked bodies, `Expect: 100-continue`, and HTTP/1.0 and 0.9 when
  asked.
- **HTTP/2:** over TLS with ALPN, or with `--http2-prior-knowledge`. HPACK is in Vx. With `-Z`,
  transfers share a connection, each on a stream of its own.
- **HTTP/3:** with `--http3`, `--http3-only` or Alt-Svc, over OpenSSL's QUIC. HTTP/3 and QPACK
  are in Vx. `--http3` races QUIC against TCP, as curl does.
- **Connection reuse:** as libcurl, for HTTP/1.1, HTTP/2 and HTTP/3, with up to 5 idle
  connections.
- **Happy eyeballs:** IPv6 and IPv4 connects race, as in curl.
- **Compression:** gzip, deflate, brotli and zstd, all decoded in Vx.
- **Authentication:** Basic, Digest, bearer tokens and AWS Signature Version 4, for servers, and
  Basic and Digest for proxies. `.netrc` too.
- **Proxies:** HTTP and HTTPS proxies, SOCKS 4, 4a, 5 and 5h, and the proxy variables of the
  environment.
- **Cookies, HSTS and Alt-Svc:** libcurl's cookie engine, `-b`, `-c`, `--hsts` and
  `--alt-svc`.
- **DNS over HTTPS:** `--doh-url`, as in curl.
- **Uploads and forms:** `-d`, `--json`, `-F` with nested multipart parts, and `-T`, which
  streams the file.
- **Globbing:** `{a,b}` and `[1-9]` in URLs, and `#1` in `-o`.
- **Parallel transfers:** `-Z`, with `--parallel-max` and `--parallel-max-host`.
- **Output:** `-w` with curl's variables and `%{json}`, `-v`, `--trace`, the progress meter and
  bar, and `--libcurl`.

## Not done yet

- `Upgrade: h2c`, HTTP/2 to a proxy, and with `--http3` the race of QUIC and TCP through a
  proxy.
- PKCS#12 certificates.
- Protocols other than HTTP and HTTPS.
