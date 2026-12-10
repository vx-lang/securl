#!/bin/sh
# Refuse `&f()?`: an argument that unwraps the Result of a call and lends its value. Inside an
# `if`, vxc does not free that value, so a loop that does it keeps each one (an HTTP/2 upload
# kept each 16 KiB piece of its file). Bind the value to a name first:
#
#   let piece = body.piece(at, end)?;
#   send(&piece)?;
#
#   tools/check-vx-leaks.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root" || exit 1
if grep -rnE '&[A-Za-z_][A-Za-z0-9_.:<>]*\([^;]*\)\?\)' src --include='*.vx' | grep -v '^[^:]*:[0-9]*: *//'; then
  echo "error: the lines above lend the value of f()?, which vxc can leak; name it first." >&2
  exit 1
fi
# The same for a call that goes on over more lines, which the grep above does not see.
if find src -name '*.vx' -exec perl -0777 -ne '
    while (/&[A-Za-z_][\w.:<>]*(\((?:[^()"]++|"(?:[^"\\]|\\.)*"|(?1))*\))\?/g) {
      my ($m, $at) = ($&, $-[0]);
      next unless $m =~ /\n/;
      my $line = 1 + (substr($_, 0, $at) =~ tr/\n//);
      $m =~ s/\s+/ /g;
      print "$ARGV:$line: $m\n";
    }' {} + | grep .; then
  echo "error: the calls above lend the value of f()?, which vxc can leak; name it first." >&2
  exit 1
fi
