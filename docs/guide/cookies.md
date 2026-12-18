# Cookies, HSTS and Alt-Svc

What securl remembers between requests: cookies, the hosts that must use HTTPS, and where a
server says it can be reached.

## Sending cookies

```sh
securl -b "session=abc; theme=dark" https://example.com/
securl -b cookies.txt https://example.com/
```

`-b` with a `=` in its value sends those cookies as they are. Without one, it is a file to read:
a cookie jar of curl's format, or a file of `Set-Cookie` lines. A file that is not there is not
an error.

## Keeping cookies

```sh
securl -c cookies.txt https://example.com/login
securl -b cookies.txt -c cookies.txt https://example.com/account
```

`-c` writes every cookie to the file at the end of the run, in curl's format, which curl can
read too. `-c -` writes them to standard output. With `-b` and `-c` on the same file, a script
keeps its session from one run to the next.

## The cookie engine

`-b` (even `-b ""`) or `-c` turns on the cookie engine. It then keeps the cookies that servers
set during the run, and sends each one where its domain and path say, also after a redirect and
to the later URLs of the command line. `-j` drops the session cookies of `-b`'s file, those
with no expiry, as a browser does when it starts.

The engine follows curl's limits: at most 50 cookies from one response, at most 150 in one
request. As browsers do, the jar keeps at most 180 cookies for a site and 3000 in all, and a new
cookie over a limit drops the oldest. Like curl built with libpsl, securl has the
[Public Suffix List](https://publicsuffix.org) built in: a server cannot set a cookie for a
suffix such as `co.uk`, and a cookie for one is for that host only
([Threat model](../threat-model.md)).

## HSTS

```sh
securl --hsts hsts.txt https://example.com/
```

A host that sends `Strict-Transport-Security` over HTTPS must be reached over HTTPS: securl
turns a later `http://` URL to it into `https://`. securl keeps this for the whole run, even
without `--hsts`; `--hsts` reads the list from a file and writes it back, as curl does.
[TLS](../tls.md#hsts) has the rules.

## Alt-Svc

```sh
securl --alt-svc altsvc.txt https://example.com/
```

A server can say, in an `Alt-Svc` header of an HTTPS response, that it can also be reached over
HTTP/3 or at another place. `--alt-svc` keeps those entries in a file, so a later run can go
straight to HTTP/3. `--alt-svc ""` keeps them for the run only. Without the option, securl
does not use Alt-Svc, as curl.

[Options](../options.md) lists every option.
