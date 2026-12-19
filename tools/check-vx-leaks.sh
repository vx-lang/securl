#!/bin/sh
# Refuse two forms that use the value of f()? without a name, which vxc gets wrong:
#
# - `&f()?`, an argument that lends the value (Vx #4814). Inside an `if`, vxc does not free it,
#   so a loop that does it keeps each one (an HTTP/2 upload kept each 16 KiB piece of its file).
# - `f()?.g()` or `f()?.field`, a method or a field of the value (Vx #5486). vxc can drop the
#   value before the method reads it.
#
# Bind the value to a name first:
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
# A method or a field of the value of f()?, on one line or over two.
if { grep -rnE '\)\?[[:space:]]*\.' src --include='*.vx' | grep -v '^[^:]*:[0-9]*: *//';
     find src -name '*.vx' -exec perl -0777 -ne '
       while (/\)\?[ \t]*\n\s*\./g) {
         my $line = 1 + (substr($_, 0, $-[0]) =~ tr/\n//);
         print "$ARGV:$line: f()? goes on with a method or a field on the next line\n";
       }' {} +; } | grep .; then
  echo "error: the lines above use a method or a field of f()?, which vxc can drop first; name it first." >&2
  exit 1
fi
