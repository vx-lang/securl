<!-- Made by tools/gen-options.py from man/options.txt. Do not edit. -->

# Options

securl takes these 192 options of curl, with curl's syntax, messages and exit
codes. An option that securl does not have fails with exit code 2. Most options
with no value can be turned off again with `--no-` in front, such as
`--no-location`, as in curl.

The [guide](guide/downloads.md) shows them at work, and `man securl` has this list
too.

[Output](#output) · [Requests](#requests) · [Request bodies and uploads](#request-bodies-and-uploads) · [HTTP versions](#http-versions) · [Redirects](#redirects) · [Authentication](#authentication) · [Cookies and HSTS](#cookies-and-hsts) · [TLS](#tls) · [Proxies](#proxies) · [Names and connections](#names-and-connections) · [Many transfers](#many-transfers) · [Time limits and retries](#time-limits-and-retries) · [Messages](#messages) · [Tracing](#tracing) · [The command line](#the-command-line)

## Output

- <a id="--output"></a>**`-o`, `--output <file>`**  
  Write the body to `<file>` in the place of standard output. With globs, `#1` stands for
  the text of the first glob, and `#<name>` for a named one. `-o -` writes to standard
  output, also binary bytes to a terminal.
- <a id="--remote-name"></a>**`-O`, `--remote-name`**  
  Write the body to a file named as the last part of the URL's path.
- <a id="--remote-name-all"></a>**`--remote-name-all`**  
  Act as if each URL had `-O`.
- <a id="--remote-header-name"></a>**`-J`, `--remote-header-name`**  
  With `-O`, take the file name from the server's `Content-Disposition` header, without any
  directory part. It cannot go with `-C -`.
- <a id="--output-dir"></a>**`--output-dir <dir>`**  
  Put the files of `-o` and `-O` in `<dir>`.
- <a id="--create-dirs"></a>**`--create-dirs`**  
  Make the folders of an `-o` path that do not exist.
- <a id="--remote-time"></a>**`-R`, `--remote-time`**  
  Give the file the time of the server's `Last-Modified` header.
- <a id="--continue-at"></a>**`-C`, `--continue-at <offset>`**  
  Resume a transfer at byte `<offset>`. `-C -` resumes where the output file ends.
- <a id="--no-clobber"></a>**`--no-clobber`**  
  Do not overwrite a file: write to `name-1.ext`, `name-2.ext` and so on in its place.
  `--clobber` turns it back off.
- <a id="--skip-existing"></a>**`--skip-existing`**  
  Skip the transfer when its output file is already there.
- <a id="--remove-on-error"></a>**`--remove-on-error`**  
  Remove the output file when the transfer fails.
- <a id="--out-null"></a>**`--out-null`**  
  Throw the body away.
- <a id="--dump-header"></a>**`-D`, `--dump-header <file>`**  
  Write the response headers to `<file>`; `-` is standard output.
- <a id="--show-headers"></a>**`-i`, `--show-headers`, `--include`**  
  Put the response headers before the body in the output.
- <a id="--no-buffer"></a>**`-N`, `--no-buffer`**  
  Accepted, for curl's sake. It changes nothing in securl.

## Requests

- <a id="--url"></a>**`--url <url>`**  
  The URL to fetch, as one with no option before it. `--url @file` reads one URL from each
  line of the file.
- <a id="--request"></a>**`-X`, `--request <method>`**  
  Send `<method>` in the place of GET, POST or PUT. A redirect keeps it with `-L`.
- <a id="--header"></a>**`-H`, `--header <header>`**  
  Add `Name: value` to the request. `Name:` removes a header that securl would send, and
  `Name;` sends one with no value. `-H @file` reads one header from each line.
- <a id="--user-agent"></a>**`-A`, `--user-agent <name>`**  
  Send `User-Agent: <name>`.
- <a id="--referer"></a>**`-e`, `--referer <url>`**  
  Send `Referer: <url>`. With `;auto` at the end, also set it on each redirect.
- <a id="--get"></a>**`-G`, `--get`**  
  Put the data of `-d` in the URL's query, and send a GET.
- <a id="--url-query"></a>**`--url-query <data>`**  
  Add `<data>` to the URL's query, encoded as with `--data-urlencode`.
- <a id="--head"></a>**`-I`, `--head`**  
  Send a HEAD request, and show the headers of the response.
- <a id="--range"></a>**`-r`, `--range <range>`**  
  Ask for only the bytes in `<range>`, such as `0-499` or `500-`.
- <a id="--time-cond"></a>**`-z`, `--time-cond <time>`**  
  Ask for the body only when it changed after `<time>`: a date, or the time of a file. `-`
  before it asks for the body only when it did not.
- <a id="--etag-save"></a>**`--etag-save <file>`**  
  Save the server's `ETag` to `<file>`.
- <a id="--etag-compare"></a>**`--etag-compare <file>`**  
  Send the ETag of `<file>` in `If-None-Match`.
- <a id="--request-target"></a>**`--request-target <path>`**  
  Send `<path>` as the target of the request line, in the place of the URL's path.
- <a id="--path-as-is"></a>**`--path-as-is`**  
  Keep `/../` and `/./` in the path, unchanged.
- <a id="--compressed"></a>**`--compressed`**  
  Ask for a compressed body, gzip, deflate, brotli or zstd, and decode it.
- <a id="--tr-encoding"></a>**`--tr-encoding`**  
  Ask for a compressed transfer encoding, and decode it.
- <a id="--raw"></a>**`--raw`**  
  Decode no content or transfer encoding: write the body as it came.
- <a id="--ignore-content-length"></a>**`--ignore-content-length`**  
  Read the body to the end of the connection, whatever `Content-Length` says.
- <a id="--http0.9"></a>**`--http0.9`**  
  Allow a response with no status line and no headers.
- <a id="--proto"></a>**`--proto <protocols>`**  
  The protocols that securl may use, such as `=https`. securl has only `http` and `https`.
- <a id="--proto-redir"></a>**`--proto-redir <protocols>`**  
  The protocols that a redirect may go to.
- <a id="--proto-default"></a>**`--proto-default <protocol>`**  
  The protocol of a URL with no scheme, in the place of `http`.

## Request bodies and uploads

- <a id="--data"></a>**`-d`, `--data <data>`**  
  Send `<data>` in a POST request, as a form (`application/x-www-form-urlencoded`). Several
  `-d` join with `&`. `@file` reads the data from a file without its line ends, and `@-` from
  standard input.
- <a id="--data-ascii"></a>**`--data-ascii <data>`**  
  The same as `-d`.
- <a id="--data-binary"></a>**`--data-binary <data>`**  
  As `-d`, but `@file` keeps the bytes of the file as they are.
- <a id="--data-raw"></a>**`--data-raw <data>`**  
  As `-d`, but `@` has no meaning.
- <a id="--data-urlencode"></a>**`--data-urlencode <data>`**  
  As `-d`, but URL-encode the data: `content`, `=content`, `name=content`, `@file` or
  `name@file`.
- <a id="--json"></a>**`--json <data>`**  
  Send `<data>` as JSON in a POST request, with `Content-Type` and `Accept` of
  `application/json`. Several `--json` join, and `@file` reads a file.
- <a id="--form"></a>**`-F`, `--form <name=content>`**  
  Send a multipart form. `name=@file` sends a file, `name=<file` the text of a file, and
  `;type=`, `;filename=`, `;headers=` and `;encoder=` set the part's fields.
- <a id="--form-string"></a>**`--form-string <name=string>`**  
  As `-F`, but `@`, `<` and `;` have no meaning.
- <a id="--form-escape"></a>**`--form-escape`**  
  In the names of `-F` parts, escape `"` and `\` with a `\`, in the place of turning `"`
  into `%22`.
- <a id="--upload-file"></a>**`-T`, `--upload-file <file>`**  
  Upload `<file>` with PUT. `-` reads standard input, and a URL that ends in `/` gets the file
  name added.
- <a id="--crlf"></a>**`--crlf`**  
  Turn each line end of the upload or the POST body into CRLF.
- <a id="--expect100-timeout"></a>**`--expect100-timeout <seconds>`**  
  How long to wait for `100 Continue` before a large body goes anyway. The default is 1
  second.

## HTTP versions

- <a id="--http1.0"></a>**`-0`, `--http1.0`**  
  Use HTTP/1.0.
- <a id="--http1.1"></a>**`--http1.1`**  
  Use HTTP/1.1, also over TLS.
- <a id="--http2"></a>**`--http2`**  
  Use HTTP/2 over TLS when the server agrees, and HTTP/1.1 for `http://`. This is the
  default.
- <a id="--http2-prior-knowledge"></a>**`--http2-prior-knowledge`**  
  Use HTTP/2 at once over `http://`, with no upgrade.
- <a id="--http3"></a>**`--http3`**  
  Try HTTP/3 first, over QUIC, and fall back to TCP when it fails.
- <a id="--http3-only"></a>**`--http3-only`**  
  Use HTTP/3 only.
- <a id="--no-alpn"></a>**`--no-alpn`**  
  Do not offer ALPN in the TLS handshake, so the connection speaks HTTP/1.1.
- <a id="--alt-svc"></a>**`--alt-svc <file>`**  
  Read and write the Alt-Svc cache in `<file>`, so that a server's `Alt-Svc` header can move
  later requests to HTTP/3 or another place.

## Redirects

- <a id="--location"></a>**`-L`, `--location`**  
  Follow redirects. A 301, 302 or 303 turns a POST into a GET; 307 and 308 keep it.
- <a id="--follow"></a>**`--follow`**  
  As `-L`, but when a redirect turns the request into a GET, the method of `-X` goes too.
- <a id="--max-redirs"></a>**`--max-redirs <num>`**  
  Follow at most `<num>` redirects. The default is 50, and `-1` means no limit.
- <a id="--location-trusted"></a>**`--location-trusted`**  
  As `-L`, and send the credentials and cookies of the command line to the hosts of the
  redirects too.
- <a id="--post301"></a>**`--post301`**  
  Keep a POST after a 301.
- <a id="--post302"></a>**`--post302`**  
  Keep a POST after a 302.
- <a id="--post303"></a>**`--post303`**  
  Keep a POST after a 303.

## Authentication

- <a id="--user"></a>**`-u`, `--user <user:password>`**  
  Log in to the server with `<user>` and `<password>`. With no `:` and password, securl asks
  for the password on the terminal, as curl does.
- <a id="--basic"></a>**`--basic`**  
  Use Basic authentication. This is the default.
- <a id="--digest"></a>**`--digest`**  
  Use Digest authentication.
- <a id="--anyauth"></a>**`--anyauth`**  
  Use the method that the server asks for, Basic or Digest.
- <a id="--oauth2-bearer"></a>**`--oauth2-bearer <token>`**  
  Send `Authorization: Bearer <token>`.
- <a id="--aws-sigv4"></a>**`--aws-sigv4 <provider1[:provider2[:region[:service]]]>`**  
  Sign the request with AWS Signature Version 4, with the key and secret of `-u`.
- <a id="--netrc"></a>**`-n`, `--netrc`**  
  Take the user and password from `.netrc`: the file of `NETRC`, else `~/.netrc`.
- <a id="--netrc-optional"></a>**`--netrc-optional`**  
  As `-n`, but a missing file is not an error.
- <a id="--netrc-file"></a>**`--netrc-file <file>`**  
  As `-n`, with `<file>`.
- <a id="--disallow-username-in-url"></a>**`--disallow-username-in-url`**  
  Refuse a URL that has a user name in it.
- <a id="--service-name"></a>**`--service-name <name>`**  
  Accepted, for curl's sake: it is for GSS-API, which securl does not have.

## Cookies and HSTS

- <a id="--cookie"></a>**`-b`, `--cookie <data|file>`**  
  Send cookies: `NAME=VALUE; NAME2=VALUE2`, or the cookies of a file, which also turns the
  cookie engine on.
- <a id="--cookie-jar"></a>**`-c`, `--cookie-jar <file>`**  
  Write the cookies to `<file>` when the run ends; `-` is standard output.
- <a id="--junk-session-cookies"></a>**`-j`, `--junk-session-cookies`**  
  Drop the session cookies of the `-b` file.
- <a id="--hsts"></a>**`--hsts <file>`**  
  Read and write the HSTS cache in `<file>`. securl keeps HSTS for the run also without it.

## TLS

- <a id="--insecure"></a>**`-k`, `--insecure`**  
  Do not check the server's certificate or name.
- <a id="--cacert"></a>**`--cacert <file>`**  
  Trust the certificate authorities in `<file>`.
- <a id="--capath"></a>**`--capath <dir>`**  
  Trust the certificate authorities in `<dir>`.
- <a id="--cert"></a>**`-E`, `--cert <certificate[:password]>`**  
  Send a client certificate.
- <a id="--cert-type"></a>**`--cert-type <type>`**  
  The type of `--cert`: `PEM`, the default, or `DER`. securl has no PKCS#12.
- <a id="--key"></a>**`--key <key>`**  
  The private key of `--cert`, when it is not in the same file.
- <a id="--key-type"></a>**`--key-type <type>`**  
  The type of `--key`: `PEM` or `DER`.
- <a id="--pass"></a>**`--pass <phrase>`**  
  The pass phrase of `--key`.
- <a id="--tlsv1"></a>**`-1`, `--tlsv1`**  
  Use TLS 1.0 or newer.
- <a id="--tlsv1.0"></a>**`--tlsv1.0`**  
  Use TLS 1.0 or newer.
- <a id="--tlsv1.1"></a>**`--tlsv1.1`**  
  Use TLS 1.1 or newer.
- <a id="--tlsv1.2"></a>**`--tlsv1.2`**  
  Use TLS 1.2 or newer. This is the default.
- <a id="--tlsv1.3"></a>**`--tlsv1.3`**  
  Use TLS 1.3.
- <a id="--tls-max"></a>**`--tls-max <version>`**  
  Use TLS `<version>` at most, such as `1.2`.
- <a id="--ciphers"></a>**`--ciphers <list>`**  
  The TLS 1.2 ciphers to offer, in OpenSSL's syntax.
- <a id="--tls13-ciphers"></a>**`--tls13-ciphers <list>`**  
  The TLS 1.3 cipher suites to offer.
- <a id="--curves"></a>**`--curves <list>`**  
  The key exchange groups to offer, such as `X25519:P-256`.
- <a id="--sigalgs"></a>**`--sigalgs <list>`**  
  The signature algorithms to offer.
- <a id="--no-sessionid"></a>**`--no-sessionid`**  
  Do not use a TLS session again.
- <a id="--ssl-sessions"></a>**`--ssl-sessions <file>`**  
  Not in securl: it fails with exit code 2, as a curl built without it.
- <a id="--pinnedpubkey"></a>**`--pinnedpubkey <hashes>`**  
  Fail unless the server's public key is one of `<hashes>` (`sha256//...`, separated by `;`),
  or the key in a file.
- <a id="--crlfile"></a>**`--crlfile <file>`**  
  Check the certificates against the CRLs in `<file>`.
- <a id="--cert-status"></a>**`--cert-status`**  
  Ask for the server's OCSP response, and fail unless it says the certificate is good.

## Proxies

- <a id="--proxy"></a>**`-x`, `--proxy <[protocol://]host[:port]>`**  
  Use a proxy: `http://`, `https://`, `socks4://`, `socks4a://`, `socks5://` or `socks5h://`.
- <a id="--proxy-user"></a>**`-U`, `--proxy-user <user:password>`**  
  Log in to the proxy. With no password, securl asks for it.
- <a id="--proxy-basic"></a>**`--proxy-basic`**  
  Use Basic authentication with the proxy.
- <a id="--proxy-digest"></a>**`--proxy-digest`**  
  Use Digest authentication with the proxy.
- <a id="--proxy-anyauth"></a>**`--proxy-anyauth`**  
  Use the method that the proxy asks for.
- <a id="--proxytunnel"></a>**`-p`, `--proxytunnel`**  
  Go through an HTTP proxy with `CONNECT`, also for `http://`.
- <a id="--noproxy"></a>**`--noproxy <hosts>`**  
  Go to these hosts without the proxy: names, domains, addresses and address ranges such as
  `10.0.0.0/8`, separated by commas. `*` alone means all.
- <a id="--proxy-header"></a>**`--proxy-header <header>`**  
  Add a header to the requests to the proxy.
- <a id="--proxy1.0"></a>**`--proxy1.0 <host[:port]>`**  
  Use an HTTP proxy with HTTP/1.0.
- <a id="--suppress-connect-headers"></a>**`--suppress-connect-headers`**  
  Do not show the response to `CONNECT` with `-i`.
- <a id="--preproxy"></a>**`--preproxy <[protocol://]host[:port]>`**  
  Go to the proxy through this SOCKS proxy.
- <a id="--socks4"></a>**`--socks4 <host[:port]>`**  
  Use this SOCKS4 proxy.
- <a id="--socks4a"></a>**`--socks4a <host[:port]>`**  
  Use this SOCKS4a proxy.
- <a id="--socks5"></a>**`--socks5 <host[:port]>`**  
  Use this SOCKS5 proxy, which gets the address.
- <a id="--socks5-hostname"></a>**`--socks5-hostname <host[:port]>`**  
  Use this SOCKS5 proxy, which gets the host name.
- <a id="--socks5-basic"></a>**`--socks5-basic`**  
  Log in to a SOCKS5 proxy with a user name and password only.
- <a id="--proxy-service-name"></a>**`--proxy-service-name`, `--socks5-gssapi-service <name>`**  
  Accepted, for curl's sake: it is for GSS-API, which securl does not have.
- <a id="--haproxy-protocol"></a>**`--haproxy-protocol`**  
  Send a PROXY protocol v1 line before the request.
- <a id="--haproxy-clientip"></a>**`--haproxy-clientip <ip>`**  
  Send `<ip>` as the client's address in the PROXY line.
- <a id="--proxy-insecure"></a>**`--proxy-insecure`**  
  Do not check the certificate of an HTTPS proxy.
- <a id="--proxy-cacert"></a>**`--proxy-cacert <file>`**  
  Trust these certificate authorities for the proxy.
- <a id="--proxy-capath"></a>**`--proxy-capath <dir>`**  
  Trust the certificate authorities in `<dir>` for the proxy.
- <a id="--proxy-cert"></a>**`--proxy-cert <certificate[:password]>`**  
  A client certificate for the proxy.
- <a id="--proxy-cert-type"></a>**`--proxy-cert-type <type>`**  
  The type of `--proxy-cert`.
- <a id="--proxy-key"></a>**`--proxy-key <key>`**  
  The private key of `--proxy-cert`.
- <a id="--proxy-key-type"></a>**`--proxy-key-type <type>`**  
  The type of `--proxy-key`.
- <a id="--proxy-pass"></a>**`--proxy-pass <phrase>`**  
  The pass phrase of `--proxy-key`.
- <a id="--proxy-tlsv1"></a>**`--proxy-tlsv1`**  
  Use TLS 1.0 or newer with the proxy.
- <a id="--proxy-ciphers"></a>**`--proxy-ciphers <list>`**  
  The TLS 1.2 ciphers for the proxy.
- <a id="--proxy-tls13-ciphers"></a>**`--proxy-tls13-ciphers <list>`**  
  The TLS 1.3 cipher suites for the proxy.
- <a id="--proxy-crlfile"></a>**`--proxy-crlfile <file>`**  
  Check the proxy's certificates against these CRLs.
- <a id="--proxy-pinnedpubkey"></a>**`--proxy-pinnedpubkey <hashes>`**  
  Fail unless the proxy's public key is one of these.

## Names and connections

- <a id="--resolve"></a>**`--resolve <[+]host:port:address[,address]...>`**  
  Use these addresses for `host:port`, with no lookup.
- <a id="--connect-to"></a>**`--connect-to <host1:port1:host2:port2>`**  
  Connect to `host2:port2` for requests to `host1:port1`. The request and TLS keep the first
  name.
- <a id="--unix-socket"></a>**`--unix-socket <path>`**  
  Connect through this Unix-domain socket.
- <a id="--ipv4"></a>**`-4`, `--ipv4`**  
  Use IPv4 addresses only.
- <a id="--ipv6"></a>**`-6`, `--ipv6`**  
  Use IPv6 addresses only.
- <a id="--interface"></a>**`--interface <name>`**  
  Send from this interface, host name or address.
- <a id="--local-port"></a>**`--local-port <num[-num]>`**  
  Send from this local port, or a port in this range.
- <a id="--doh-url"></a>**`--doh-url <url>`**  
  Look names up with DNS over HTTPS, at `<url>`.
- <a id="--doh-insecure"></a>**`--doh-insecure`**  
  Do not check the certificate of the DNS-over-HTTPS server.
- <a id="--doh-cert-status"></a>**`--doh-cert-status`**  
  Check the OCSP response of the DNS-over-HTTPS server.
- <a id="--happy-eyeballs-timeout-ms"></a>**`--happy-eyeballs-timeout-ms <ms>`**  
  How long a connect gets before the next address starts too. The default is 200.
- <a id="--no-keepalive"></a>**`--no-keepalive`**  
  Send no TCP keepalive probes.
- <a id="--keepalive-time"></a>**`--keepalive-time <seconds>`**  
  The idle time before the first keepalive probe, and between probes. The default is 60.
- <a id="--keepalive-cnt"></a>**`--keepalive-cnt <count>`**  
  How many probes go before the connection counts as dead. The default is 9.
- <a id="--no-tcp-nodelay"></a>**`--no-tcp-nodelay`**  
  Let TCP wait to send small packets (Nagle's algorithm). securl sends them at once by
  default.
- <a id="--ip-tos"></a>**`--ip-tos <tos>`**  
  The IPv4 type of service, or IPv6 traffic class, of the packets: a number or a name such as
  `CS1` or `AF11`.
- <a id="--vlan-priority"></a>**`--vlan-priority <priority>`**  
  The VLAN priority of the packets, 0 to 7.

## Many transfers

- <a id="--parallel"></a>**`-Z`, `--parallel`**  
  Run the transfers at the same time.
- <a id="--parallel-max"></a>**`--parallel-max <num>`**  
  Run at most `<num>` transfers at once. The default is 50.
- <a id="--parallel-max-host"></a>**`--parallel-max-host <num>`**  
  Run at most `<num>` transfers to one host at once.
- <a id="--parallel-immediate"></a>**`--parallel-immediate`**  
  Open a connection for each transfer at once, in the place of waiting to share one.
- <a id="--next"></a>**`-:`, `--next`**  
  Start a new group of options for the URLs that follow.
- <a id="--globoff"></a>**`-g`, `--globoff`**  
  Take `{}` and `[]` in URLs as they are, not as globs.
- <a id="--rate"></a>**`--rate <max/time>`**  
  Start at most `<max>` transfers in each `<time>`, such as `2/s` or `10/m`.
- <a id="--fail-early"></a>**`--fail-early`**  
  Stop the run at the first transfer that fails.

## Time limits and retries

- <a id="--max-time"></a>**`-m`, `--max-time <seconds>`**  
  Give up on a transfer after `<seconds>`, which may have a fraction.
- <a id="--connect-timeout"></a>**`--connect-timeout <seconds>`**  
  Give up on a connect after `<seconds>`. The default is 300.
- <a id="--retry"></a>**`--retry <num>`**  
  Retry a transfer that fails in a way that may pass later, up to `<num>` times.
- <a id="--retry-delay"></a>**`--retry-delay <seconds>`**  
  Wait `<seconds>` between retries, in the place of a wait that doubles from 1 second.
- <a id="--retry-max-time"></a>**`--retry-max-time <seconds>`**  
  Retry only within `<seconds>`.
- <a id="--retry-connrefused"></a>**`--retry-connrefused`**  
  Also retry when the connection is refused.
- <a id="--retry-all-errors"></a>**`--retry-all-errors`**  
  Retry on any error.
- <a id="--speed-limit"></a>**`-Y`, `--speed-limit <speed>`**  
  Fail a transfer slower than `<speed>` bytes per second for the time of `-y`.
- <a id="--speed-time"></a>**`-y`, `--speed-time <seconds>`**  
  The time of `-Y`. The default is 30.
- <a id="--limit-rate"></a>**`--limit-rate <speed>`**  
  Keep the transfer at most at `<speed>` bytes per second, with `k`, `M` or `G` after it.
- <a id="--max-filesize"></a>**`--max-filesize <bytes>`**  
  Fail when the body is larger than `<bytes>`.

## Messages

- <a id="--fail"></a>**`-f`, `--fail`**  
  Fail with exit code 22, and write no body, when the server answers 400 or more.
- <a id="--fail-with-body"></a>**`--fail-with-body`**  
  As `-f`, but write the body.
- <a id="--silent"></a>**`-s`, `--silent`**  
  Show no progress meter and no error messages.
- <a id="--show-error"></a>**`-S`, `--show-error`**  
  With `-s`, still show error messages.
- <a id="--verbose"></a>**`-v`, `--verbose`**  
  Show the connection, the request and the response headers, and what TLS did.
- <a id="--progress-bar"></a>**`-#`, `--progress-bar`**  
  Show a bar in the place of the progress meter.
- <a id="--no-progress-meter"></a>**`--no-progress-meter`**  
  Show no progress meter, but still show errors.
- <a id="--no-styled-output"></a>**`--no-styled-output`**  
  Do not show header names in bold on a terminal.
- <a id="--stderr"></a>**`--stderr <file>`**  
  Write the messages to `<file>`; `-` is standard output.
- <a id="--write-out"></a>**`-w`, `--write-out <format>`**  
  Write `<format>` after each transfer, with variables such as `%{http_code}`, `%{json}`,
  `%header{name}` and `%output{file}`.

## Tracing

- <a id="--trace"></a>**`--trace <file>`**  
  Write a dump of all the bytes in and out to `<file>`.
- <a id="--trace-ascii"></a>**`--trace-ascii <file>`**  
  As `--trace`, with text only.
- <a id="--trace-time"></a>**`--trace-time`**  
  Put the time before each line of `-v` and the traces.
- <a id="--trace-ids"></a>**`--trace-ids`**  
  Put the transfer and connection ids before each line.
- <a id="--trace-config"></a>**`--trace-config <list>`**  
  Add the lines of these parts to `-v`, such as `http/2` or `ssl`.
- <a id="--libcurl"></a>**`--libcurl <file>`**  
  Write C source that does the same transfers with libcurl.

## The command line

- <a id="--config"></a>**`-K`, `--config <file>`**  
  Read options from `<file>`, one on each line; `-` is standard input.
- <a id="--disable"></a>**`-q`, `--disable`**  
  As the first option: do not read `~/.curlrc`.
- <a id="--variable"></a>**`--variable <name=value>`**  
  Set a variable for `--expand-` options: `name=text`, `name@file`, or `%NAME` for an
  environment variable. `--expand-OPTION` puts `{{name}}` into the value of `OPTION`.
- <a id="--help"></a>**`-h`, `--help`**  
  Show a short list of options.
- <a id="--version"></a>**`-V`, `--version`**  
  Show the version and quit.
- <a id="--manual"></a>**`-M`, `--manual`**  
  securl has no built-in manual: see `man securl` or the website.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Success. |
| 1 | The URL's scheme is not `http` or `https`. |
| 2 | The command line is wrong: an unknown option, or a value that is missing or bad. |
| 3 | The URL is malformed. |
| 4 | securl does not have the feature yet, such as HTTP/3 through an HTTP proxy. |
| 5 | The proxy's name could not be looked up. |
| 6 | The host's name could not be looked up. |
| 7 | The connection failed. |
| 8 | The server's answer is not HTTP that securl can read. |
| 16 | An error of HTTP/2 framing. |
| 18 | The body ended before its length. |
| 22 | With `-f`, the server answered with a status of 400 or more. |
| 23 | Writing the output failed. |
| 25 | The upload failed. |
| 26 | Reading a file or standard input failed. |
| 27 | Out of memory. |
| 28 | A time limit ran out. |
| 33 | The server does not take the range, or a resume does not fit the file. |
| 35 | The TLS handshake failed. |
| 43 | The options ask for something that cannot be done, such as resuming an upload. |
| 45 | `--interface` or `--local-port` could not bind the socket. |
| 47 | Too many redirects. |
| 49 | A value of `--resolve` or `--connect-to` is malformed. |
| 52 | The server sent nothing. |
| 55 | Sending failed. |
| 56 | Receiving failed. |
| 58 | The client certificate or its key could not be used. |
| 59 | The cipher list could not be used. |
| 60 | The server's certificate or name did not pass the check. |
| 61 | The body's content encoding could not be decoded. |
| 63 | The body is larger than `--max-filesize`. |
| 67 | The server refused the login. |
| 77 | The file or folder of certificate authorities could not be read. |
| 82 | The CRL file could not be read. |
| 90 | The server's public key is not one of `--pinnedpubkey`. |
| 91 | The OCSP response does not say that the certificate is good. |
| 92 | An error of one HTTP/2 stream. |
| 95 | An error of HTTP/3. |
| 96 | The QUIC connection failed. |
| 97 | The proxy failed, in its SOCKS or CONNECT handshake. |
| 100 | A part of the request or the response is too large, such as a header line over 100 KB. |

## Notes

- **Globs:** `{a,b}` and `[1-10:2]` in a URL or a `-T` name, `#1` and `#<name>` in `-o`.
  Each URL takes the `-o`, `-O` and `-T` of its position, as in curl.
- **`-K`:** the tool reads the file and hands its lines to the parser, which cannot open a
  file.
- **`-4` and `-6`:** securl looks the name up and connects to its first address of that family.
- **`--doh-url`:** AAAA and A over one connection, HTTP/2 when ALPN picks it, cached for the
  run. The two questions go one after the other, not at once.
- **`-w`:** securl has no `%{certs}` or `%{num_certs}`, so `%{json}` gives them as for a
  transfer with no certificate.
- **`-Z`:** the transfers share the cookies, HSTS, TLS sessions and idle connections, and
  multiplex on HTTP/2 connections. A proxy, HTTP/3, `-T` of a file, `--limit-rate`,
  `--speed-limit` and a trace keep a transfer on a connection of its own. `--libcurl`,
  `--rate`, an upload from standard input, a trace file and `--doh-url` make the transfers run
  one after another.
- **`--ip-tos` and `--vlan-priority`:** over TCP, securl sets them after the connect, not
  before it as curl does (Vx #4634). Over HTTP/3 they come before it.
- **`--speed-limit`:** checked while securl reads. An upload that stops waits for `-m`.
- **`-v`:** curl's lines. A CA file that does not load fails before the handshake; curl sends
  its client hello first. Over HTTP/2, a `[N bytes data]` line can come at another place.
- **`--trace-config`:** securl has no MULTI, TIMER, DNS or HAPPY-EYEBALLS steps to trace.
- **Output to a terminal:** curl treats every later transfer as one to the terminal once one
  is; securl decides for each transfer.
- **`.netrc` and `--oauth2-bearer`:** go only to the host that they are for, also after a
  redirect.
- **`--crlfile` and `--pinnedpubkey`:** securl reads the files once, when the run starts; curl
  reads them for each connection.
