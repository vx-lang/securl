# Getting started

## Build

securl needs Vx 0f2d71c, newer than the v0.0.7 release. Until a release has it,
`tools/build-vx.sh` builds that Vx. It needs Rust, patchelf, and LLVM 22 with MLIR from
apt.llvm.org. securl also needs a C compiler and Perl, for OpenSSL.

```sh
git clone --recurse-submodules --shallow-submodules https://github.com/vx-lang/securl
cd securl
tools/build-vx.sh 0f2d71c3115ea7fcea65fdb1a9be1b9bd62c75ee ~/vx
printf 'VXC = %s\nVX_LIBDIR = %s\n' ~/vx/bin/vxc ~/vx/lib > config.mk
make
```

`make` builds OpenSSL from the submodule once, then securl, into `build/securl`. It optimizes
with the profile in `pgo/securl.profdata`. Only Linux on x86-64 is tested.

## Use

securl takes curl's options, so curl's commands work as they are:

```sh
build/securl https://example.com/
build/securl -L -o page.html https://example.com/
build/securl -I --http3-only https://example.com/
build/securl -Z -O 'https://example.com/files/[1-20].txt'
build/securl -u alice --digest -d @form.txt https://example.com/api
```

An option that securl does not have stops it with curl's message and exit code 2, so a script
that needs one fails at once rather than doing something else. [Options](options.md) lists the
options that securl has, and where they differ from curl's.
