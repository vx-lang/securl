# Install

securl builds from source, on Linux on x86-64, for ARM64 and RISC-V, and on macOS on Apple
Silicon. vxc compiles for the CPU of the machine that it runs on, with all of its instructions,
so a binary made on one machine may not run on another. The one ready-made binary is for macOS
([below](#macos)).

## What you need

- git, make, a C compiler, Perl and Python 3.
- Rust, patchelf, and LLVM 22 with MLIR from [apt.llvm.org](https://apt.llvm.org/), to build Vx.
  On macOS, Rust and Homebrew's `llvm@22`.

## Build

securl needs Vx cdb3b83, newer than the v0.0.7 release of Vx. `tools/build-vx.sh` builds that
commit into a folder of your choice:

```sh
git clone --recurse-submodules --shallow-submodules https://github.com/vx-lang/securl
cd securl
tools/build-vx.sh cdb3b839b114d5186c59fe36916b69c8d82d0f78 ~/vx
printf 'VXC = %s\nVX_LIBDIR = %s\n' ~/vx/bin/vxc ~/vx/lib > config.mk
make
build/securl https://example.com/
```

The first `make` builds OpenSSL too, once. securl itself then takes 3 to 4 minutes: vxc
compiles it on one core.

## ARM64 and RISC-V

No Vx release runs on ARM64 Linux yet ([vx-lang/Vx#5506](https://github.com/vx-lang/Vx/issues/5506)),
so securl for ARM64 is built on an x86-64 machine. `ARCH=aarch64` builds it into
`build/aarch64`, and the tests then run it under qemu-user:

```sh
sudo apt-get install gcc-aarch64-linux-gnu qemu-user-binfmt
rustup target add aarch64-unknown-linux-gnu
make ARCH=aarch64
make ARCH=aarch64 unit test-tls test-h2 test-h3
```

The first build also builds OpenSSL for ARM64, and Vx's runtime library from the source of Vx
(`tools/build-vx-runtime.sh`). Copy `build/aarch64/securl` and
`build/aarch64/vx-runtime/libvx_std_core.so` to the ARM64 machine, and point `LD_LIBRARY_PATH`
at the library. Its C library must be as new as the one of the build machine.

`ARCH=riscv64` builds for RISC-V the same way, with `gcc-riscv64-linux-gnu` and the Rust
target `riscv64gc-unknown-linux-gnu`, and passes the same tests. The work on both is in [#52](https://github.com/vx-lang/securl/issues/52).

## macOS

securl builds on macOS 14 or later on Apple Silicon. Intel Macs are not supported, as no Vx runs
there. Vx builds against Homebrew's LLVM 22, and the Makefile finds it there:

```sh
brew install llvm@22 z3 ninja cmake pkg-config
tools/build-vx.sh cdb3b839b114d5186c59fe36916b69c8d82d0f78 ~/vx
printf 'VXC = %s\nVX_LIBDIR = %s\n' ~/vx/bin/vxc ~/vx/lib > config.mk
make
```

The numbers of the system, such as its error numbers, come from `src/os/darwin`, and from
`src/os/linux` on Linux. The tests need GNU's tools, the `openssl` command of OpenSSL 3, and
127.0.0.2 on the loopback interface:

```sh
brew install coreutils openssl@3
export PATH="$(brew --prefix coreutils)/libexec/gnubin:$(brew --prefix openssl@3)/bin:$PATH"
sudo ifconfig lo0 alias 127.0.0.2 up
make unit test-tls test-h2 test-h3
```

CI builds a package for each commit (`securl-macos-arm64` in the run of `macos.yml`), with
`bin/securl`, its library and its man page. It runs on any Mac with Apple Silicon, as the
runner has an M1. It is not signed, so macOS refuses it when a browser downloaded it. Remove the
mark of the download from its folder first: `xattr -dr com.apple.quarantine .`. The work is in
[#53](https://github.com/vx-lang/securl/issues/53).

## Install

```sh
sudo make install             # under /usr/local
make install PREFIX=~/.local  # or under your home
```

`make install` puts three files under `PREFIX`:

| File | What it is |
|---|---|
| `bin/securl` | the program |
| `lib/securl/libvx_std_core.so` | Vx's runtime library, which securl loads |
| `share/man/man1/securl.1` | the man page: `man securl` |

The installed program finds the library next to it, so the Vx build can go once securl is
installed. `make uninstall`, with the same `PREFIX`, removes the three files. Run `make` before
`sudo make install`, so that the build does not run as root.

## In the place of curl

securl takes curl's options and gives curl's messages and exit codes, so a script can call it
in the place of curl:

```sh
alias curl=securl
```

securl speaks only HTTP and HTTPS. A script that uses FTP, SMTP or another protocol of curl
still needs curl, and fails with exit code 1 under securl.

## Check it

`make test-tls`, `make test-h2` and `make test-h3` run securl's own tests against local
servers, and `make test` runs curl's test suite. [Testing and benchmarks](testing.md) says what
each needs.

## Updates

The [releases](https://github.com/vx-lang/securl/releases) list the changes. A newer securl can
need a newer Vx: the README names the commit, and `tools/build-vx.sh` builds it.
