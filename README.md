# securl

The curl command-line tool, rewritten in [Vx](https://github.com/vx-lang/Vx), a memory-safe,
capability-based language. securl speaks HTTP/1.1, HTTP/2, HTTP/3 and HTTPS with 192 of curl's
options, messages and exit codes.

TLS and QUIC come from OpenSSL, a git submodule, with one patch, which OpenSSL has yet to take
([third_party/openssl-patches](third_party/openssl-patches)). Everything else is Vx: the URL parser,
HTTP/1.1, HTTP/2 with HPACK, HTTP/3 with QPACK, cookies with the Public Suffix List, HSTS,
Alt-Svc, proxies, and the gzip, deflate, brotli and zstd decoders.

[Docs](https://vx-lang.github.io/securl/) ·
[Install](https://vx-lang.github.io/securl/docs/install.html) ·
[Options](docs/options.md) ·
[Threat model](https://vx-lang.github.io/securl/docs/threat-model.html) ·
[Security advisories](docs/advisories.md) ·
[Releases](https://github.com/vx-lang/securl/releases) ·
[Security](SECURITY.md)

https://github.com/user-attachments/assets/ef69e3e0-a673-4ff7-830d-22a68814bd71

Prefer to listen? [Audio overview (6 min, MP3)](https://vx-lang.github.io/securl/media/securl-overview.mp3)
— a two-host discussion of securl's design, Vx safety model, advisory audit and benchmarks.

## Usage

securl takes curl's flags, so existing commands and scripts work as they are:

```sh
securl https://example.com/
securl -L -o page.html https://example.com/
securl -I --http3-only https://example.com/
securl -Z -O 'https://example.com/files/[1-20].txt'
securl -u alice:secret --digest -d @form.txt https://example.com/api
```

You can also `alias curl=securl` for HTTP/HTTPS workflows. An option securl does not have fails
immediately with curl's message and exit code 2, and an unsupported protocol fails with exit
code 1.

## Why Vx

A third of curl's security advisories (82 of 258) are memory bugs. securl uses Vx to rule out
whole classes of bugs at compile time:

- **No trusted code outside `src/sys` and `src/os`.** The protocol code (`src/securl`), the CLI
  (`src/cli`) and file access (`src/disk`) compile with `--no-trusted-code`: no `unsafe`, no
  `extern`, no `free`, and bounds-checked `Vec` indexing. `make audit` lists all 489 trusted
  items that remain, 402 of them OpenSSL calls.
- **Capabilities.** Only `main` receives the rights to the network, files, environment and
  terminal, handing each only to the code that needs it. Every parser and decoder takes bytes
  and gets no capabilities at all.
- **Types for curl's common logic bugs.** A connection is reused only when its full `ConnKey`
  matches, and a password goes only where its `Credential` is bound. Pre-build checks
  (`tools/check-no-pointers.sh` and `tools/check-secrets.sh`) enforce raw-pointer and secret
  boundaries before every build.

See [Why Vx](docs/why-vx.md) and [Memory safety and trusted code](docs/memory-safety.md) for
the full details and trade-offs.

## Status

| Suite | Result |
|---|---|
| curl's HTTP tests, from curl 2f5c657 (`make test`) | 769 of 769 |
| curl tests using only options securl has (`make test-supported`) | 689 of 689 |
| TLS, proxy and limit tests (`make test-tls`) | 972 of 972 |
| HTTP/2 tests (`make test-h2`) | 91 of 91 |
| HTTP/3 tests (`make test-h3`) | 107 of 107 |
| Unit tests (`make unit`) | 26 of 26 |
| libFuzzer on 18 parsers, 2 minutes each (`make fuzz`) | no crash in 58.9 million inputs |
| curl's 258 security advisories ([docs/advisories.md](docs/advisories.md)) | 90 in scope: 19 ruled out by Vx, 67 checked, 4 found and fixed (168 out of scope) |

CI builds and tests natively on Linux (x86-64, ARM64 and RISC-V) and macOS (Apple Silicon).
[docs/testing.md](docs/testing.md) explains how to run curl's test suite and the local suites.

## Performance

securl builds with profile-guided optimization (`pgo/securl.profdata`) and is about as fast as
curl on large transfers, and faster on many small or parallel requests. Median wall time of 5
runs against curl 8.23 (`-O3`) on the same machine and local nginx:

| Transfer | securl | curl |
|---|---|---|
| 1 request over HTTP | 1.5 ms | 2.6 ms |
| 1 request over HTTPS | 4.2 ms | 4.2 ms |
| 100 MB over HTTP/2 | 62 ms | 59 ms |
| 100 MB over HTTP/3 | 195 ms | 196 ms |
| 100 MB of text with gzip | 211 ms | 258 ms |
| 100 MB of text with zstd | 78 ms | 96 ms |
| 100 MB upload over HTTP/3 | 297 ms | 306 ms |
| 1000 requests over HTTP/3, sequential | 62 ms | 77 ms |
| 1000 requests over HTTP/2, 50 at a time | 12 ms | 19 ms |

securl decodes a large zstd body in two tasks, so it ends sooner than curl, with 1.3 times its
CPU time. HTTP/3 uploads take curl's
time with a patch to OpenSSL's QUIC, which securl carries until OpenSSL has it
([openssl/openssl#33398](https://github.com/openssl/openssl/issues/33398)). See
[Testing and benchmarks](docs/testing.md#benchmarks) for the full table and methodology.

## Features

- **HTTPS:** OpenSSL 4.1, certificate checks, CRLs, OCSP stapling, pinned public keys, client
  certificates, TLS session reuse and HTTPS proxies.
- **HTTP/1.1, HTTP/2 and HTTP/3:** keep-alive, chunked bodies and `Expect: 100-continue`;
  HTTP/2 over TLS with ALPN or `--http2-prior-knowledge` (HPACK in Vx); HTTP/3 with `--http3`,
  `--http3-only` or Alt-Svc over OpenSSL's QUIC (HTTP/3 and QPACK in Vx).
- **Connection reuse and happy eyeballs:** up to 5 idle connections across HTTP/1.1, HTTP/2 and
  HTTP/3, and IPv6/IPv4 connect racing as in curl.
- **Proxies:** HTTP and HTTPS proxies, SOCKS 4, 4a, 5 and 5h, CONNECT-UDP tunnels for HTTP/3,
  environment proxy variables, and `--noproxy` with CIDR ranges.
- **Compression:** gzip, deflate, brotli and zstd, all decoded in safe Vx.
- **Authentication:** Basic, Digest, bearer tokens and AWS Signature Version 4 for servers;
  Basic and Digest for proxies; `.netrc` and interactive password prompts.
- **Cookies, HSTS and Alt-Svc:** libcurl's cookie engine with built-in Public Suffix List and
  jar limits, `-b`, `-c`, `--hsts` and `--alt-svc`.
- **DNS over HTTPS:** `--doh-url`, as in curl.
- **Uploads and forms:** `-d`, `--json`, `-F` with nested multipart parts, and streaming `-T`.
- **Globbing and parallel transfers:** `{a,b}` and `[1-9]` in URLs, `#1` in `-o`, and `-Z` with
  `--parallel-max` and `--parallel-max-host` (multiplexed over HTTP/2).
- **Output and config:** `-w` with curl's variables and `%{json}`, `-v`, `--trace`, progress
  meter and bar, `--libcurl`, and `~/.curlrc`.

[docs/options.md](docs/options.md) lists all 192 options.

## Scope and not done yet

securl is a command-line tool for HTTP and HTTPS only: it does not provide a `libcurl` C API or
other protocols such as FTP or SMTP.

Within HTTP/HTTPS, these items are not done yet:

- `Upgrade: h2c`, HTTP/2 to a proxy, and racing QUIC against TCP through a proxy with
  `--http3`.
- PKCS#12 certificates.

## Build and install

securl builds from source on Linux (x86-64, plus cross-builds for ARM64 and RISC-V) and macOS
15+ on Apple Silicon. It currently requires Vx commit `cdb3b83` (newer than v0.0.7), which
`tools/build-vx.sh` builds from source.

**Prerequisites:** `git`, `make`, a C compiler, Perl, Python 3, Rust, and LLVM 22 with MLIR
(from [apt.llvm.org](https://apt.llvm.org/) plus `patchelf` on Linux; Homebrew `llvm@22`, `z3`,
`ninja`, `cmake` and `pkg-config` on macOS).

```sh
git clone --recurse-submodules --shallow-submodules https://github.com/vx-lang/securl
cd securl
tools/build-vx.sh cdb3b839b114d5186c59fe36916b69c8d82d0f78 ~/vx
printf 'VXC = %s\nVX_LIBDIR = %s\n' ~/vx/bin/vxc ~/vx/lib > config.mk
make
build/securl https://example.com/
```

The first `make` also builds the bundled OpenSSL once; compiling securl itself takes about 3 to
4 minutes. Install the binary, Vx runtime library and man page with:

```sh
sudo make install             # under /usr/local
make install PREFIX=~/.local  # or under your home directory
```

For ARM64 (`make ARCH=aarch64`), RISC-V (`make ARCH=riscv64`), and macOS build details
(including the `securl-macos-arm64` CI artifact), see
[Install](https://vx-lang.github.io/securl/docs/install.html).

## Layout

```
src/securl/   protocol code, parsers and decoders (--no-trusted-code)
src/cli/      command-line tool (--no-trusted-code)
src/disk/     file access (--no-trusted-code)
src/sys/      trusted code: OpenSSL, sockets, interfaces, terminal, string literals, byte copies
src/os/       OS constants (linux or darwin) and errno
tests/        unit, TLS, HTTP/2, HTTP/3, fuzz and benchmark suites, plus the curl test runner
tools/        build checks, code generators and fuzz scripts
```

[docs/vx-issues.md](docs/vx-issues.md) tracks the Vx compiler and standard-library issues found
along the way, and [CHANGELOG.md](CHANGELOG.md) records each release.

## License

curl's license (SPDX `curl`), in [LICENSE](LICENSE). securl is not part of the curl project.
A built binary also includes OpenSSL (Apache 2.0), the Vx runtime (Apache 2.0 with LLVM
Exceptions), brotli's dictionary (MIT), and the Public Suffix List (MPL 2.0, in
`src/securl/psl_list.vx`).
