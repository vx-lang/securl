# Changes

## Unreleased

- **A review of what a hostile peer can do (#55 to #72).** 18 reports of about 70 claims;
  about 25 claims are what curl does too, or need input from the user, and are not bugs. Fixed:
  - **Proxies:** a CONNECT or SOCKS reply with bytes after it in the same read stopped securl on
    an assertion; it now fails with exit 97 (#56). A proxy that answers 407 again and again
    stops after 50 rounds (#65). `-4` and `-6` apply to the address that a SOCKS5 proxy gets
    (#71), and a NUL in the user of a SOCKS4 proxy is refused (#65).
  - **HTTP/2:** a header block that named one large field of the HPACK table again and again
    could take gigabytes; it stops at 1 MiB (#57). Under `-Z`, a stream that the connection
    dropped left its transfer waiting forever (#58), and a server could send past the window
    of a stream into memory (#72). PING frames, DATA on stream 0, the fields of a response and
    its trailers follow nghttp2's rules, with curl's errors (#59, #72). Too many CONTINUATION
    frames end the connection, also in trailers (#57).
  - **HTTP/3:** a SETTINGS frame of many entries took minutes of CPU; more than 64 end the
    connection (#60). DATA or HEADERS after the trailers end it, as a second block of trailers
    does (#60).
  - **`-Z -v`:** the task of a shared HTTP/2 connection wrote TLS messages into the log of a
    transfer that another thread read, and a connection from the pool kept the log of the
    transfer before (#55).
  - **DoH:** a chunk size of 8 hex digits could wrap past the limit of 3000 bytes, and the
    trailers and 1xx heads of an answer had no limit (#67).
  - **Decoding:** each layer of `Content-Encoding` decoded all of a read before the next layer
    and the check of `--max-filesize`, so a few hundred bytes could take gigabytes of memory, or
    stop securl past 2 GiB. Each decoder now gives at most about 1 MB at a time, which goes on
    before it decodes more: 1 GB in three layers of gzip takes 12 MB, and as fast as before
    (#62).
  - **Files:** `--max-filesize` with a larger Content-Length emptied the `-o` file before it
    failed (#62). A `--retry` with `--no-clobber` or `-J` opened the file of the try before by
    its name, following a link that another user of the folder put there; it now makes the
    file again with `O_EXCL` (#70). A failure no longer removes a link of the user's, and the
    files of `-c`, `--hsts` and others get all their bytes (#70).
  - **Smaller ones:** `-:` ends a word of short options, as in curl (#68).
    `--disallow-username-in-url` refuses `http://:pw@host` (#65). The zone of an IPv6
    address is part of an origin (#65). A Location with `#` right after the host resolves
    (#63). `--no-sessionid` keeps no TLS 1.3 ticket (#66). `-4` and `-6` are part of the key
    of a connection and of a DoH lookup (#66). `--tls-max` below 1.3 turns HTTP/3 off, as in
    curl (#66). A 101, and a Content-Length too large for 63 bits, close the connection
    (#72). `--form-escape` refuses a name with CR or LF, as curl 8.23 (#70).
  - **Network (#71):** HTTP/3 binds its UDP socket to `--interface` and `--local-port`, as TCP
    does; it used the default interface and any port. `-4` and `-6` with an address of the
    other family fail, as in curl. On macOS, the scope id of a link-local address of an
    interface comes from the address, where macOS keeps it.
  - **HTTP/3 errors:** a connection that securl ended for an error of the server closed with no
    code: OpenSSL waited to send what its streams held, and the drop then reset them. It now
    closes at once, with the HTTP/3 error, and with H3_NO_ERROR after a transfer.
- **Vx cdb3b83:** securl builds with a newer Vx main, which fixes the crash of HTTP/3 through a
  proxy on RISC-V (Vx #5508) and builds Vx's solver for any x86-64 CPU with AVX2 (Vx #5587).
  Vx now asks for a level on each struct, const and field (Vx #5349, #5388), so each one has
  the lowest level that its uses need. The profile of `make` is new.
- **ARM64:** `make ARCH=aarch64` builds securl for Linux on ARM64 on an x86-64 machine, and the
  tests run it under qemu, where it passes all of them. CI does the same, and then runs the
  build again on an ARM64 machine (#51).
  `tools/build-vx-runtime.sh` builds Vx's runtime library for ARM64, as no Vx release has it
  yet. `ARCH=riscv64` builds for RISC-V too, and CI tests it the same way, on a RISC-V
  machine of the RISE project too (#52).
- **macOS:** securl builds on macOS on Apple Silicon and passes its tests there, and CI makes a
  package of it for each commit (#53). The numbers of the system, such as its error numbers and
  the layout of a socket address, come from a package of their own, `src/os/linux` or
  `src/os/darwin`, which the Makefile picks. `-V` names macOS as config.guess does, such as
  `aarch64-apple-darwin24.6.0`.
- **`-V`** names the system as curl does, from the CPU that runs it, such as
  `aarch64-unknown-linux-gnu`. It said `x86_64-pc-linux-gnu` on every CPU (#49).
- **Tests:** four checks no longer depend on the speed of the machine, which failed under qemu
  (#50).
- **Values that Vx could drop too soon:** two places used a method of the value of `f()?`,
  which vxc can free before the method reads it (Vx #5486). They name the value first, and
  `make audit` refuses the form.
- **zstd:** on processors with AVX-512, LLVM had put two lanes of the checksum into one slow
  vector multiply (Vx #5201). A check after each lane stops it: the checksum of 100 MB takes 8
  ms in the place of 14, and 100 MB of text decodes in 121 ms in the place of 125 (curl: 94).
- **Bench:** a compressor that fails no longer leaves an empty file, which the next
  `make bench` then timed as 100 MB of brotli.
- **HTTP/3 uploads:** OpenSSL now builds with a patch of ours that finds the largest datagram the
  path carries (path MTU discovery, RFC 8899), up to 1452 bytes. OpenSSL 4.1 sent each datagram at
  1200 bytes, so an upload of 100 MB over HTTP/3 took 1.12 times curl's time
  ([openssl/openssl#33398](https://github.com/openssl/openssl/issues/33398)); now it takes 0.97
  times (297 ms, curl: 306). The patch is in `third_party/openssl-patches`, and goes away when
  OpenSSL has the change. The Makefile builds OpenSSL from a copy of the submodule with the
  patches, and a test of `make test-h3` checks that an upload goes out in datagrams of about 1450
  bytes.

## 1.0.0 (2026-12-18)

The first stable release: from now on, a change that could break a script waits for 2.0, as
[Releasing](docs/releasing.md) says. securl passes all 769 of curl's HTTP tests, and
[docs/advisories.md](docs/advisories.md) checks it against each of curl's 258 security
advisories.

- **`--noproxy`, `no_proxy` and `NO_PROXY`** take address ranges such as `10.0.0.0/8` and
  `fe80::/10`, as curl does (#43). As in curl, `*` means all hosts only when it is the whole
  list, a dot at the end of a name does not count, and a blank ends a name as a comma does.
- **`~/.curlrc`:** securl reads the config file of the user before the command line, as curl
  does: the first of `$CURL_HOME/.curlrc`, `$XDG_CONFIG_HOME/curlrc`, `~/.curlrc` and
  `~/.config/curlrc` that exists (#44). `-q` as the first option turns it off. With no
  arguments, a URL in the file is enough.
- **`-u alice`**, with no password, asks for it on the terminal with the echo off, as curl
  does, and `-U` too (#45). It sent an empty password.
- **Empty values:** `-X`, `--url`, `-o`, `-r`, `--capath`, `--proxy-capath`, `-D`, `--trace`,
  `--trace-ascii` and a URL refuse an empty value with exit code 2, as in curl.
- **HTTP/3 through an HTTP or HTTPS proxy:** with `--http3-only`, or after Alt-Svc moved a
  request to HTTP/3, QUIC goes through the proxy in a CONNECT-UDP tunnel (RFC 9298), as curl
  sends it (#46). It went over TCP. With `--http3` and a proxy, securl still uses TCP, where curl
  tries QUIC and TCP at once.
- **The Public Suffix List** is built in, as in curl built with libpsl: a server cannot set a
  cookie for a suffix such as `co.uk` or `github.io`, and a cookie for one, from a server of
  that name or from a `-b` file, is for that host only. `-V` lists `PSL`, and curl's PSL tests
  run. `tools/gen-psl.py` makes the table from the list at one commit.
- **The cookie jar** keeps at most 180 cookies for a site and 3000 in all, as browsers do; a new
  cookie over a limit drops the oldest. curl has no such limit.
- **HTTP/2:** nghttp2's limits, which curl has: at most 32 entries in a SETTINGS frame, at most
  1000 answers to PING and SETTINGS waiting to go, and 10000 frames that do no work (PRIORITY,
  unknown types, empty DATA) at once, then 330 a second. The answers to the frames of one read
  now go in one write.
- **curl's advisories:** the 19 that curl published on 2026-12-09 are in
  [docs/advisories.md](docs/advisories.md), and none affects securl. Some rows said that
  securl lacks a feature that it has since gained, such as TLS sessions, OCSP stapling, HTTP/3
  or the Public Suffix List. Those advisories were checked again, and new tests cover them.
- **[Releasing](docs/releasing.md)** says how a release is made, and what a version number
  promises from 1.0.
- **The build** has a new profile of securl at work (`pgo/securl.profdata`), as 89 functions
  had changed since the last one.

## 0.8.0 (2026-12-14)

About curl's speed on most transfers and less time on many small ones, OpenSSL 4.1, a website
with a guide and the security and design of securl, a man page, and `make install`.

- **A website:** [vx-lang.github.io/securl](https://vx-lang.github.io/securl/) has a guide to
  each feature, the list of options, the threat model, memory safety, TLS, and the design.
  `SECURITY.md` says how to report a flaw.
- **A man page:** `man/securl.1`. `make docs` writes it and `docs/options.md` from
  `man/options.txt`, and fails when that file and `src/securl/options.vx` do not name the same
  options. CI checks that both pages are up to date.
- **`make install`:** puts securl, Vx's runtime library and the man page under `PREFIX`
  (`/usr/local`), and the program then loads the library from there. `make uninstall` removes
  them.
- **`-h`** no longer says that securl speaks only HTTP/1.1 and HTTPS.
- **Fixed:** `-w @file` wrote `@file` in the place of the format in the file. As in curl, it
  reads the file, or standard input for `-w @-`, without its CR and LF bytes, and a file that
  does not open fails with exit code 26.
- **`-w '%{json}'`:** all of curl's variables as one JSON object, which curl's
  `tests/http/scorecard.py` reads. New variables `%{url.*}`, `%{urle.*}`, `%{speed_download}`,
  `%{speed_upload}`, `%{xfer_id}`, `%{conn_id}`, `%{proxy_used}`, `%{ssl_verify_result}`,
  `%{proxy_ssl_verify_result}`, `%{tls_earlydata}` and `%{ftp_entry_path}`, as in curl.
- **`make bench`:** times securl against a curl on the same transfers from a local nginx,
  uploads too. `CASES=upload make bench` runs some of them.
- **Faster:** securl builds with `-O2` (`VXFLAGS`); vxc's default is `-O0` (#28). Copies of
  bytes go in one step, or 16 bytes at a time when short, and the gzip, brotli and zstd
  decoders read their bits in one load and keep their history in place (#32, #33). The TLS
  contexts and the certificate authorities wait for the first TLS connection, so a plain
  `http://` URL loads neither (#34). A transfer takes fewer shared locks, which `-Z` waits on
  (#30), and HTTP/3 handles the events of QUIC once for each wait, as curl does. securl builds
  with Vx 59791f9, whose drops cost less: a request takes about 30% less time, and the build
  half as long (#34).
- **`-T` streams the file:** as curl, the upload of a file reads it as it goes, so it no longer
  takes as much memory as the file (100 MB: 12 MB in the place of 112 to 144 MB) (#36).
- **`-Z` shares HTTP/2 connections:** as curl multiplexes them, the transfers of `--parallel`
  share an HTTP/2 connection, each on a stream of its own, and a transfer waits for the
  connection that another one opens, unless `--parallel-immediate`. A task of its own owns each
  connection. 1000 requests, 50 at a time: 70 ms in the place of 105 (curl: 20) (#31).
- **`-Z` over HTTP/2 allocates less:** a stream gives its header fields to its transfer as one
  block of bytes, its events go in vectors that the task of the connection and the transfer
  swap, and HPACK takes each Huffman code from a table. So the task seldom frees what a
  transfer allocated, which waited for the lock of glibc's arena. 1000 requests, 50 at a time:
  34 ms in the place of 57 (curl: 20).
- **`-Z` over HTTP/2 wakes less:** the task of a connection wakes a transfer only for its head,
  its data and its end, and a second task rings the bells. A transfer encodes its own request
  and takes a stream of a shared connection with no lock, and the transfers that wait for a new
  connection get their stream with the ring. What a transfer and the task give each other goes
  back to the thread that allocated it to be freed.
- **Fewer allocations:** an empty vector takes no memory (Vx's `Vec::new` takes room for two),
  a comparison with a literal copies nothing, a header line is copied once, and HPACK, the
  parse of a URL and `-w` copy less: a request over HTTP/2 makes about 160 allocations in the
  place of 700 (curl: about 90). 1000 requests, 50 at a time over HTTP/2: 16 ms in the place
  of 32 (curl: 20); in a row: 60 ms in the place of 67 (curl: 67). The decoders of br and zstd
  use the same output buffer for each piece.
- **`-Z` memory stays flat:** a job is made when it starts, as curl makes its transfers from
  its globs. The HPACK table frees the entries that it evicts, a worker keeps its idle
  connection in a box, and two leaks of each request are gone. 100,000 requests, 50 at a time
  over HTTP/2: 20 MB in the place of 122 (curl: 10).
- **Vx 1f204a5:** a wake with no thread waiting makes no system call, and waits spread over
  more buckets: `-Z` takes about 30% less system time. An unlock of a `Mutex` wakes only the
  next waiters: over HTTP/1.1, `-Z` takes about 12% less CPU. A drop takes no stack slot of its own, so
  a transfer takes 6 KB less stack. The build at `-O2` takes 3 minutes in the place of 2 hours.
- **`-Z` takes fewer shared locks:** a transfer reads the HSTS cache, and a TLS connection
  its context, with no lock once they are ready.
  A connection makes its HPACK and QPACK tables at their first use, and its read buffer in one
  call. 1000 requests, 50 at a time: over HTTP/1.1 28 ms in the place of 31 (curl: 41), and
  over plain HTTP 12 ms in the place of 35 (curl: 18).
- **Less memory and fewer allocations:** a connection reads into 16 KB until a read fills that,
  and the head of an HTTP/1 response and the effective URL take fewer copies. 1000 requests, 50
  at a time over HTTP/1.1: 26 MB in the place of 29 (curl: 15), and 171 allocations for each
  request in the place of 193 (curl: 133).
- **The end of `-Z` is shorter:** in the last group, each worker closes its own connection as
  the run ends, where the exit closed them one after another. 1000 requests, 50 at a time:
  over HTTP/1.1, 26.6 ms and 116 ms of CPU in the place of 28.7 and 127 (curl: 42 and 42);
  over plain HTTP, 67 ms of CPU in the place of 77 (curl: 18).
- **Vx 1079a6d:** a thread of the threads runtime whose task ended spins only when a CPU is free
  (#5057). On the shared runtime, an idle worker polls the sockets of its tasks (#5055), and a
  task writes a file, and reads what the page cache holds, on its own worker (#5086). 1000
  requests, 50 at a time: 109 ms of CPU in the place of 114 over HTTP/1.1, and 78 in the place
  of 82 over HTTP/2.
- **`-Z` runs on 4 threads:** the transfers of `--parallel` run as tasks on the shared runtime
  of Vx with 4 worker threads, where each worker had a thread of its own, and a wait for a
  socket parks its task. The switches between 50 threads took most of the CPU of a run.
  1000 requests, 50 at a time: 79 ms of CPU in the place of 109 over HTTP/1.1 (curl: 41), 44 in
  the place of 67 over plain HTTP (curl: 18), and 60 in the place of 78 over HTTP/2 (curl: 19).
  The wall time stays below curl's, or the same over HTTP/2: 25, 12 and 20 ms (curl: 41, 18,
  20). `VX_TASK_RUNTIME=threads` gives each worker its thread again.
- **`-Z` over HTTP/2 frees where it allocates:** a transfer frees the fields of its request
  before it waits, the head of a response takes its room once, and a field that HPACK does not
  keep goes into the block with no copy of its own. A block that another worker frees, and a
  vector that grows, wait for the lock of glibc's arena. 1000 requests, 50 at a time: 50 ms of
  CPU in the place of 59 (curl: 19), and 17 ms in the place of 20 (curl: 19).
- **`-Z` copies less:** a transfer took its connection from the pool and gave it back through
  five or more places of its stack, each a copy of 1.5 KB, and its handle of the pool and its
  lookups carried 1 KB each that they seldom use. These are in boxes now: at 50 transfers at a
  time, the stacks did not fit in the cache of a core. 1000 requests, 50 at a time: 36 ms of
  CPU in the place of 43 over plain HTTP, 72 in the place of 81 over HTTPS and 48 in the place
  of 52 over HTTP/2 (curl: 18, 42, 20).
- **Vx 41cb269 and a profile:** each worker of Vx's shared runtime has a queue of its own (Vx
  #5101), so a task that waited goes on where it was, and vxc optimizes with a profile of the
  program at work (Vx #4429). `make` builds with `pgo/securl.profdata`, which `make profile`
  makes again from the cases of `make bench`. 1000 requests, 50 at a time: 28 ms of CPU in the
  place of 36 over plain HTTP, 66 in the place of 72 over HTTPS and 34 in the place of 48 over
  HTTP/2 (curl: 18, 42, 19). The profile also takes 8% off 1000 requests in a row and 4% off
  brotli, but zstd takes 4% longer: its loop keeps a call that the profile sees as rare.
- **Vx 0f2d71c:** a `panic` is one call in its caller (Vx #3842), so LLVM inlines the small
  functions of `std` that check a range. With the profile, `-Z` takes as much CPU as before,
  since the profile had them inlined already; without it, 6 to 7% less. 1 request over HTTP
  takes 1.5 ms of CPU in the place of 1.8, but gzip takes 3% longer (215 ms; curl: 259).
- **OpenSSL 4.1.1:** it fixes two flaws that a QUIC server can reach in a client, as 3.5.10
  does: a use after free on a `CRYPTO` frame sent again, and stack data that was not set in the
  address of the peer. `make` builds OpenSSL again when the submodule moves to another version.
- **HTTP/3 takes large datagrams:** as curl's ngtcp2, securl tells the server that it takes
  datagrams of up to 65527 bytes, where OpenSSL said 1200 (#40). Where the path lets them
  through, as on loopback, the server sends fewer and larger packets. A download of 100 MB
  takes 197 ms in the place of 261 (curl: 196). OpenSSL 4.1 has the setting; 3.5 does not.
- **`-Z` without `-s`:** a transfer gives its start and its counts to the meter at most each
  100 ms, where it took the lock of the screen about ten times. 1000 requests, 50 at a time:
  33 ms in the place of 329 over HTTP/2, 46 in the place of 332 over HTTP/1.1 (curl: 21, 42).
- **HTTPS reads ahead:** OpenSSL takes up to 64 KB of records in a read, where it read the
  header of each record and then its body: 100 MB takes 3,300 reads in the place of 13,800
  (curl: 2,600).
- **A read waits with `poll`,** where it waited through a thread of the runtime of Vx, two
  switches of thread each. 100 MB over HTTPS: 56 ms in the place of 62 (curl: 55).
- **HTTP/2 uploads:** each DATA frame fills one TLS record, where a frame of 16 KB took two,
  and a piece of the file is not copied after its read. 100 MB: 77 ms in the place of 99
  (curl: 88).
- **A request goes again up to 5 times,** as in libcurl, when its connection died in the pool
  or the server refused its stream, not once.
- **`-Z` reuses its threads:** at most `--parallel-max` workers run the transfers, one after
  another, where each transfer had a thread of its own, which costs more to start than a small
  transfer takes. 1000 requests, 50 at a time: 91 ms in the place of 106 over HTTP/1.1 and 64
  in the place of 72 over HTTP/2, in half the memory.
- **Faster decoders:** zstd reads its bits from one 8-byte window, keeps its tables in
  registers, decodes most sequences with no call, runs the sequences of a block in one step,
  and takes each Huffman literal from one entry of a table; brotli decodes each command in one
  straight path, with a 64-bit window and flat tables; gzip copies a match in one step. 100 MB
  of text: zstd 121 ms in the place of 236, brotli 180 in the place of 319, gzip 215 in the
  place of 296 (curl: 93, 156, 257).
- **HTTPS starts sooner:** as in curl, the client hello goes before the certificate
  authorities load, and `localhost` connects with no task of its own. OpenSSL loads its
  algorithms while securl reads the command line, as curl's global init does, makes the
  context of QUIC only for HTTP/3, and does not clean up at exit. The preface of HTTP/2 goes
  with the first request in one record. One request: 4.4 ms in the place of 5.3 (curl: 4.1).
- **`-Z` wakes fewer threads:** `run_jobs` makes the mailboxes of the workers, which were all
  in one bucket of the waits of Vx, so each job woke every worker, and a worker keeps its idle
  connection for its next transfer with no lock. 1000 requests, 50 at a time, HTTP/1.1: 37 ms
  in the place of 91 (curl: 42).
- **HTTP/3 polls its socket,** as TCP does, where a thread of the runtime watched it, and a
  pooled connection handles the events of QUIC only when a datagram came or 10 ms went by.
  With less work for each request (no copy of the TLS session of a reused connection, nor of
  the rest of the buffer of HTTP/3): 1000 requests over HTTP/3 take 87 ms in the place of 102
  (curl: 77).
- **Fixed:** over HTTP/3, `--cert-status` and a `--crlfile` that did not load checked nothing:
  the transfer went on, where TCP and curl fail with 91 and 82. Now QUIC runs the same checks.
- **Fixed:** `-Z` over HTTP/2 opened up to 100 streams on a new connection before the
  SETTINGS of the server came, and each stream that the server refused above its limit was a
  try of the transfer, as was a request that waited for a stream when the server sent GOAWAY.
  Against nginx with 8 streams and 50 requests on a connection, 12% to 38% of the runs of 300
  transfers failed with "tried 5 times" (curl: none). Now a new connection opens one stream
  until the SETTINGS, and a request that was not sent goes again with no try counted.
- **Fixed:** a reused HTTP/2 connection waited 20 ms before each request (#29); `-Z` kept only
  5 connections for the next transfers, as an easy handle does, where libcurl's multi handle
  keeps twice as many as run (#30); an upload over HTTP/3 could stop for seconds, or for good
  (#35).
- **Fixed:** as in curl, `%{url_effective}` keeps the fragment of the URL, and
  `%{filename_effective}` names the output file also when the transfer failed before it.

## 0.7.0 (2026-12-05)

HTTP/3, happy eyeballs, transfers in parallel, DNS over HTTPS, Alt-Svc, and many more of
curl's options, messages and lines of `-v`.

- **`--ip-tos` and `--vlan-priority`:** the type of service and the priority of the packets,
  with curl's names and warnings. Over TCP they are set after the connect, so the handshake
  goes without them (Vx #4634).
- **`--parallel`:** the transfers run at the same time, at most `--parallel-max` of them and
  `--parallel-max-host` to one host, with curl's meter and exit code. `--fail-early` stops the
  others, each with curl's error 42.
- **HTTP/3:** `--http3-only` sends HTTPS requests over QUIC, and `--http3` falls back to TCP
  when QUIC gets no answer within 100 ms, as in curl. An `h3` entry of Alt-Svc moves a transfer
  to HTTP/3. QUIC comes from OpenSSL 3.5; HTTP/3 and QPACK (with no dynamic table) are in Vx.
  libFuzzer on the QPACK and HTTP/3 frame parsers too.
- **Happy eyeballs:** a connect tries IPv6 and IPv4 addresses by turns, IPv6 first, and starts
  the next address after `--happy-eyeballs-timeout-ms` (200 ms) while the one before it still
  waits, as in curl. The first that connects wins. `--resolve` takes an IPv6 address without
  brackets first in its list too.
- **Alt-Svc:** `--alt-svc` reads and writes curl's cache file, and an `Alt-Svc` header of an
  HTTPS response moves later requests to another host, port or HTTP version, as in curl.
  libFuzzer on the header and file parser too.
- **DNS over HTTPS:** `--doh-url`, `--doh-insecure` and `--doh-cert-status`, as in curl, for the
  server, the proxies and the target of a SOCKS proxy. libFuzzer on the DNS answer parser too.
- **Conditional requests:** `-z` with a date, `--etag-save` and `--etag-compare`, as in curl. A
  304 never makes an output file.
- **`.netrc`:** `-n`, `--netrc-optional` and `--netrc-file`, with the entry for each host bound
  to that host. libFuzzer on the netrc parser too.
- **Variables:** `--variable` and `--expand-OPTION`, with curl's functions.
- **Requests:** `--follow`, `--post301`, `--post302`, `--post303`, `--request-target`,
  `--url-query`, `--fail-early`, `--disallow-username-in-url` and `--oauth2-bearer`.
- **Protocol:** `--proxy-header`, `--proxy1.0`, `--http0.9`, `--ignore-content-length`,
  `--proto-default`, and the wait for `100 Continue` with `--expect100-timeout`.
- **More options:** `-4`, `-6`, `-H @FILE`, `-D %`, `--out-null`, `--skip-existing`,
  `--clobber`, `--rate`, `--trace-config`, and `%{url}` in `-w`.
- **Forms:** `name=@a,b` sends several files in one field, as multipart/mixed, and
  `encoder=` sends a field as binary, 8bit, 7bit, base64 or quoted-printable.
- **`--libcurl`:** writes the C source that curl writes, line for line.
- **TLS versions:** `--tlsv1.0` to `--tlsv1.3`, `--tls-max` and `--proxy-tlsv1`.
- **`-#`:** curl's progress bar. A Content-Length of 2^63 - 1 is no longer refused.
- **`--preproxy`:** a SOCKS proxy before the HTTP proxy, as in curl.
- **Files:** `-R`, `--create-dirs`, and `-z` with a file. These need Vx after v0.0.6.
- **Local end:** `--interface`, `--local-port`, `%{local_ip}` and `%{local_port}`, with Vx's new
  `std::net`. `%{remote_ip}` is now the address of the peer, not its name.
- **PROXY protocol:** `--haproxy-protocol` and `--haproxy-clientip`, after any proxy and before
  TLS.
- **HTTP/2 connection reuse:** the next request to the same place opens the next stream of
  the open connection, as in curl. A refused stream goes again on a new connection.
- **`-v`:** curl's line `Established connection to H (IP port P) from IP port P` once the
  connection, any proxy and TLS are ready, in place of `Connected to H port P`.
- **Progress meter:** curl's meter on standard error, with its head, columns and speeds. As
  in curl, `-s`, `--no-progress-meter` and output to a terminal hide it; a terminal hides `-#`
  too. It draws each second while no bytes come, and curl's lines at the end of each request.
- **Output to a terminal:** as in curl, binary bytes fail with its warning and exit 23 unless
  `-o -`, and `-i` writes bold header names and a Location as a link (`--styled-output`).
  Elsewhere, `-v` writes curl's `{ [N bytes data]` and `} [N bytes data]` lines.
- **`%{size_download}`:** the body of the last request only, as in curl, not the sum over the
  redirects.
- **`-v` as in curl:** a line for each message of a TLS handshake, the trust anchors, the
  cipher, the certificate and its check, the name lookup and each address tried, the
  `[HTTP/2]` lines of a stream, the CONNECT of a tunnel, `Request completely sent off`, and on
  a failure its message and `closing connection`. The first write of a request holds the start
  of its body, as in libcurl.
- **Certificate names:** as in curl, the name must be in the subjectAltName, not only in the
  subject, and a wildcard must be a whole label. A wrong name fails after the handshake, with
  curl's message.
- **`%{time_namelookup}`:** now holds the name lookup, which securl makes before the connect.
- **Certificate authorities:** as in curl, the system's bundle unless `--cacert`, and its
  folder `/etc/ssl/certs` unless `--capath`, even when the other option is given. With
  neither option and no `-k`, `CURL_CA_BUNDLE`, `SSL_CERT_DIR` and `SSL_CERT_FILE` name them.
  A file that does not load gives curl's message.
- **Reads:** up to 102400 bytes at a time, as curl's tool, so `-v` notes body pieces of the
  same sizes.
- **curl's security advisories:** [docs/advisories.md](docs/advisories.md) sorts all 239 by
  bug class, and gives for each one in securl's features what rules it out or the check that
  shows securl behaves as fixed curl. Four were bugs in securl too, now fixed: a CR or LF in a
  URL went into the request (CVE-2014-8150), `0177.0.0.1` and `127.1` were host names for the
  certificate check (CVE-2014-0139), a connection was reused for another range of TLS versions
  (CVE-2022-27782), and 1xx responses for ever had no limit (CVE-2023-38039).
- **URLs as in curl:** a percent-encoded host name is decoded, an IPv4 address in another form
  is written as `127.0.0.1`, and `%{url_effective}` never shows the user name and password.
- **A trailing dot:** `https://localhost./` passes the certificate check for `localhost`, as in
  curl.
- **Cookies:** a cookie that the jar refuses does not count in the 50 of one response.
- **`-v`:** curl's line `connect to A port P from B port Q failed: E` for each address that does
  not connect, with Vx's new `TcpStream::try_connect`, and curl's lines for the bind of
  `--interface` and `--local-port`, credentials, cookies, SOCKS, the DNS cache, the decoders,
  and an error before a request, each where curl writes it.
- **Errors as in curl:** a bad chunk size gives curl's message, a chunked body cut short gives
  `transfer closed with outstanding read data remaining`, and `-J` with a file that is there
  gives `client returned ERROR on write of N bytes`. A long message is cut to the terminal.
- **TLS sessions:** as curl's tool, which shares them between its transfers, a later connection
  to the same server resumes the TLS session of an earlier one, and `-v` says so. securl sets
  libcurl's OpenSSL options, so a TLS 1.2 session resumes by its ID, with no ticket.
- **HTTP/2 as curl with nghttp2:** a stream that the server resets gives curl's message and
  leaves the connection open, a WINDOW_UPDATE that breaks the rules gives nghttp2's messages, a
  header block takes at most 8 CONTINUATION frames, and an upload stops when an error response
  comes first. `-v` shows the trailers, a GOAWAY, and DATA after the head of a HEAD.
- **IPv6 zones:** a URL such as `http://[fe80::1%25eth0]/` connects through the interface of
  its zone, a link-local address with no zone through the first interface with one, and a
  connection is reused only for the same zone, as in curl 8.23.
- **`--interface` with an interface:** `if!NAME`, `ifhost!NAME!HOST` and a plain interface
  name bind the socket to the interface, as in curl, with Vx's new
  `TcpStream::try_connect_on`. Where the system does not allow that, securl binds an address of
  the interface, as curl does.
- **Cookie jars:** loading a jar of 10,000 cookies takes a tenth of a second, not four seconds.
  As in curl, a cookie file gives at most 50 cookies of `Set-Cookie:` lines and then no more,
  and the domain of such a line also matches its subdomains when it is an address.
- **zstd and brotli errors:** as in curl, an error in the data has no message of its own, and
  then the line of the decoder that did not end gives it.
- **Connections as in curl:** a 416 to `-C` and a gzip body cut short leave the connection
  open, and a connection that died in the pool closes with no line, as curl's check does.
- **HSTS without `--hsts`:** as in curl, which shares one HSTS cache between all the transfers
  of a run, a Strict-Transport-Security header over HTTPS holds for the rest of the run, also
  without `--hsts`.
- **`--no-clobber`:** a file that is there stays, and the output goes to the first free
  numbered name, such as `a-1.txt` or `a.1`, as in curl. `-J` writes over a file only with
  `--clobber`.
- **Build:** Vx at commit 6c2d5b1, built by `tools/build-vx.sh`, as no Vx release has its new
  `std::fs` and `std::net` yet. CI builds it once for each commit and keeps it in its cache.
- **`--speed-limit` and `--speed-time`:** a transfer slower than the limit for the whole time
  stops, with curl's message and exit 28.
- **`--proto` and `--proto-redir`:** limit the protocols of the URLs and of the redirects, with
  curl's messages. A redirect to a scheme that securl does not have now fails as in curl:
  "The redirect target URL could not be parsed".
- **`--crlf`, `--socks5-basic` and `--trace-ids`:** as in curl. `--crlf` sends each LF of a
  body as CRLF, in chunks; `--trace-ids` and `--trace-config ids` put the ids of the transfer
  and the connection on each line of `-v`.
- **TLS lists:** `--ciphers`, `--tls13-ciphers`, `--curves` and `--sigalgs` go to OpenSSL as in
  curl, with its lines of `-v` and its errors, and a connection or a TLS session is reused only
  with the same lists.
- **`--no-alpn` and `--no-sessionid`:** no ALPN, and so no HTTP/2 over TLS, and no reuse of
  TLS sessions, as in curl. `--ssl-sessions` fails as in curl 8.23, which has no session export.
- **HTTP/1.0 in `-v`:** curl's `HTTP 1.0, assume close after body` before the status line, and
  `HTTP/1.0 connection set to keep alive` before that header.
- **`--aws-sigv4`:** AWS Signature Version 4, with curl's canonical request, so the headers
  match curl's byte for byte. The secret key of `-u` goes only into the signing key.
- **The path of a request:** as libcurl sends it to a server, with each byte from 127 up as
  `%XX` and each `%xx` in upper case, also for Digest, AWS signatures and cookies. The query,
  and the URL to an HTTP proxy, go as given.
- **Revocation and pinning:** `--crlfile`, `--cert-status` (OCSP stapling) and
  `--pinnedpubkey`, with curl's checks, messages, exit codes and lines of `-v`.
- **HTTPS proxies:** `--proxy-cert`, `--proxy-cert-type`, `--proxy-key`, `--proxy-key-type`,
  `--proxy-pass`, `--proxy-ciphers`, `--proxy-tls13-ciphers`, `--proxy-crlfile` and
  `--proxy-pinnedpubkey`. As in curl, `--crlfile` counts for the proxy too. A session made with
  `--ciphers` and the like is resumed again, and `-v` shows the trust anchors inside a tunnel
  where curl does.
- **Fixed:** a crash, a double free, when the TLS sessions of two servers were resumed in
  turn, such as `https://a/ https://b/ https://a/`. Vx frees a value twice when a loop moves a
  field of it in one turn and all of it in another. Vx 748e3c9 fixes that (#4470).
- **Fixed:** the client certificate of `--cert` went to every server of a transfer. As in
  curl, it now goes only to the first origin, and a redirect to another one shows none, even
  with `--location-trusted`.
- **Fixed:** an upload to a server that answers before it reads the body, and then closes the
  connection, failed with exit 55 (`Send failure: Connection reset by peer`) once the body
  was more than the socket buffers hold. As curl, securl reads the answer: one of 300 or
  more stops the body, with curl's lines of `-v`.
- **`--trace` and `--trace-ascii`:** curl's dump of each part of the transfers, to a file,
  `-` or `%`. `--trace-time` puts the local time before each line. As in curl, `-vv` adds the
  ids and the times, `-vvv` the dump, the first `-v` of a word turns the ids and the times off,
  and `-v` and `--trace` override each other with a warning.
- **Fixed:** `-v` showed the trailers of a chunked HTTP/1 body. As in libcurl, only those of
  HTTP/2 show.
- **Trace parts:** `--trace-config NAME`, `-vv`, `-vvv` and `-vvvv` turn on curl's trace lines
  of the connection setup, TCP and Unix sockets, TLS, HTTP/2 frames, proxies, SOCKS and the
  reads and writes of the bodies, as `* [SSL] ossl_connect, step2`, in curl's words.
- **Missing files:** a file of `--cacert`, `--proxy-cacert`, `--netrc-file`, `--crlfile` or
  `--proxy-crlfile` that does not exist, or an empty name, now fails where the command line
  or a config file names it, as in curl, and without its own line after `-s`.
- **Option messages:** `--no-` before an option that is not on or off fails with curl's
  message, and the message of an error is cut at 255 bytes, as libcurl's buffer holds it.
- **Partial chains:** as in curl, a certificate of `--cacert` that is not self-signed is a trust
  anchor too, unless `--crlfile` is given.
- **`-v`:** no TLS alert of securl's own when a connection in the pool turns out to be closed.
  securl polls its socket, as libcurl does, instead of reading from it.
- **Dot segments:** `.` and `..` go as libcurl's `dedotdotify` takes them, also written as
  `%2e`, so `/a/../b/%2e%2e/c` is `/c`, as in curl.
- **A request again:** curl's `-v` line `Issue another request to this URL` when a request goes
  again for credentials or after a 417.
- **`-F` with `(` and `)`:** nested multipart parts with their own type and headers, as in curl.
  As curl's warnings, those of `-F` keep quiet with `-s`.
- **Proxy auth:** Digest and `--proxy-anyauth` for CONNECT, with a new connection when the
  proxy closes it after a 407.
- **As libcurl:** URL host and port checks, one to three slashes after the scheme, the
  encoding of a redirect, chunked uploads from standard input, and no credentials in
  `%{redirect_url}` or `--referer ';auto'`.

## 0.1.0 (2026-11-27)

The first release: the curl tool, rewritten in Vx, for HTTP/1.1, HTTP/2 and HTTPS.

- **Features:** 19 of the top 20 options of the 2025 curl survey, HTTP/2, HTTPS with client
  certificates, proxies, cookies, HSTS, Basic and Digest, compression, connection reuse,
  globbing and `-w` timers. [docs/options.md](docs/options.md) lists every option.
- **Checks:** no trusted code outside `src/sys` (135 items, 129 of them OpenSSL), capabilities
  for the network, files and terminal, and credentials bound to where they may go.
- **Tests:** 599 of 762 of curl's HTTP tests (539 of 569 supported), 290 local checks, 32
  HTTP/2 checks, 13 unit tests, and libFuzzer on 9 parsers.
- **Build:** Vx v0.0.6, which carries LLVM 22, and OpenSSL 3.5 as a submodule. Only Linux on
  x86-64 is tested.
- **Not done:** HTTP/2 reuse, h2c, HTTP/3, `--netrc`, `--variable`, the progress meter, and
  PKCS#12 certificates. The failing supported tests are in `tests/supported-known-failures.txt`.
