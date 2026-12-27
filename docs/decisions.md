# Decisions

The choices that shaped securl, why they were made, and what they cost.

## curl's interface, not a new one

securl takes curl's options and gives curl's messages and exit codes, so scripts work unchanged.
curl's own test suite is the measure: securl passes all 769 of its HTTP tests. The cost is that
securl copies curl's quirks too, and an option that securl lacks fails with exit code 2.

securl is the command-line tool only. It has no library API as libcurl does.

## Vx, with trusted code in two directories

Vx gives memory safety without a garbage collector, compiles through LLVM, and has capability
types. Code that may call C or use raw pointers is "trusted", and securl keeps it in `src/sys`,
except the two items that read the error number of the system, which are in `src/os`.
`make audit` lists it all. Vx is young: securl builds with a Vx commit newer than the last
release, and [Vx issues](vx-issues.md) lists the compiler bugs found on the way.

## OpenSSL for TLS and QUIC

TLS is the one part securl does not rewrite: a TLS library is large, and needs years of review.
curl builds with OpenSSL too, and OpenSSL has a QUIC client, so one C library gives both.

curl uses ngtcp2 and nghttp3 for HTTP/3. securl keeps HTTP/3 and QPACK in Vx on top of
OpenSSL's QUIC, so it has one C library, not three
([#40](https://github.com/vx-lang/securl/issues/40)).

## A patch to OpenSSL's QUIC

OpenSSL 4.1's QUIC sends each packet at 1200 bytes
([openssl/openssl#33398](https://github.com/openssl/openssl/issues/33398)), so an upload of 100
MB over HTTP/3 took 1.12 times curl's time: curl's ngtcp2 probes the path and then sends 1452.
securl builds OpenSSL with a patch that adds the same probing (path MTU discovery, RFC 8899),
written so that OpenSSL can take it as it is. The patch is in
[third_party/openssl-patches](https://github.com/vx-lang/securl/tree/main/third_party/openssl-patches),
and goes away when an OpenSSL release has the change. Until then, securl trusts 740 lines of C
(with comments) that OpenSSL has not reviewed. The patch has 450 lines of tests too.

## OpenSSL 4.1, not 3.5

OpenSSL 3.5 has long-term support until 2030, but it tells a QUIC server that the client takes
datagrams of 1200 bytes at most. OpenSSL 4.1 lets securl say 65527, as ngtcp2 does, and HTTP/3
downloads then take curl's time. securl moved to 4.1 on 2026-12-14 rather than carry a patch to
3.5.

## QPACK with no dynamic table

securl tells the server that its QPACK table holds 0 bytes and that no stream may wait on it,
which HTTP/3 allows. So no header that a server sends can make securl keep state for later
headers.

## One type for the reuse key, one for credentials

Of the 69 advisories that curl had published in 2026 by late November, 16 were a connection
reused although a setting that matters for security differed, and 15 were credentials or
cookies sent to the wrong host ([#6](https://github.com/vx-lang/securl/issues/6)). securl
puts every setting that matters for reuse in one `ConnKey`, and a connection is reused only
when the whole key is equal. A password lives in a `Credential` bound to the place it may go,
and only checked functions write it into a request.

## `-Z` on 4 threads

`--parallel` runs its transfers as tasks on 4 threads of Vx's shared runtime. 1000 requests,
50 at a time, take half to 0.6 of curl's time, for 1.6 to 1.7 times its CPU.
`VX_TASK_WORKERS=1` runs them on one thread, with about curl's CPU and time.

## A profile in the repository

`make` optimizes with the counts in `pgo/securl.profdata`, which `make profile` makes from a run
of the benchmark. It is made again when vxc warns that many functions changed after it.
