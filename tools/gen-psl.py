#!/usr/bin/env python3
"""Write src/securl/psl_list.vx, the rules of the Public Suffix List, for src/securl/psl.vx.

    python3 -I tools/gen-psl.py public_suffix_list.dat COMMIT DATE > src/securl/psl_list.vx

public_suffix_list.dat is the file of https://github.com/publicsuffix/list at COMMIT, of DATE.

The rules are as libpsl's psl-make-dafsa makes them: a rule `*.name` is `name` with the
wildcard flag, `!name` is `name` with the exception flag, and a name that is not ASCII is there
twice, as it is and as Python's codec `idna` writes it. Two rules of one name stop the script,
as they stop psl-make-dafsa.
"""
import sys

# The flags, as psl.vx reads them: the digit at the start of each line is their sum.
RULE = 1
WILDCARD = 2
EXCEPTION = 4

# The bytes of the text in each push_lit call.
CHUNK = 2000


def fail(message):
    sys.exit("gen-psl: " + message)


def rules(path):
    """The names of the rules and their flags, by name."""
    found = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("//"):
                continue
            rule = line.split()[0]
            if rule.startswith("!"):
                name, flags = rule[1:], EXCEPTION
            elif rule.startswith("*."):
                name, flags = rule[2:], RULE | WILDCARD
            elif "*" in rule:
                fail("a wildcard that is not the first label: " + rule)
            else:
                name, flags = rule, RULE
            if name != name.lower():
                fail("a rule with capital letters: " + rule)
            ascii_name = name.encode("idna")
            names = {ascii_name}
            if not name.isascii():
                names.add(name.encode("utf-8"))
            for n in names:
                if n in found:
                    fail("two rules of " + n.decode("utf-8"))
                found[n] = flags
    return found


def main():
    if len(sys.argv) != 4:
        fail("usage: gen-psl.py public_suffix_list.dat COMMIT DATE")
    path, commit, date = sys.argv[1:]
    found = rules(path)
    text = b"".join(b"%d%s\n" % (flags, name) for name, flags in sorted(found.items()))
    for b in (b'"', b"\\"):
        if b in text:
            fail("a rule with a quote or a backslash")
    out = [
        "// The rules of the Public Suffix List, from https://github.com/publicsuffix/list at",
        f"// {commit[:12]} ({date}). Made by tools/gen-psl.py. Do not edit.",
        "//",
        "// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0. If a",
        "// copy of the MPL was not distributed with this file, You can obtain one at",
        "// https://mozilla.org/MPL/2.0/.",
        "import std::vec;",
        "import sys::text;",
        "",
        f"// The {len(found)} names of the list, and the bytes of the text of `psl_rules`.",
        f"pkg const PSL_NAMES : i32 = {len(found)};",
        f"const PSL_TEXT_BYTES : i32 = {len(text)};",
        "",
        "/// The rules, one on each line, sorted by the bytes of their names: a digit, the sum of",
        "/// the flags of the rule (1 a rule, 2 a wildcard `*.name`, 4 an exception `!name`), and",
        "/// then the name.",
        "pub fn psl_rules() -> Vec<u8> {",
        "  let mut out = Vec<u8>::with_capacity(PSL_TEXT_BYTES);",
    ]
    lines = text.split(b"\n")[:-1]
    chunk = b""
    for line in lines:
        piece = line + b"\\n"
        if len(chunk) + len(piece) > CHUNK:
            out.append('  push_lit(&mut out, "' + chunk.decode("utf-8") + '");')
            chunk = b""
        chunk += piece
    if chunk:
        out.append('  push_lit(&mut out, "' + chunk.decode("utf-8") + '");')
    out += ["  return out;", "}", ""]
    sys.stdout.write("\n".join(out))


main()
