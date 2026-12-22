#!/usr/bin/env bash
# Build the Vx toolchain at the Vx commit COMMIT into DIR, as Vx's release does, but with the
# LLVM 22 of this machine. DIR then has bin/vxc and lib/libvx_std_core.so (.dylib on macOS), as
# from tools/install-vx.sh. securl needs this while it uses a part of Vx that no release has yet.
# It needs git, Rust, and LLVM 22 with MLIR: on Linux from apt.llvm.org (llvm-config-22), with
# patchelf, and on macOS from Homebrew (llvm@22).
#
#   tools/build-vx.sh cdb3b839b114d5186c59fe36916b69c8d82d0f78 ~/vx
set -euo pipefail
commit=$1
dir=$2
work=$(mktemp -d)
git clone -q --filter=blob:none https://github.com/vx-lang/Vx "$work/vx"
cd "$work/vx"
git checkout -q --detach "$commit"
./setup.sh
# shellcheck disable=SC1091
source config.local
# `vxc --version` names the commit.
export CARGO_TARGET_DIR="$work/vx/target" VX_VERSION_WITH_COMMIT=1
cargo build --release
VX_SKIP_BUILD=1 scripts/release/package.sh "$commit"
if [ "$(uname -s)" = Darwin ]; then
  target=aarch64-apple-darwin
  llvm_config=$(brew --prefix llvm@22)/bin/llvm-config
else
  target=x86_64-unknown-linux-gnu
  llvm_config=llvm-config-22
fi
mkdir -p "$dir"
cp -R "dist/vx-$commit-$target/." "$dir"
# What Vx's installer writes: where this machine has LLVM.
printf 'VX_LLVM_BIN="%s"\n' "$("$llvm_config" --bindir)" > "$dir/etc/llvm-env.sh"
"$dir/bin/vxc" --version
echo "The build is in $work; it can go."
