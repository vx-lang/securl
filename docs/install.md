# Install

securl builds from source, on Linux on x86-64. There are no ready-made binaries yet: vxc
compiles for the CPU of the machine that it runs on, with all of its instructions, so a binary
made on one machine may not run on another.

## What you need

- git, make, a C compiler, Perl and Python 3.
- Rust, patchelf, and LLVM 22 with MLIR from [apt.llvm.org](https://apt.llvm.org/), to build Vx.

## Build

securl needs Vx 0f2d71c, newer than the v0.0.7 release of Vx. `tools/build-vx.sh` builds that
commit into a folder of your choice:

```sh
git clone --recurse-submodules --shallow-submodules https://github.com/vx-lang/securl
cd securl
tools/build-vx.sh 0f2d71c3115ea7fcea65fdb1a9be1b9bd62c75ee ~/vx
printf 'VXC = %s\nVX_LIBDIR = %s\n' ~/vx/bin/vxc ~/vx/lib > config.mk
make
build/securl https://example.com/
```

The first `make` builds OpenSSL too, once. securl itself then takes 3 to 4 minutes: vxc
compiles it on one core.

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
