#!/usr/bin/env bash
# Build libvx_std_core.so, the runtime of Vx programs, for another CPU of Linux, from Vx at the
# commit COMMIT, into DIR. A build of securl for that CPU links it (`make ARCH=...`). No Vx
# release has it yet (vx-lang/Vx#5506). It needs git, Rust with the target of the CPU
# (`rustup target add aarch64-unknown-linux-gnu` or `riscv64gc-unknown-linux-gnu`), and the C
# compiler of the CPU (aarch64-linux-gnu-gcc or riscv64-linux-gnu-gcc).
#
#   tools/build-vx-runtime.sh 0f2d71c3115ea7fcea65fdb1a9be1b9bd62c75ee aarch64 build/aarch64/vx-runtime
set -euo pipefail
commit=$1
arch=$2
dir=$3
case $arch in
  aarch64)
    triple=aarch64-unknown-linux-gnu
    linker=CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER
    ;;
  riscv64)
    triple=riscv64gc-unknown-linux-gnu
    linker=CARGO_TARGET_RISCV64GC_UNKNOWN_LINUX_GNU_LINKER
    # With the LTO of Vx's release profile, the runtime does not build for riscv64
    # (vx-lang/Vx#5509).
    export CARGO_PROFILE_RELEASE_LTO=false
    ;;
  *)
    echo "error: ARCH is aarch64 or riscv64, not '$arch'" >&2
    exit 2
    ;;
esac
export "$linker=$arch-linux-gnu-gcc"
work=$(mktemp -d)
git clone -q --filter=blob:none https://github.com/vx-lang/Vx "$work/vx"
git -C "$work/vx" checkout -q --detach "$commit"
(cd "$work/vx" && CARGO_TARGET_DIR="$work/target" cargo build --release -q -p vx_std_core \
  --target "$triple")
mkdir -p "$dir"
cp "$work/target/$triple/release/libvx_std_core.so" "$dir/"
echo "$dir/libvx_std_core.so: the runtime of Vx $commit for $triple"
echo "The build is in $work; it can go."
