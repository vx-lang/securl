# Why Vx

securl is written in [Vx](https://vxlang.org/), a young language. This page says what Vx gives
securl, compared with C and with Rust, and what it costs.
[Memory safety and trusted code](memory-safety.md) has the details.

## Compared with C

curl is C. It is fuzzed, tested and reviewed with care, and still 82 of its 258 security
advisories are memory bugs. In securl's three packages that have no trusted code, the compiler
refuses what makes those bugs: reads through raw pointers, `free`, and calls to C. Every index
of a `Vec` is checked. A bug of that kind stops securl with a message: it cannot read or write
memory that securl does not own.

## Compared with Rust

Rust gives the same memory safety, and `#![forbid(unsafe_code)]` keeps a crate free of unsafe
code, as `--no-trusted-code` does. Vx differs in two ways that securl uses:

- **Rights in the standard library.** In Vx, a function that opens a file or a socket takes the
  right to do so as an argument, and only `main` gets those rights. So the compiler checks that
  a parser cannot open a file or a socket. Rust's standard library lets any code open them;
  crates such as cap-std add rights.
- **The audit is in the compiler.** `vxc --audit` lists every trusted item that is left, and
  `make audit` runs it.

securl is also a test of Vx: a large program, which many people know how to use, shows what the
language lacks. [Vx issues](vx-issues.md) lists the more than 40 issues that securl found in
Vx's compiler and standard library. Most of them are fixed.

## What securl uses

- **Ownership and checked indexes**, for memory safety.
- **Rights as values** (`Root`, `Network`, `Files`, `Environment`): each part of securl gets
  only the rights that it needs.
- **Types for the rules of security**: a connection is reused only when its whole `ConnKey`
  matches, and a password goes only where its `Credential` may go.
- **Tasks and channels**, for the race of connects, QUIC, and the transfers of `-Z`.
- **LLVM**, with a profile of the benchmark in the repository, for speed.

## What it costs

- **Vx is young.** securl needs a Vx commit newer than the last release, built from source.
- **Its compiler has bugs**, some in its own checks: a value freed twice (fixed), and a heap
  block of a task that can be too small ([#4633](https://github.com/vx-lang/Vx/issues/4633),
  open). `make task-blocks` checks securl for the second.
- **Some features are missing**, and scripts stand in for them: Vx has no private fields, so
  `tools/check-secrets.sh` keeps passwords in the files that handle them, and string literals
  are raw pointers, so `tools/check-no-pointers.sh` keeps pointers in `src/sys` and `src/os`.
- **Integer overflow wraps.** It cannot write outside a buffer, but it can give a wrong length,
  so securl checks the sizes that a server sends.
- **A few cases are slower.** zstd decoding takes 1.3 times curl's CPU time, though a large
  body ends sooner as it decodes in two tasks, and an HTTP/3 upload takes about 1.1 times
  curl's time ([Testing and benchmarks](testing.md)).
- **Linux and macOS only.** securl is tested on Linux on x86-64, ARM64 and RISC-V, and on
  macOS on Apple Silicon. Intel Macs and Windows have no Vx.
