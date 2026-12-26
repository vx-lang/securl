# Memory safety and trusted code

## What the compiler checks

securl is five Vx packages. The Makefile builds three of them with `--no-trusted-code`:

| Package | Holds | Trusted code |
|---|---|---|
| `securl` (`src/securl`) | the protocols, parsers and decoders | refused by the compiler |
| `cli` (`src/cli`) | the tool: options, files to read, transfers to run | refused by the compiler |
| `disk` (`src/disk`) | every file that securl opens | refused by the compiler |
| `sys` (`src/sys`) | OpenSSL, sockets, the list of interfaces, the terminal, byte copies | allowed, and listed |
| `os` (`src/os/linux` or `src/os/darwin`) | the numbers of the system, such as its error numbers, and the error number of the last call to C | allowed, and listed |

In a package built with `--no-trusted-code`, vxc refuses `unsafe` blocks and functions, `extern`
functions (calls to C), `mlir!` blocks, `extern impl` and `unsafe impl`. `src/main.vx` sits
outside the packages, so the flag cannot check it. It is one line, which hands the rights of the
program to `cli`.

`make audit` lists every trusted item that is left: 489 on 2026-12-26.

| File | Items | What they do |
|---|---|---|
| `tls.vx` | 402 | OpenSSL: TLS, QUIC, QUIC through a proxy, certificates, the trace of `-v` |
| `ifaddr.vx` | 21 | the addresses of the network interfaces, for `--interface` |
| `console.vx` | 19 | whether the output is a terminal, the local time, `SIGPIPE`, the name of the CPU, and a password typed with the echo off |
| `copy.vx` | 15 | copies of byte ranges, checked before they copy |
| `udp.vx` | 12 | the UDP socket of QUIC |
| `hash.vx` | 10 | MD5 and the SHA-2 hashes from OpenSSL, and random bytes, for Digest |
| `socket.vx` | 4 | socket options such as `TCP_NODELAY` and the type of service |
| `text.vx` | 4 | the bytes of string literals |
| `system.vx` of `src/os` | 2 | the error number of the last call to C: `__errno_location` on Linux, `__error` on macOS |

`capsule.vx` has none. It reads the capsules that a proxy sends in a CONNECT-UDP tunnel, so it
is safe Vx, in `sys` only because `tls.vx` uses it.

## What safe Vx gives

- **Checked indexes.** A read or write of a `Vec` past its end stops securl with a message, such
  as `Vec: index 4 is out of bounds for length 1`. It never touches the memory after the buffer.
- **No use after free.** Vx frees a value when its owner ends, and the compiler refuses a use
  after a move. Safe code has no `free`.
- **No data races.** Vx refuses to share a value between threads unless its type is safe to
  share, outside `unsafe` code.

A stop is a crash, not a curl error: securl prints the message and aborts, so a shell sees status
134 and no `curl: (N)` line. A server that finds such a bug can end a transfer, but cannot read
or change memory. The fuzz tests count each stop as a crash.

## What it does not give

- **Integer overflow wraps.** In Vx, `+` and `*` wrap at the width of the type, as defined
  behavior, not an error. A size computed wrong is then a logic bug: it cannot write outside a
  buffer, but it can give a wrong length. securl checks the sizes that a server controls, such
  as chunk sizes, which once wrapped to a negative length
  ([#3](https://github.com/vx-lang/securl/issues/3)).
- **Raw pointers.** Safe Vx may make a raw pointer, for example with `Vec::as_mut_ptr`, though
  only `unsafe` code may read through one. Some functions of `src/sys` read through the pointers
  they are given, so `tools/check-no-pointers.sh` refuses any pointer outside `src/sys` and
  `src/os`.
- **Private fields.** Vx has no private fields yet, so `tools/check-secrets.sh` refuses a read of
  a password outside the four files that handle credentials.

Both scripts run before every build.

## Rights as values

Vx gives `main` a `Root`, which holds the rights to the network, the files, the environment,
other processes, and standard input, output and error. Only the compiler makes one. securl's
`main` hands it to the tool, which passes on each right only to the code that needs it:

- The network goes to the code that connects (`conn.vx`, `fetch.vx`).
- The files stay in `disk` and the tool. The tool reads a `-K` file, a `.netrc`, a cookie
  jar, or an HSTS or Alt-Svc cache, and passes the bytes to its parser.
- The parsers get no rights at all: the URL, header, cookie, HSTS, Alt-Svc, `.netrc`, HPACK and
  QPACK parsers, and the gzip, brotli and zstd decoders take bytes and give values.

Vx's functions that open a file or a socket take the right as an argument, and the C functions
under them are trusted code, which the three packages may not call. So a parser cannot open a
file or a socket, and the compiler checks it.

## What securl trusts

- The 489 items of `src/sys` and `src/os`, listed by `make audit`.
- OpenSSL, for TLS, QUIC, the hashes of Digest and random bytes. It is C.
- Vx's compiler, its standard library and its runtime. The standard library has trusted code
  of its own: `vxc --audit-library` lists it. Vx is young, and its checks have had bugs, such as
  a value freed twice: [Vx issues](vx-issues.md) lists those that securl ran into.
- The C library and the kernel.
