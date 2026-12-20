#!/usr/bin/env python3
"""Write docs/options.md and man/securl.1 from man/options.txt.

The option names come from src/securl/options.vx, the exit codes from src/securl/failure.vx,
the version from src/securl/http.vx, and the date from the newest release in CHANGELOG.md.
The script fails when man/options.txt and the code do not name the same options or codes.

    python3 tools/gen-options.py           write the two pages
    python3 tools/gen-options.py --check   fail if they are not up to date
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "man" / "options.txt"
DOCS = ROOT / "docs" / "options.md"
MAN = ROOT / "man" / "securl.1"


def fail(message):
    sys.exit("gen-options: " + message)


def body_of(text, name):
    start = text.index("fn " + name + "(")
    return text[start:text.index("\n}\n", start)]


def as_python(text, name, consts):
    """The boolean expression that the Vx function `name` returns, as Python."""
    body = body_of(text, name)
    expr = " ".join(body[body.index("return ") + 7:body.rindex(";")].split())
    expr = expr.replace("||", " or ").replace("&&", " and ")
    expr = expr.replace("!takes_value(id)", "not takes_value(id)")
    return re.sub(r"OPT_\w+", lambda m: str(consts[m.group(0)]), expr)


def read_code():
    """The options of options.vx: long name -> id, letter -> id, and the ids that take a value
    or a `--no-` form."""
    text = (ROOT / "src" / "securl" / "options.vx").read_text()
    consts = {k: int(v) for k, v in re.findall(r"const (OPT_\w+) : i32 = (\d+);", text)}
    longs = {n: consts[o] for n, o in re.findall(
        r'eq_lit\(name, "([^"]+)"\) \{ return (OPT_\w+); \}', body_of(text, "long_option"))}
    shorts = {chr(int(c)): consts[o] for c, o in re.findall(
        r"letter == (\d+)u8 \{ return (OPT_\w+); \}", body_of(text, "short_option"))}
    value_expr = as_python(text, "takes_value", consts)
    bool_expr = as_python(text, "is_boolean", consts)
    no_builtins = {"__builtins__": {}}

    def takes_value(i):
        return eval(value_expr, no_builtins, {"id": i})

    def boolean(i):
        return eval(bool_expr, no_builtins, {"id": i, "takes_value": takes_value})

    ids = set(longs.values()) | set(shorts.values())
    return longs, shorts, {i for i in ids if takes_value(i)}, {i for i in ids if boolean(i)}


def read_exit_codes():
    """The codes of failure.vx that the code uses, and 0."""
    text = (ROOT / "src" / "securl" / "failure.vx").read_text()
    code = "".join(p.read_text() for p in sorted((ROOT / "src").rglob("*.vx")))
    consts = re.findall(r"^(?:pub |pkg )?const ([A-Z0-9_]+) : i32 = (\d+);", text, re.M)
    codes = {int(v) for k, v in consts
             if k != "ERROR_SIZE" and len(re.findall(r"\b" + k + r"\b", code)) > 1}
    return codes | {0}


def read_version():
    text = (ROOT / "src" / "securl" / "http.vx").read_text()
    version = re.search(r'fn securl_version\(\) -> Vec<u8> \{\s*return lit\("([^"]+)"\)', text)
    return version.group(1).replace("-securl", "")


def read_date():
    text = (ROOT / "CHANGELOG.md").read_text()
    return re.search(r"^## [0-9.]+ \((\d{4}-\d\d-\d\d)\)", text, re.M).group(1)


def read_source():
    """Groups of entries [(names, value, text)], the exit codes [(code, text)], and the
    notes, from man/options.txt."""
    groups, exits, notes = [], [], []
    part = None
    for number, line in enumerate(SOURCE.read_text().splitlines(), 1):
        if line.startswith("#") and part is None:
            continue
        if line.startswith("@group "):
            groups.append((line[7:].strip(), []))
            part = "group"
        elif line == "@exit":
            part = "exit"
        elif line == "@notes":
            part = "notes"
        elif part == "notes":
            notes.append(line)
        elif not line.strip():
            continue
        elif part == "exit":
            m = re.match(r"(\d+)\s+(.*)", line)
            if not m:
                fail(f"options.txt:{number}: an exit code line is `N text`")
            exits.append((int(m.group(1)), m.group(2)))
        elif part == "group" and line.startswith("-"):
            m = re.match(r"(-[^<]*?)(?: (<.*>))?$", line)
            names = [n.strip() for n in m.group(1).split(",")]
            groups[-1][1].append([names, m.group(2), [], number])
        elif part == "group" and line.startswith("  ") and groups[-1][1]:
            groups[-1][1][-1][2].append(line.strip())
        else:
            fail(f"options.txt:{number}: cannot read this line")
    while notes and not notes[-1].strip():
        notes.pop()
    return groups, exits, notes


def check(groups, exits):
    longs, shorts, valued, booleans = read_code()
    seen_ids, seen_longs, seen_shorts = {}, set(), set()
    for _, entries in groups:
        for names, value, text, number in entries:
            where = f"options.txt:{number}"
            ids = set()
            for name in names:
                if name.startswith("--no-") and name[2:] not in longs:
                    base = name[5:]
                    if base not in longs or longs[base] not in booleans:
                        fail(f"{where}: {name} is not an option of options.vx")
                    ids.add(longs[base])
                    seen_longs.add(base)
                elif name.startswith("--"):
                    if name[2:] not in longs:
                        fail(f"{where}: {name} is not an option of options.vx")
                    ids.add(longs[name[2:]])
                    seen_longs.add(name[2:])
                elif len(name) == 2:
                    if name[1] not in shorts:
                        fail(f"{where}: {name} is not an option of options.vx")
                    ids.add(shorts[name[1]])
                    seen_shorts.add(name[1])
                else:
                    fail(f"{where}: cannot read the name {name}")
            if len(ids) != 1:
                fail(f"{where}: {', '.join(names)} are not one option")
            i = ids.pop()
            if i in seen_ids:
                fail(f"{where}: the option of line {seen_ids[i]} again")
            seen_ids[i] = number
            if (value is not None) != (i in valued):
                fail(f"{where}: {names[0]} " + ("takes a value" if i in valued else
                                                 "takes no value"))
            if not text:
                fail(f"{where}: {names[0]} has no text")
    missing = sorted("--" + n for n in set(longs) - seen_longs)
    missing += sorted("-" + c for c in set(shorts) - seen_shorts)
    if missing:
        fail("options.vx has options that options.txt does not: " + " ".join(missing))
    codes = [c for c, _ in exits]
    if sorted(set(codes)) != sorted(read_exit_codes()) or len(codes) != len(set(codes)):
        fail("the exit codes of options.txt are not those of failure.vx: "
             + " ".join(str(c) for c in sorted(set(read_exit_codes()) ^ set(codes))))
    return len(seen_ids)


def anchor(names):
    """The id of an option on the page, its first long name: `options.md#--output`."""
    return next(n for n in names if n.startswith("--"))


def markdown(groups, exits, notes, count):
    out = ["<!-- Made by tools/gen-options.py from man/options.txt. Do not edit. -->", "",
           "# Options", "",
           f"securl takes these {count} options of curl, with curl's syntax, messages and exit",
           "codes. An option that securl does not have fails with exit code 2. Most options",
           "with no value can be turned off again with `--no-` in front, such as",
           "`--no-location`, as in curl.", "",
           "The [guide](guide/downloads.md) shows them at work, and `man securl` has this list",
           "too.", ""]
    out.append(" · ".join(f"[{g}](#{slug(g)})" for g, _ in groups))
    out.append("")
    for group, entries in groups:
        out += [f"## {group}", ""]
        for names, value, text, _ in entries:
            shown = ", ".join(f"`{n}`" for n in names)
            if value:
                shown = shown[:-1] + " " + value + "`"
            out.append(f'- <a id="{anchor(names)}"></a>**{shown}**  ')
            out += ["  " + t for t in text]
        out.append("")
    out += ["## Exit codes", "", "| Code | Meaning |", "|---|---|"]
    out += [f"| {c} | {t} |" for c, t in exits]
    out += ["", "## Notes", ""] + notes
    return "\n".join(out) + "\n"


def slug(text):
    return re.sub(r"[^a-z0-9 -]", "", text.lower()).replace(" ", "-")


def roff_text(text):
    """Markdown with `code`, **bold** and <value> as roff."""
    text = text.replace("\\", "\\e")
    text = re.sub(r"\*\*(.+?)\*\*", r"\\fB\1\\fR", text)
    text = re.sub(r"`([^`]+)`", lambda m: "\\fB" + m.group(1).replace("-", "\\-") + "\\fR",
                  text)
    text = re.sub(r"(?<![\\\w])-", r"\\-", text)
    if text.startswith(".") or text.startswith("'"):
        text = "\\&" + text
    return text


def roff_lines(lines):
    """Markdown paragraphs and `- ` lists as roff."""
    out, para = [], []

    def flush():
        if para:
            out.append(roff_text(" ".join(para)))
            para.clear()

    for line in lines:
        if not line.strip():
            flush()
            out.append(".PP")
        elif line.startswith("- "):
            flush()
            out += [".IP \\(bu 2"]
            para.append(line[2:])
        else:
            para.append(line.strip())
    flush()
    return out


MAN_DESCRIPTION = """\
securl is the curl command-line tool, rewritten in Vx, a memory-safe language. It fetches
and sends data over HTTP/1.1, HTTP/2 and HTTP/3, with or without TLS, with curl's options,
messages and exit codes. TLS and QUIC come from OpenSSL. It calls itself curl in its messages,
so that scripts that read them work unchanged.

Each URL on the command line is one transfer, or several with globs. The body goes to
standard output unless -o or -O names a file.""".splitlines()

MAN_ENVIRONMENT = [
    ("http_proxy", "The proxy for http:// URLs. Only the lower-case name counts, as in curl."),
    ("https_proxy, HTTPS_PROXY", "The proxy for https:// URLs."),
    ("all_proxy, ALL_PROXY", "The proxy for any URL that has none of its own."),
    ("no_proxy, NO_PROXY", "The hosts that go direct, as --noproxy."),
    ("CURL_CA_BUNDLE", "The file of certificate authorities, when no --cacert or -k is given."),
    ("SSL_CERT_FILE, SSL_CERT_DIR", "The file and folder of certificate authorities, when no "
     "CURL_CA_BUNDLE is set."),
    ("NETRC", "The .netrc file of -n, in the place of ~/.netrc."),
    ("CURL_HOME", "Where .curlrc is, before XDG_CONFIG_HOME and HOME."),
    ("XDG_CONFIG_HOME", "Where curlrc (with no dot) is, before HOME."),
    ("HOME", "Where ~/.curlrc and ~/.netrc are."),
    ("COLUMNS", "The width of the terminal, for the progress bar and messages."),
    ("VX_TASK_WORKERS", "The number of threads that the transfers of -Z run on. The default is "
     "4."),
]


def man(groups, exits, notes, version, date):
    out = [f'.\\" Made by tools/gen-options.py from man/options.txt. Do not edit.',
           f'.TH SECURL 1 "{date}" "securl {version}" "User Commands"',
           ".SH NAME", "securl \\- transfer a URL, as curl does, in a memory-safe language",
           ".SH SYNOPSIS", ".B securl", "[options...] <url>...",
           ".SH DESCRIPTION"]
    out += roff_lines(MAN_DESCRIPTION)
    out.append(".SH OPTIONS")
    for group, entries in groups:
        out.append(f".SS {group}")
        for names, value, text, _ in entries:
            shown = ", ".join("\\fB" + n.replace("-", "\\-") + "\\fR" for n in names)
            if value:
                shown += " \\fI" + roff_text(value[1:-1]) + "\\fR"
            out += [".TP", shown, roff_text(" ".join(text))]
    out.append(".SH ENVIRONMENT")
    for name, text in MAN_ENVIRONMENT:
        out += [".TP", "\\fB" + name + "\\fR", roff_text(text)]
    out.append(".SH EXIT CODES")
    for code, text in exits:
        out += [".TP", f"\\fB{code}\\fR", roff_text(text)]
    out.append(".SH NOTES")
    out.append("Where securl differs from curl:")
    out += roff_lines(notes)
    out += [".SH SECURITY",
            "Report a security flaw privately, on GitHub: on the securl repository, open "
            "Security, then Report a vulnerability.",
            ".SH SEE ALSO", ".BR curl (1)", ".PP",
            "The documentation: https://vx\\-lang.github.io/securl/",
            ".br", "The source: https://github.com/vx\\-lang/securl"]
    return "\n".join(out) + "\n"


def main():
    groups, exits, notes = read_source()
    count = check(groups, exits)
    pages = {DOCS: markdown(groups, exits, notes, count),
             MAN: man(groups, exits, notes, read_version(), read_date())}
    if "--check" in sys.argv[1:]:
        stale = [str(p.relative_to(ROOT)) for p, text in pages.items()
                 if not p.exists() or p.read_text() != text]
        if stale:
            fail(" and ".join(stale) + " are not up to date: run `make docs`")
        return
    for path, text in pages.items():
        path.write_text(text)


if __name__ == "__main__":
    main()
