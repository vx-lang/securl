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
passes them too, and a curl built with ngtcp2 passes `tests/h3/run.sh`.

## Task blocks

Until Vx #4633 is fixed, vxc can give a task a heap block that is too small for its values.
`make task-blocks` compiles securl to LLVM IR and checks each block against the layout of the
machine. It takes as long as a build. Run it after a change to the values that a `spawn` takes.

## Fuzzing

`make fuzz FUZZ_TIME=60` runs libFuzzer on 16 parsers. vxc has no fuzzer option, so
`tools/build-fuzzers.sh` goes through LLVM: vxc emits MLIR, `mlir-translate` makes LLVM IR, and
clang adds libFuzzer. A Vx panic shows as a crash, and its input stays in `build/fuzz`.

The last long run, on 2026-12-01 at 1287f9f, ran the 12 targets at once for 2 minutes each:
35.8 million inputs, and no crash, hang or memory error. The date parser is cheap, so it got
two thirds of them.

| Parser | Inputs | Parser | Inputs |
|---|---|---|---|
| date | 24,489,829 | digest | 954,573 |
| url | 2,672,264 | cookie | 935,210 |
| glob | 1,873,844 | variables | 559,517 |
| head | 1,250,748 | hsts | 465,872 |
| netrc | 1,193,278 | form | 185,913 |
| hpack | 1,120,441 | decode | 116,716 |

## CI

`.github/workflows/build.yml` builds securl, runs the audit and the unit, TLS, HTTP/2, HTTP/3
and fuzz tests, and the supported curl tests. A failure not in the known list fails the run.
