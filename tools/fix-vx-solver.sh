#!/bin/sh
# Make the solver library of the Vx in DIR load the libvx_std_core.so beside it.
#
#   tools/fix-vx-solver.sh ~/vx
#
# Vx's scripts/release/package.sh leaves lib/libvx_solver.so naming the libvx_std_core.so of the
# build folder by its full path (Vx #4826). On another machine, or once that folder is gone, vxc
# cannot load its solver, proves nothing, and fails with E8006. The library finds a bare name
# through its RUNPATH, $ORIGIN. It needs patchelf.
set -eu
so=$1/lib/libvx_solver.so
[ -f "$so" ] || exit 0
old=$(patchelf --print-needed "$so" | grep 'libvx_std_core\.so$' || true)
if [ -n "$old" ] && [ "$old" != libvx_std_core.so ]; then
  patchelf --replace-needed "$old" libvx_std_core.so "$so"
fi
patchelf --print-needed "$so"
