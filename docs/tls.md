# TLS

TLS and QUIC come from OpenSSL 4.1. securl sets them up as curl does, with curl's options, and
gives curl's exit codes when a check fails.

## Checks by default

- **The certificate chain** must lead to a trusted certificate authority. Exit code 60 if not.
- **The name** must be in the certificate's subjectAltName: securl does not look at the
  subject's common name, and a wildcard stands for one whole label. An IP address must match an
  address of the certificate. The check runs after the handshake, before a request goes.
- **`-k`** turns both checks off, and `-v` then says `SSL Trust: peer verification disabled`.

## Certificate authorities

securl takes `--cacert`, or else the first of 8 system bundles that loads, and `--capath`, or
else `/etc/ssl/certs`. Without these options and `-k`, it takes `CURL_CA_BUNDLE`, `SSL_CERT_FILE`
and `SSL_CERT_DIR`, as curl does. A file that does not load fails with exit code 77. Over TCP,
securl loads them once the client hello has gone, as curl does, so that the work runs while the
server answers.

## Versions and ciphers

securl asks for TLS 1.2 at least, and up to the highest version that OpenSSL has, which is 1.3.
`--tlsv1.2`, `--tlsv1.3` and the others set the lowest version, and `--tls-max` the highest.
securl sets no lists of ciphers, groups or signature algorithms of its own: OpenSSL's defaults
hold, unless `--ciphers`, `--tls13-ciphers`, `--curves` or `--sigalgs` give others. TLS
compression and SSL 3 are off.

## Revocation and pinned keys

- **`--crlfile`** checks each certificate of the chain against the CRLs of the file. A file that
  does not load fails with exit code 82.
- **`--cert-status`** asks the server for its OCSP response, and checks it: signed by a trusted
  authority, for this certificate, at most 4 days old, and "good". Anything else fails with exit
  code 91. securl checks OCSP only when asked, as curl does.
- **`--pinnedpubkey`** takes `sha256//` hashes, separated by `;`, or a file with the key. securl
  checks it after the other checks, also with `-k`, and fails with exit code 90 when the key of
  the server is not one of them. It holds for the first host of the transfer only.

These hold over HTTP/3 too.

## Sessions

securl keeps the TLS sessions of a run, and `-Z` shares them. A session is used again only with
the same host, port and TLS settings: the checks, versions, authorities, client certificate,
cipher lists, CRL file and pinned keys. A TLS 1.3 ticket is used once. A transfer that checks
the server never takes a session made with `-k`. `--no-sessionid` and `--cert-status` turn
reuse off. HTTP/3 makes a new session for each connection.

## HSTS

securl keeps HSTS for the whole run, even without `--hsts`, which adds a file to keep it in.
Only an HTTPS response can set it, `max-age` holds for at most 2 years, and `max-age=0` removes
the host. An `http://` URL, or a redirect, to a host in the list goes to `https://`, on port 443
unless the URL names a port. IP addresses get no entry.

## Proxies

An HTTPS proxy has its own settings: `--proxy-insecure`, `--proxy-cacert`, `--proxy-capath`,
`--proxy-tlsv1`, its ciphers, client certificate, CRL file and pinned key. `-k` does not turn
off the checks of the proxy, and `--proxy-insecure` does not turn off those of the server.
Through a tunnel, the TLS of the server takes the settings of the server.

## Redirects

`-u`, `--oauth2-bearer`, the cookies of `-b`, and the `Authorization` and `Cookie` headers of
`-H` go only to the scheme, host and port of the first URL, unless `--location-trusted`. The
user and password of a URL go only to that URL's host, even with `--location-trusted`. securl
looks up `.netrc` again for each host. A client certificate and `--pinnedpubkey` hold for the
first host only.

## HTTP/3

QUIC checks the certificate and the name as TCP does, with the same authorities, CRL file and
client certificate, and offers ALPN `h3` only. `--http3` starts with QUIC, and goes over TCP when
QUIC fails, for any reason; TCP then checks the server again. `--http3-only` never falls back.
