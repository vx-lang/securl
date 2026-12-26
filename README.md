# securl

The curl command-line tool, rewritten in [Vx](https://github.com/vx-lang/Vx), for HTTP/1.1,
HTTP/2, HTTP/3 and HTTPS. TLS and QUIC come from OpenSSL, a git submodule. Everything else is
Vx.

The documentation is at **[vx-lang.github.io/securl](https://vx-lang.github.io/securl/)**: how to
use securl, its [threat model](https://vx-lang.github.io/securl/docs/threat-model.html), and its
design. To report a security flaw, see [SECURITY.md](SECURITY.md).

[![How securl works: a video of 1 min 35 s that follows one command through the code](www/media/how-securl-works.png)](https://vx-lang.github.io/securl/media/how-securl-works.webm)

## Why Vx

- **No trusted code outside `src/sys` and `src/os`.** The protocol code, the tool and its file
  access compile with `--no-trusted-code`. `make audit` lists the 489 trusted items left, 402
  of them OpenSSL.
- **Capabilities.** Only `main` holds the rights to the network, the files, the environment and
  the terminal, and it hands each to the code that needs it. The parsers get none.
- **Types for curl's common bugs.** A connection is reused only when its whole `ConnKey`
  matches, and a password goes only where its `Credential` is bound.

## Build

securl needs Vx cdb3b83, newer than the v0.0.7 release. Until a release has it, build Vx with
`tools/build-vx.sh`. That needs Rust, patchelf, and LLVM 22 with MLIR from apt.llvm.org.

```sh
git clone --recurse-submodules --shallow-submodules https://github.com/vx-lang/securl
cd securl
tools/build-vx.sh cdb3b839b114d5186c59fe36916b69c8d82d0f78 ~/vx
printf 'VXC = %s\nVX_LIBDIR = %s\n' ~/vx/bin/vxc ~/vx/lib > config.mk
make
build/securl https://example.com/
```

You also need a C compiler and Perl. securl is tested on Linux on x86-64, ARM64 and
RISC-V, and on macOS on Apple Silicon. `sudo make install` puts
securl and its man page under `/usr/local`; [Install](https://vx-lang.github.io/securl/docs/install.html)
has the details.

## Status

| Tests | Passed |
|---|---|
| curl's HTTP tests, from curl 2f5c657 (`make test`) | 769 of 769 |
| The ones that use only options securl has (`make test-supported`) | 689 of 689 |
| TLS, proxy and limit tests (`make test-tls`) | 972 of 972 |
| HTTP/2 tests (`make test-h2`) | 91 of 91 |
| HTTP/3 tests (`make test-h3`) | 107 of 107 |
| Unit tests (`make unit`) | 26 of 26 |
| libFuzzer on 18 parsers, 2 minutes each (`make fuzz`) | no crash in 58.9 million inputs |
| curl's 258 security advisories ([docs/advisories.md](docs/advisories.md)) | 19 ruled out by Vx, 67 checked, 4 found and fixed |

[docs/testing.md](docs/testing.md) says how to run curl's test suite.

## Features

- **HTTPS:** OpenSSL 4.1, certificate checks, CRLs, OCSP stapling, pinned keys, client
  certificates, and HTTPS proxies.
- **HTTP/2:** over TLS with ALPN, or with `--http2-prior-knowledge`. HPACK is in Vx.
- **HTTP/3:** with `--http3`, `--http3-only` or Alt-Svc, over OpenSSL's QUIC. HTTP/3 and QPACK
  are in Vx.
- **Connection reuse:** as libcurl, for HTTP/1.1, HTTP/2 and HTTP/3, with up to 5 idle
  connections.
- **Happy eyeballs:** IPv6 and IPv4 connects race, as in curl.
- **Compression:** gzip, deflate, brotli and zstd, all decoded in Vx.
- **Authentication:** Basic and Digest, for servers and proxies.
- **Cookies, HSTS and Alt-Svc:** libcurl's cookie engine, `-b`, `-c`, `--hsts` and
  `--alt-svc`.
- **Globbing:** `{a,b}` and `[1-9]` in URLs, and `#1` in `-o`.
- **Parallel transfers:** `-Z`, with `--parallel-max` and `--parallel-max-host`, multiplexed
  on HTTP/2 connections.

[docs/options.md](docs/options.md) lists every option.

## Not done yet

- `Upgrade: h2c`, HTTP/2 to a proxy, and with `--http3` the race of QUIC and TCP through a
  proxy.
- PKCS#12 certificates.

## Layout

```
src/securl/   the protocol code, with no trusted code
src/cli/      the tool, and src/disk/ its files
src/sys/      the trusted code: OpenSSL, UDP and TCP sockets, interfaces, string literals, byte copies
src/os/       the numbers of Linux or macOS, such as error numbers, and errno
tests/        unit, TLS, HTTP/2, HTTP/3 and fuzz tests, and the curl test runner
tools/        build checks and fuzz scripts
```

[docs/vx-issues.md](docs/vx-issues.md) lists the Vx issues found on the way, and
[CHANGELOG.md](CHANGELOG.md) the releases.

## License

curl's license (SPDX `curl`), in `LICENSE`. A binary also holds OpenSSL (Apache 2.0), the Vx
runtime (Apache 2.0 with LLVM Exceptions), brotli's dictionary (MIT), and the Public Suffix List
(MPL 2.0, in `src/securl/psl_list.vx`).
