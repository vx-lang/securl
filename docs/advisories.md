# curl's security advisories and securl

curl has published 258 security advisories, from 2000 to December 2026. [advisories.tsv](advisories.tsv)
has a row for each: its bug class, whether securl has the feature, and the evidence for what
securl does. `tools/advisories.py vuln.json` checks the table against curl's list
(https://curl.se/docs/vuln.json) and prints these counts. Before each release the table is
checked again, as [Releasing](releasing.md) says.

| Class | Advisories | Not in securl | Ruled out by Vx | Checked: not affected | Affected | Unclear |
|---|---|---|---|---|---|---|
| Memory safety | 82 | 62 | 19 | 1 | 0 | 0 |
| Resource limits | 12 | 7 | 0 | 4 | 1 | 0 |
| TLS and certificates | 46 | 36 | 0 | 9 | 1 | 0 |
| Clear text instead of TLS | 11 | 4 | 0 | 7 | 0 | 0 |
| Data to the wrong party | 72 | 39 | 0 | 32 | 1 | 0 |
| Parsing and injection | 18 | 9 | 0 | 8 | 1 | 0 |
| Local files | 11 | 6 | 0 | 5 | 0 | 0 |
| Other | 6 | 5 | 0 | 1 | 0 | 0 |
| **All** | 258 | 168 | 19 | 67 | 4 | 0 |

## What the types rule out

A third of the advisories, 82, are memory bugs: buffer overflows and over-reads, use after free,
double free. securl's code outside `src/sys` and `src/os` builds with `--no-trusted-code`: no
raw pointers, no `free`, and a check on every index of a `Vec`. A bug of this class there stops
the program with a message; it cannot read or write outside a buffer. 19 of the 82 are in work
that securl does too, such as its URL, cookie, date and `.netrc` parsers, SOCKS5
(CVE-2023-38545, rated High) and HTTP/2; each row names the file. One more, a use after free in
TLS session caching, cannot happen: securl keeps a session as its bytes, not as an object of
OpenSSL.

The limits: a stop still fails the transfer, an integer in Vx wraps, and the trusted code has
no such guarantee: `src/sys` and `src/os` (489 items, 402 of them OpenSSL calls), OpenSSL
itself and Vx's runtime.

## The other bugs

The types do not rule out a logic bug, such as credentials sent to the wrong host or a
connection reused for the wrong user. For the other 71 in securl's features, the table gives
the evidence: a curl test that securl passes, a check of `tests/tls/run.sh`, or a run against a
local server next to curl 8.23. Four were bugs in securl too, now fixed, with a check each:

- CVE-2014-8150: a CR or LF in a URL went into the request.
- CVE-2014-0139: `0177.0.0.1` and other forms of an IPv4 address were checked as host names, so
  a wildcard name in a certificate could match an address.
- CVE-2022-27782: a connection was reused for another range of TLS versions.
- CVE-2023-38039: 1xx responses for ever did not count in the limit of a request's heads.

## Not in securl

168 are about what securl does not have: protocols other than HTTP and HTTPS, NTLM and
Kerberos, other TLS libraries, and the API of libcurl. That is scope, not safety. securl has
the Public Suffix List built in, as a curl built with libpsl does, so a site cannot set a cookie
for a domain such as `co.uk`.
