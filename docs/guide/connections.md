# Names and connections

This page says how securl finds the address of a server, connects to it, and keeps the
connection for the next request.

## Choosing the address

- **`--resolve HOST:PORT:ADDRESS`** gives the address of a name and port, in the place of a
  lookup. Several addresses go after the port, separated by commas, and `*` as the host matches
  every name.
- **`--connect-to HOST1:PORT1:HOST2:PORT2`** connects to the second host and port for a URL of
  the first. An empty field matches any host or port, or keeps the one of the URL.
- **`--unix-socket PATH`** connects to a Unix-domain socket. The URL still gives the `Host`
  header and the path.

In all three, the request and the TLS checks still use the name of the URL:

```sh
securl --resolve example.com:443:192.0.2.10 https://example.com/
securl --connect-to example.com:443:staging.example.com:8443 https://example.com/
securl --unix-socket /run/app.sock http://example.com/status
```

securl has no `--abstract-unix-socket`.

## DNS over HTTPS

`--doh-url` looks names up with DNS over HTTPS, as curl does: securl asks for AAAA and A over one
connection, and keeps the answers for the run. The DoH server's certificate is checked unless
`--doh-insecure`, and `--doh-cert-status` asks for its OCSP response.

```sh
securl --doh-url https://dns.example.net/dns-query https://example.com/
```

## IPv4, IPv6 and happy eyeballs

A name with both IPv6 and IPv4 addresses gets connects to both: securl starts the first, and
the next one 200 ms later, or at once when the first fails. The first that connects wins.
`--happy-eyeballs-timeout-ms` changes the 200 ms. `-4` and `-6` connect to the first address of
one family only.

## The local end

`--interface` binds to a network interface, a host name, or an address. `--local-port 4000` or
`--local-port 4000-4100` takes the local port from that range.

## Reusing connections

After a transfer, securl keeps its connection open, up to 5 idle ones, and a later request
of the same run takes it. It reuses a connection only when every setting that matters is the
same: the scheme, host and port, `--connect-to`, the proxy and its password, the HTTP versions
allowed, the TLS settings, and `--interface`. A password of `-u` is not one of them, as in curl:
it goes with each request. [How a transfer runs](../transfer.md) has the steps. `-v` says
`Reusing existing ... connection` when it does.

```sh
securl https://example.com/a https://example.com/b
```

## Socket options

| Option | Default |
|---|---|
| `--keepalive-time SECONDS` | TCP keepalive probes after 60 seconds idle |
| `--keepalive-cnt N` | 9 probes before the connection is dead |
| `--no-keepalive` | turns the probes off |
| `--no-tcp-nodelay` | `TCP_NODELAY` is on by default |
| `--ip-tos VALUE` | a number, or a name such as `EF` or `AF41` |
| `--vlan-priority N` | a priority from 0 to 7 |

curl sets `--ip-tos` and `--vlan-priority` before it connects. Over TCP, securl sets them just
after, because Vx's `std::net` connects in one call (Vx #4634). Over HTTP/3 they come first.

[Options](../options.md) lists every option.
