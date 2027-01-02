# Testing

## curl's test suite

runtests.pl needs curl's C build for its test servers. The build needs OpenSSL, so that the
Digest tests run:

```sh
make openssl-dev       # prints the -DOPENSSL_ROOT_DIR for cmake
git clone https://github.com/curl/curl ~/curl-src && git -C ~/curl-src checkout 2f5c657
cd ~/curl-src
cmake -B build -DCURL_ENABLE_SSL=ON -DCURL_USE_OPENSSL=ON -DOPENSSL_USE_STATIC_LIBS=ON \
  -DOPENSSL_ROOT_DIR=$HOME/securl/build/openssl-dev/usr/local \
  -DCURL_USE_LIBPSL=OFF -DUSE_LIBIDN2=OFF -DCURL_ZLIB=OFF -DCURL_BROTLI=OFF -DCURL_ZSTD=OFF \
  -DUSE_NGHTTP2=OFF -DCURL_USE_LIBSSH2=OFF -DCURL_DISABLE_LDAP=ON -DBUILD_TESTING=ON
cmake --build build -j8 && cmake --build build --target testdeps -j8
cd ~/securl
tools/build-test-tools.sh                  # stunnel and nghttpx, for the HTTPS and HTTP/2 tests
make test CURL_SRC=~/curl-src              # every HTTP test
make test-supported CURL_SRC=~/curl-src    # the tests that use only options securl has
```

The runs leave out the `libtest` and `unittest` tests, which never run securl.
`tests/supported-known-failures.txt` lists the supported tests that fail today. Test 1070
depends on timing, and passes in some runs.

## Local tests

`make test-tls`, `make test-h2` and `make test-h3` run securl against local servers.
`CURL=/path/to/curl tests/tls/run.sh` runs the same checks against another curl; curl 8.23
passes them too, and a curl built with ngtcp2 passes `tests/h3/run.sh`. `SECURL=path` runs
them against another build of securl, as `make ARCH=aarch64 test-tls` does for the build for
ARM64.

## Benchmarks

`CURL=/path/to/curl make bench` times securl and that curl on the same transfers from a local
nginx 1.25 or newer, as `tests/bench/run.py` says: one request, 100 MB over HTTP/1.1, 2 and 3
and with no TLS, uploads, gzip, brotli and zstd, and 1000 small requests in a row and 50 at a
time. `CASES=upload` runs the cases whose name has that text. It gives the median
of 5 runs of each. Use a release build of curl (a CMake build with no `CMAKE_BUILD_TYPE` has no
`-O`) and a machine with nothing else running.

`make` optimizes with the profile in `pgo/securl.profdata`. `make profile` makes it again: a
build that counts runs each case of the bench once. Make it again when vxc warns that many
functions changed after it; `make PROFILE=` builds without one.

Two runs against curl 8.23 built with `-O3` and OpenSSL 3.5.9, on 16 cores of x86-64: 0.7.0
(8fd4008, 2026-12-06, OpenSSL 3.5.9), and 27e0106 with OpenSSL 4.1.1 and its patch, Vx cdb3b83
and its profile (2026-12-30). Times are the median wall time:

| Case | 0.7.0 | now | curl | now / curl |
|---|---|---|---|---|
| 1 request, HTTP | 8.0 ms | 1.5 ms | 2.5 ms | 0.6 |
| 1 request, HTTPS | 5.9 ms | 4.2 ms | 4.1 ms | 1.0 |
| 100 MB, HTTP/1.1 | 499 ms | 62 ms | 59 ms | 1.1 |
| 100 MB, HTTP/2 | 974 ms | 67 ms | 66 ms | 1.0 |
| 100 MB, HTTP/3 | 884 ms | 196 ms | 199 ms | 1.0 |
| 100 MB of text, gzip | 3013 ms | 210 ms | 259 ms | 0.8 |
| 100 MB of text, brotli | 3616 ms | 185 ms | 161 ms | 1.1 |
| 100 MB of text, zstd | 2373 ms | 125 ms | 95 ms | 1.3 |
| 1000 requests, HTTP/1.1 | 140 ms | 48 ms | 59 ms | 0.8 |
| 1000 requests, HTTP/2 | 21003 ms | 53 ms | 65 ms | 0.8 |
| 1000 requests, HTTP/3 | 198 ms | 62 ms | 76 ms | 0.8 |
| 1000 requests, 50 at a time, HTTP with no TLS | -- | 8.4 ms | 17 ms | 0.5 |
| 1000 requests, 50 at a time, HTTP/1.1 | 353 ms | 24 ms | 42 ms | 0.6 |
| 1000 requests, 50 at a time, HTTP/2 | 422 ms | 13 ms | 20 ms | 0.7 |

Since 2027-01-01, a zstd body of 1 MiB or more decodes in two tasks. Since 2027-01-02, the
second task also decodes the Huffman-coded literals: the zstd case takes 65 ms, against 96 for
curl, with 122 ms of CPU.

With 50 at a time, securl takes 1.5 to 1.9 times curl's CPU: 27, 65 and 36 ms over plain
HTTP, HTTP/1.1 and HTTP/2, the median of 11 runs (curl: 18, 42 and 19). That is the price of
its 4 workers, which bring its time to 0.4 to 0.6 of curl's. On one worker
(`VX_TASK_WORKERS=1`), securl takes about curl's time, and 20, 48 and 27 ms of CPU (curl: 19,
44 and 21).

An upload of 100 MB takes 0.9 (HTTP/2) to 1.0 (HTTP/3) times curl's time, in 15 MB of memory, as
curl's (#36). OpenSSL 4.1's QUIC sends datagrams of 1200 bytes
([openssl/openssl#33398](https://github.com/openssl/openssl/issues/33398)), which made the upload
over HTTP/3 take 1.12 times curl's time. With the patch of `third_party/openssl-patches`, OpenSSL
probes the path, as curl's ngtcp2 does, and sends 1450 bytes on loopback: 76,876 datagrams for the
upload in the place of 92,824. In `make bench` at 300086b (2026-12-27), the upload took 297 ms
(curl: 306). Run in turn with curl, 15 times each on a busy machine, it took 416 ms (curl: 420;
securl with no patch: 503).

## Task blocks

Until Vx #4633 is fixed, vxc can give a task a heap block that is too small for its values.
`make task-blocks` compiles securl to LLVM IR and checks each block against the layout of the
machine. It takes as long as a build. Run it after a change to the values that a `spawn` takes.

## Fuzzing

`make fuzz FUZZ_TIME=60` runs libFuzzer on 18 parsers. vxc has no fuzzer option, so
`tools/build-fuzzers.sh` goes through LLVM: vxc emits MLIR, `mlir-translate` makes LLVM IR, and
clang adds libFuzzer. A Vx panic shows as a crash, and its input stays in `build/fuzz`.

The last long run, on 2026-12-18 for 1.0.0, ran the 18 targets at once for 2 minutes each:
58.9 million inputs, and no crash, hang or memory error. The date and DNS parsers are cheap, so
they got most of them.

| Parser | Inputs | Parser | Inputs |
|---|---|---|---|
| date | 26,668,626 | hsts | 958,544 |
| dns | 15,047,572 | form | 725,529 |
| url | 2,938,217 | hpack | 675,286 |
| altsvc | 2,519,860 | sigv4 | 653,180 |
| head | 2,440,478 | qpack | 605,837 |
| netrc | 1,494,447 | variables | 514,273 |
| glob | 1,224,728 | decode | 94,197 |
| digest | 1,114,852 | cookie | 79,472 |
| capsule | 1,050,753 | psl | 50,602 |

## CI

`.github/workflows/build.yml` builds securl, runs the audit and the unit, TLS, HTTP/2, HTTP/3
and fuzz tests, and the supported curl tests. A failure not in the known list fails the run.
`.github/workflows/cross.yml` builds securl for ARM64 and RISC-V and runs the unit, TLS, HTTP/2,
HTTP/3 and supported curl tests under qemu. Its job `native` then runs the same tests of each
build on a machine of its CPU, with no qemu: GitHub's ARM64 runner, and a RISC-V runner of the
[RISE project](https://riseproject.dev). `.github/workflows/macos.yml` builds securl on
macOS on Apple Silicon, runs the same tests, and makes the package `securl-macos-arm64`
([Install](install.md#macos)).
