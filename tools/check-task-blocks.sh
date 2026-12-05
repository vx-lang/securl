#!/bin/sh
# Check that each task of securl gets a heap block as large as its values need (Vx #4633).
#
#   VXC=vxc PKGS="--package ..." LLVM_BIN=/usr/lib/llvm-22/bin tools/check-task-blocks.sh
#
# vxc takes the size of the block of a `spawn` from LLVM IR that names no data layout, so LLVM
# folds it with its default layout, where an i64 is aligned to 4 bytes. The code that fills the
# block is laid out for the machine. So a block can be too small, and the task then writes past
# its end. This script compiles the program to LLVM IR, as long as a build takes, translates it
# with no data layout and with the one of this machine, and compares the size of each block.
set -eu
llvm=${LLVM_BIN:-/usr/lib/llvm-22/bin}
work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT
# shellcheck disable=SC2086
PATH="$llvm:$PATH" "${VXC:?}" ${PKGS:?} --action emit-llvm src/main.vx > "$work/ir.mlir" \
  2> "$work/vxc.err" || { cat "$work/vxc.err"; exit 1; }
layout=$("$llvm/clang" -S -emit-llvm -x c /dev/null -o - | sed -n 's/^target datalayout = "\(.*\)"$/\1/p')
sed "1s|module attributes {|module attributes {llvm.data_layout = \"$layout\", |" \
  "$work/ir.mlir" > "$work/ir-layout.mlir"
"$llvm/mlir-translate" --mlir-to-llvmir "$work/ir.mlir" -o "$work/default.ll"
"$llvm/mlir-translate" --mlir-to-llvmir "$work/ir-layout.mlir" -o "$work/machine.ll"
python3 -I - "$work/default.ll" "$work/machine.ll" <<'EOF'
import re
import sys


def blocks(path):
    """The function and the size of the last malloc before each task start, in order."""
    out = []
    function, size = None, None
    for line in open(path):
        m = re.match(r"define .*@([^(]+)\(", line)
        if m:
            function, size = m.group(1), None
        m = re.search(r"call ptr @malloc\(i64 (\d+)\)", line)
        if m:
            size = int(m.group(1))
        if "call" in line and "@vx_task_start_at(" in line:
            out.append((function, size))
    return out


default, machine = blocks(sys.argv[1]), blocks(sys.argv[2])
bad = 0
for (function, got), (_, need) in zip(default, machine):
    if got is None or need is None or got < need:
        print("FAIL a task of %s gets %s bytes and needs %s" % (function, got, need))
        bad = 1
    else:
        print("ok   a task of %s: %d bytes" % (function, got))
if len(default) != len(machine) or not default:
    print("FAIL the two translations have %d and %d task starts" % (len(default), len(machine)))
    bad = 1
sys.exit(bad)
EOF
