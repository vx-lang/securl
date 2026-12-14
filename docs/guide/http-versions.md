# HTTP/1.1, HTTP/2 and HTTP/3

This page says which HTTP version securl speaks, and how to choose another.

## The default

Over HTTPS, securl offers HTTP/2 and HTTP/1.1 in the TLS handshake (ALPN), and speaks the one
that the server picks. An `http://` URL gets HTTP/1.1. `%{http_version}` of `-w` says which one
a transfer used:

```sh
securl -s -o /dev/null -w '%{http_version}\n' https://example.com/
```

## Choosing a version

| Option | What it does |
|---|---|
| `-0`, `--http1.0` | HTTP/1.0 |
| `--http1.1` | HTTP/1.1, and ALPN offers only `http/1.1` |
| `--http2` | HTTP/2 over HTTPS, as by default. On an `http://` URL, HTTP/1.1 |
| `--http2-prior-knowledge` | HTTP/2 at once, without asking: over plain TCP too |
| `--http3` | HTTP/3, or else HTTP/2 or HTTP/1.1 over TCP |
| `--http3-only` | HTTP/3, and no other version |
| `--no-alpn` | no ALPN in the handshake, so HTTP/1.1 over HTTPS |
| `--http0.9` | take a response with no status line and no headers |

curl asks an `http://` server to switch to HTTP/2 with `Upgrade: h2c` when given `--http2`.
securl does not: it stays on HTTP/1.1.

## HTTP/3

HTTP/3 runs over QUIC, on UDP, for `https://` URLs only. With `--http3`, securl starts QUIC
first, and TCP when QUIC fails or after half of `--happy-eyeballs-timeout-ms` (100 ms by
default). The first connection that is ready wins.

```sh
securl --http3 https://example.com/
securl --http3-only https://example.com/
```

With `--http3-only`, a server that does not answer over QUIC fails the transfer. HTTP/3 checks
the server's certificate as TCP does ([TLS](../tls.md)).

## Alt-Svc

A server can say in an `Alt-Svc` header that it also speaks HTTP/3, or HTTP/2 elsewhere. With
`--alt-svc FILE`, securl keeps those headers in the file, and a later run sends its requests to
that origin there. As in curl, a transfer reads the file when it starts, and the file gets the
new entries when the transfer ends.

```sh
securl --alt-svc altsvc.txt https://example.com/   # HTTP/2 or 1.1; the server offers h3
securl --alt-svc altsvc.txt https://example.com/   # HTTP/3
```

Without `--alt-svc`, securl ignores the header, as curl does.

## Proxies

securl speaks HTTP/1.1 to an HTTP or HTTPS proxy. An `https://` URL goes through the proxy in a
tunnel, and inside it HTTP/2 works as without a proxy. HTTP/3 does not go through a proxy yet:
with `--http3` and a proxy, securl uses TCP. `--http3-only` with an HTTP proxy fails with exit
code 4, since curl would send QUIC through it with CONNECT-UDP, which securl does not have. With
a SOCKS proxy it fails with exit code 3, as in curl. See [Proxies](proxies.md).

[Options](../options.md) lists every option.
