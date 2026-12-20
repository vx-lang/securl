# securl

securl is the curl command-line tool, rewritten in [Vx](https://vxlang.org/). It speaks
HTTP/1.1, HTTP/2 and HTTP/3, over TLS or not, with curl's options, messages and exit codes. TLS
and QUIC come from OpenSSL. The rest is Vx: the URL parser, HTTP/1.1, HTTP/2 with HPACK, HTTP/3
with QPACK, cookies, HSTS, the proxies, and the gzip, brotli and zstd decoders.

## Why

A third of curl's security advisories, 82 of 258, are memory bugs: buffer overflows, reads past
the end of a buffer, use after free, double free. securl's protocol code builds with Vx's
`--no-trusted-code`: it has no raw pointers and no `free`, and every index of a `Vec` is
checked. A bug of that kind stops securl with a message. It cannot read or write memory that it
does not own. [curl's security advisories](advisories.md) goes through all 258.

Vx also lets securl say in its types who may do what:

- Only `main` holds the rights to the network, the files, the environment and the terminal. It
  hands each one to the code that needs it, and the parsers get none.
- A connection is reused only when its whole `ConnKey` matches, and a password goes only to the
  host that its `Credential` is bound to. Many of curl's advisories are of these two kinds.

## Status

securl passes all 769 HTTP tests of curl's own test suite, and its own TLS, HTTP/2, HTTP/3,
unit and fuzz tests. [Testing and benchmarks](testing.md) has the numbers, and how to run them.
It takes about curl's time on most transfers, and less on many small ones.

It is a command-line tool: it has no library API as libcurl does. It speaks HTTP and HTTPS only,
through HTTP and SOCKS proxies too. It runs on Linux, on x86-64 and ARM64.

The source is at [github.com/vx-lang/securl](https://github.com/vx-lang/securl), under curl's
license.
