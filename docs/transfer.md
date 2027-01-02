# How a transfer runs

This page follows one command, `securl -L -o page.html https://example.com/`, through the
code. Each step names the function that does it.

## 1. The command line

`main` (`src/main.vx`) gets the program's rights in a `Root`, and hands them with the words of
the command line to `tool_main` (`src/cli/tool.vx`).

- `tool_main` makes the `Console`, which alone writes to the terminal. When a URL starts with
  `https://`, it starts a task that loads OpenSSL's algorithms while the command line is read.
- `read_and_run` reads the options, and `-K` files, into one `Config` for each `--next` group
  (`src/securl/options.vx`). An option that securl does not know fails with exit code 2.
- `run` makes the `Session` of the run: the cookie jar, HSTS, the Alt-Svc cache, the
  connection pool and the TLS sessions. All the transfers of the run share it.
- `run_all` expands the globs of each URL and `-T` file. Each URL becomes one transfer, unless
  `-Z` runs them at once (step 7).

## 2. Redirects and where credentials go

`run_transfer` and `follow_redirects` (`src/securl/fetch.vx`) parse the URL, turn `http://` into
`https://` for a host in the HSTS list, and fix the scope of the credentials: the scheme, host
and port of the first URL, unless `--location-trusted`. Then each request is one `one_hop`.
With `-L`, a redirect starts another hop, up to 50 by default. A password goes into a request
only when the hop's URL is in the scope of its `Credential`.

## 3. A connection

`one_hop` finds out what the request needs:

- `proxy_for` picks the proxy, from the options or the environment, and `NO_PROXY`.
- For HTTPS, `alt_route` may send the request to an Alt-Svc entry, such as HTTP/3.
- `conn_key` puts every setting that matters for reuse into a `ConnKey` (`src/securl/pool.vx`).
- `pooled_or_new` asks the pool for a connection with an equal key. It reuses one only when
  the whole key is equal, and it keeps up to 5 idle connections.

Without one, `new_conn` opens a connection:

- **TCP:** `peer_addresses` looks up the name, or takes `--resolve` and `--connect-to`.
  `race_connect` starts a connect to the first address, and to the next one 200 ms later, or
  at once when no connect is left running, as curl's happy eyeballs does. The first to connect
  wins.
- **Proxies:** `proxy_leg` reaches the proxy, through SOCKS, HTTP or HTTPS, and `open_tunnel`
  sends `CONNECT`.
- **TLS:** `tls_handshake` runs OpenSSL's handshake, and checks the name, the CRL, the OCSP
  response and the pinned key ([TLS](tls.md)). ALPN picks HTTP/2 or HTTP/1.1.
- **HTTP/3:** `h3_or_tcp` runs QUIC in a task, and falls back to TCP when QUIC fails.
  `quic_phase` does the same without a fallback, for `--http3-only`.

## 4. The request

`send_request` writes the request on the connection:

- HTTP/1.1: `build_request` (`src/securl/http.vx`) writes the head as text.
- HTTP/2: `h2_send_request` (`src/securl/h2.vx`) encodes it with HPACK, in frames.
- HTTP/3: `h3_send_request` (`src/securl/h3.vx`) encodes it with QPACK, on a QUIC stream.

A body from `-d`, `-F` or `-T` follows, from the `ReqBody`. When a pooled connection turns out
closed, or the server refuses the stream, securl sends the request again on a new connection,
at most 5 times, as libcurl does.

## 5. The response head

`next_head` reads the head: `read_head` for HTTP/1.1, and `h2_read_head` or `h3_read_head`,
which decode HPACK or QPACK. Then `take_cookies`, `take_hsts` and `take_alt_svc` store what the
head sets, in the `Session`. A 401 or 407 starts another round of authentication; a 3xx with
`-L`, another hop.

## 6. The body

`body_of` reads the body: by its length, in chunks, or to the end of the connection for
HTTP/1.1, and from DATA frames for HTTP/2 and HTTP/3. Each piece goes to the `Output`
(`src/securl/output.vx`), which runs it through the decoders of `--compressed`, gzip, brotli
or zstd, and writes it to standard output or to the file of `-o`.

A zstd body of 1 MiB or more decodes in two tasks (`body_helped`). This task decodes the
sequences of each block. A helper task decodes its Huffman-coded literals and makes its output
while this one decodes the next block. After each piece of the body, the output waits for the helper
only when no more of the body is there yet, so no output is held back.

The tool opens that file through `src/disk`, the one package that may open files. With
`--no-clobber` it makes the file only when none is there. When the transfer is done, the
connection goes back to the pool.

## 7. Many transfers at once

With `-Z`, `run_parallel` gives the transfers to tasks, at most `--parallel-max` at once. The
tasks run on 4 threads of Vx's shared runtime.

The HTTP/2 connections that transfers share belong to one task of their own, `run_hub`
(`src/securl/mux.vx`). A transfer asks it for a stream, and the task reads and writes the
frames of all of them. A response on one stream and a request on another never wait for each
other.
