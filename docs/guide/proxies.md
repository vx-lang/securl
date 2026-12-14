# Proxies

This page says how securl goes through HTTP, HTTPS and SOCKS proxies, and how it picks one.

## `-x`

`-x` names the proxy. The scheme of its URL says what kind it is:

| Scheme | Proxy | Port when none is given |
|---|---|---|
| `http://`, or no scheme | HTTP | 1080 |
| `https://` | HTTP, over TLS | 443 |
| `socks4://`, `socks://` | SOCKS 4: securl looks the name up | 1080 |
| `socks4a://` | SOCKS 4a: the proxy looks the name up | 1080 |
| `socks5://` | SOCKS 5: securl looks the name up | 1080 |
| `socks5h://` | SOCKS 5: the proxy looks the name up | 1080 |

```sh
securl -x http://proxy.example.com:3128 https://example.com/
securl -x socks5h://proxy.example.com:1080 https://example.com/
```

`--socks4`, `--socks4a`, `--socks5` and `--socks5-hostname` name a SOCKS proxy without a scheme.
A SOCKS proxy on a Unix-domain socket is `socks5h://localhost/path/to/socket`. An HTTPS proxy
has TLS settings of its own: see [TLS](../tls.md#proxies).

## Through an HTTP proxy

An `https://` URL goes through the proxy in a tunnel: securl sends `CONNECT host:port`, and then
speaks TLS with the server inside it. An `http://` URL goes to the proxy as a request for the
whole URL, unless `-p` (`--proxytunnel`) asks for a tunnel. With `-i`, the proxy's answer to
`CONNECT` comes before the server's head; `--suppress-connect-headers` leaves it out.

HTTP/3 goes through the proxy too, in a CONNECT-UDP tunnel (RFC 9298), as curl sends it:
securl asks for `GET http://proxy/.well-known/masque/udp/host/port/` with
`Upgrade: connect-udp`, the proxy answers `101`, and the QUIC packets then go both ways in
capsules. The proxy must support CONNECT-UDP.

`--proxy-header` adds a header for the proxy: to the `CONNECT` request, or to the request
itself when there is no tunnel. A header of `-H` never goes in `CONNECT`:

```sh
securl -x http://proxy.example.com:3128 --proxy-header 'X-Team: web' https://example.com/
```

## Proxy passwords

`-U user:password`, or a user and password in the proxy's URL, log in to the proxy. HTTP
proxies take Basic by default, `--proxy-digest` for Digest, and `--proxy-anyauth` for the best
that the proxy offers. A SOCKS 5 proxy takes the user name and password of RFC 1929. securl has
no NTLM or Negotiate.

## The environment

Without `-x`, securl reads the same variables as curl:

- `https_proxy` or `HTTPS_PROXY` for an `https://` URL;
- `http_proxy` for an `http://` URL; curl and securl ignore `HTTP_PROXY`;
- else `all_proxy` or `ALL_PROXY`.

`-v` says which variable it used. `-x ""` turns them off for a run.

## Hosts that go direct

`--noproxy`, or else `no_proxy` or `NO_PROXY`, lists the hosts that need no proxy, separated by
commas. `example.com` matches that host and every name that ends in `.example.com`. An
address matches the same address, or a range such as `10.0.0.0/8` or `fe80::/10`. `*` alone
matches all hosts.

```sh
securl --noproxy localhost,.internal.example.com,10.0.0.0/8 \
  -x proxy.example.com:3128 https://example.com/
```

## Two proxies

`--preproxy` names a SOCKS proxy that securl goes through to reach the proxy of `-x`. With it,
securl reads no proxy variables.

```sh
securl --preproxy socks5://127.0.0.1:1080 -x http://proxy.example.com:3128 https://example.com/
```

## The PROXY protocol

`--haproxy-protocol` sends a line of the PROXY protocol, version 1, before anything else, for a
server behind HAProxy. `--haproxy-clientip` sends it with another client address.

```sh
securl --haproxy-clientip 192.0.2.7 https://example.com/
```

[Options](../options.md) lists every option.
