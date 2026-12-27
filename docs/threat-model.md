# Threat model

## What securl defends against

- **A hostile server.** Everything a server sends is untrusted: the status line and headers,
  the body and its chunks, compressed data, HTTP/2 frames and HPACK, HTTP/3 frames and QPACK,
  cookies, HSTS and Alt-Svc headers, redirects, and the file name of `-J`.
- **An attacker on the network.** securl checks the certificate and the name of every TLS
  server by default ([TLS](tls.md)).
- **A redirect to another host.** Passwords, tokens, cookies set with `-b`, and the
  `Authorization` and `Cookie` headers of `-H` stay with the origin they were given for.
- **A hostile proxy.** A proxy's credentials go only to that proxy, and an HTTPS proxy has TLS
  settings of its own. The capsules of a CONNECT-UDP tunnel, which carry QUIC through a proxy,
  go through a parser in safe Vx that libFuzzer tests.
- **Files that securl reads.** Cookie jars, HSTS and Alt-Svc caches, `.netrc` and `-K` files are
  parsed as untrusted bytes, by parsers that cannot open anything
  ([Memory safety](memory-safety.md)).

## What securl trusts

- The command line and the environment, which are the user's.
- The machine: the kernel, the C library, Vx's runtime, and OpenSSL.
- The places that the user names for output.

## Limits on what a server sends

Most of these are curl's own values.

| What | Limit |
|---|---|
| One header line | 100 KiB |
| All header lines of a response, 1xx responses counted | 300 KiB, and 20 times that for a transfer |
| Headers in a response | 5000 |
| Trailers | 4095 bytes a line, 300 KiB in all; on HTTP/2 and HTTP/3, one header block |
| The size of a chunk | 16 hex digits, below 2<sup>63</sup> |
| HTTP/2 | frames of 16 KiB; a header block of 1 MiB in at most 8 CONTINUATION frames; an HPACK table of 4096 bytes; no server push; 100 streams; 32 entries in a SETTINGS frame; 1000 answers to PING and SETTINGS that wait to go; 10000 frames that do no work (PRIORITY, unknown types, empty DATA), then 330 a second |
| HTTP/3 | frames of 16 MiB; a header block of 1 MiB; no QPACK table; 64 entries in a SETTINGS frame |
| Redirects | 50 (`--max-redirs`) |
| Layers of `Content-Encoding` | 5 |
| Decoder windows | gzip 32 KiB, brotli 16 MiB, zstd 128 MiB |
| Cookies | 5000 bytes a `Set-Cookie` line; 50 taken from a response; 150 sent, in at most 8190 bytes; 400 days; 180 for a site and 3000 in the jar; none for a public suffix |
| HSTS | 10000 hosts, for at most 2 years |
| Alt-Svc | 5000 entries, for at most 2 years |

A `Content-Length` too large for 63 bits makes securl read to the end of the connection, and fail
when `--max-filesize` is smaller.

The limits of HTTP/2 are nghttp2's, which curl uses. Over TLS, securl answers the PING frames of
one TLS record in one write, so a flood of PING frames costs securl about what it costs the
server.

curl has no limit on the cookies of a jar. securl keeps 180 for a site (`example.com` and the
names below it) and 3000 in all, as browsers do. A new cookie over a limit drops the oldest one.
Cookies from `-b` files count, but securl never drops them as it loads them. securl has the
[Public Suffix List](https://publicsuffix.org) built in, so a server cannot set a cookie for a
suffix such as `co.uk` or `github.io`, as with curl built with libpsl.

## Files that securl writes

- **`-O`** takes the last part of the path of the URL.
- **`-J`** takes the `filename=` of `Content-Disposition`, or the `Location` of a redirect. It
  keeps only what follows the last `/` or `\`, cuts it at a line break, and refuses an empty
  name, `.` and `..`. It does not replace a file that exists, unless `--clobber`: the transfer
  then fails with exit code 23.
- **`--output-dir`** goes in front of a name that is not absolute, and **`--create-dirs`** makes
  folders that only the user and the group may open.
- **`--remove-on-error`** removes only a regular file.

## Known gaps

- **Decoded size.** With no `--max-filesize`, a small compressed body may decode to a very large
  output, as in curl. The output of one read decodes in memory before it is written, and
  checked against `--max-filesize`, so a read of a few KB may take far more memory than curl's
  16 KB pieces (#62).
- **A stop is a crash.** When a check of Vx stops securl, the process aborts, so a server that
  finds such a bug can end the transfer early. It cannot read or change memory.

[curl's security advisories](advisories.md) goes through each of curl's 258 advisories, and what
securl does about it.
