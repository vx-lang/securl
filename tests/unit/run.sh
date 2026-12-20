#!/bin/sh
# Compile and run each unit test program in tests/unit. A test passes when it exits with 0.
# Each test checks its own results with `assert`.
set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
# `make unit` passes the settings of config.mk, and the OpenSSL libraries (TLS_LIBS) that the
# hash functions of src/sys need. For a build for another CPU (ARCH in the Makefile), HOST is
# vxc's `--host` option and CC the C compiler of that CPU, and the tests run under qemu-user.
VXC=${VXC:-vxc}
TLS_LIBS=${TLS_LIBS:--lssl -lcrypto}
VX_LIBDIR=${VX_LIBDIR:-$HOME/.vx/current/lib}
HOST=${HOST:-}
CC=${CC:-cc}
out=${OUT:-$root/build/unit}
mkdir -p "$out"
export PATH="${LLVM_BIN:-/usr/lib/llvm-22/bin}:$PATH"
fail=0
for t in "$here"/*.vx; do
  name=$(basename "$t" .vx)
  # shellcheck disable=SC2086
  if ! "$VXC" $HOST --package sys="$root/src/sys" --package securl="$root/src/securl" \
      --no-trusted-code securl -c "$t" -o "$out/$name.o" > "$out/$name.log" 2>&1; then
    echo "FAIL (compile) $name"; grep -v '^\[JIT\]' "$out/$name.log" | head -20; fail=1; continue
  fi
  # shellcheck disable=SC2086
  $CC "$out/$name.o" $TLS_LIBS -L "$VX_LIBDIR" -lvx_std_core -Wl,-rpath,"$VX_LIBDIR" -o "$out/$name" || { fail=1; continue; }
  if "$out/$name" > "$out/$name.stdout" 2>&1; then
    echo "ok   $name"
  else
    echo "FAIL $name"; tail -20 "$out/$name.stdout"; fail=1
  fi
done
exit $fail
