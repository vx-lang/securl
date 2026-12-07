#!/usr/bin/env bash
# Build the Vx toolchain at the Vx commit COMMIT into DIR, as Vx's release does, but with the
# LLVM 22 of this machine. DIR then has bin/vxc and lib/libvx_std_core.so, as from
# tools/install-vx.sh. securl needs this while it uses a part of Vx that no release has yet.
# It needs git, Rust, patchelf, and LLVM 22 with MLIR from apt.llvm.org (llvm-config-22).
#
#   tools/build-vx.sh 59791f94d26a52b3518934af6aff9507092f8259 ~/vx
set -euo pipefail
commit=$1
dir=$2
tools=$(cd "$(dirname "$0")" && pwd)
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
mkdir -p "$dir"
cp -R "dist/vx-$commit-x86_64-unknown-linux-gnu/." "$dir"
# What Vx's installer writes: where this machine has LLVM.
printf 'VX_LLVM_BIN="%s"\n' "$(llvm-config-22 --bindir)" > "$dir/etc/llvm-env.sh"
"$tools/fix-vx-solver.sh" "$dir"
"$dir/bin/vxc" --version
echo "The build is in $work; it can go."
