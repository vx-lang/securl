# Build securl.
#
#   make            build build/securl
#   make audit      list each use of trusted code (unsafe, extern) in the program
#   make task-blocks  check the heap block of each task against Vx #4633 (as long as a build)
#   make unit       run the unit tests in tests/unit
#   make test       run curl's own test suite against build/securl (see docs/testing.md)
#   make test-supported   only the curl tests that use options securl has
#   make test-tls   the HTTPS tests against local servers (needs python3)
#   make test-h2    the HTTP/2 tests against a local server (needs python3 and the h2 package)
#   make test-h3    the HTTP/3 tests against a local server (needs python3 and aioquic)
#   make fuzz       run the libFuzzer targets of tests/fuzz (needs clang with libFuzzer)
#   make docs       write docs/options.md and man/securl.1 from man/options.txt
#   make install    install securl, the Vx library it loads, and its man page under PREFIX
#   make bench      time securl against curl (CURL=a release build of curl; needs nginx)
#   make profile    a new pgo/securl.profdata from the cases of `make bench` (needs nginx)
#
# securl builds with Vx at commit 0f2d71c, which tools/build-vx.sh builds (README.md). The
# defaults below find a Vx that Vx's installer put in ~/.vx. Put the settings of your machine in
# config.mk, which git ignores. For example:
#
#   VXC       = /home/me/vx/bin/vxc
#   VX_LIBDIR = /home/me/vx/lib
#   LLVM_BIN  = /opt/homebrew/opt/llvm@22/bin

-include config.mk

VXC       ?= vxc
# vxc's default is -O0.
VXFLAGS   ?= -O2
# The folder that holds libvx_std_core, the runtime of Vx programs.
VX_LIBDIR ?= $(HOME)/.vx/current/lib
# vxc runs the LLVM tools, such as mlir-translate, from PATH.
LLVM_BIN  ?= /usr/lib/llvm-22/bin
CURL_SRC  ?= $(HOME)/curl-src
JOBS      ?= 4
# The profile of securl at work, which tells LLVM the hot paths (`make profile`). A profile of
# older code still works: vxc names the functions that changed since, which get no counts.
# PROFILE= builds with no profile.
PROFILE   ?= pgo/securl.profdata
# The runtime of LLVM that writes the profile, for `make profile`.
PROFILE_RT ?= $(LLVM_BIN)/../lib/clang/22/lib/linux/libclang_rt.profile-x86_64.a

# TLS comes from OpenSSL. By default the Makefile builds the OpenSSL of the submodule
# third_party/openssl as static libraries. Set SYSTEM_OPENSSL = 1 in config.mk to link the
# OpenSSL of the system instead.
OPENSSL_SRC   = third_party/openssl
OPENSSL_BUILD = build/openssl
OPENSSL_STAMP = $(OPENSSL_BUILD)/.built
ifeq ($(SYSTEM_OPENSSL),1)
  TLS_DEPS =
  TLS_LIBS = -lssl -lcrypto
else
  TLS_DEPS = $(OPENSSL_STAMP)
  TLS_LIBS = $(OPENSSL_BUILD)/libssl.a $(OPENSSL_BUILD)/libcrypto.a -ldl -lpthread
endif

# Only `sys` may hold trusted code. The compiler refuses any `unsafe`, `extern`, `mlir!`,
# `extern impl` or `unsafe impl` in the other packages: `securl` (the protocol code), `cli`
# (the tool) and `disk` (its files). src/main.vx, outside any package, only calls `cli`.
PKGS = --package sys=src/sys --package securl=src/securl --package disk=src/disk \
  --package cli=src/cli --no-trusted-code securl --no-trusted-code disk --no-trusted-code cli

SRCS = $(wildcard src/*.vx src/sys/*.vx src/securl/*.vx src/disk/*.vx src/cli/*.vx)
LIBS = -L $(VX_LIBDIR) -lvx_std_core -Wl,-rpath,$(VX_LIBDIR)

all: build/securl

build/securl: $(SRCS) $(TLS_DEPS) $(PROFILE)
	@mkdir -p build
	tools/check-no-pointers.sh
	tools/check-secrets.sh
	PATH="$(LLVM_BIN):$$PATH" $(VXC) $(VXFLAGS) $(if $(PROFILE),--profile-use=$(PROFILE)) \
	  $(PKGS) -c src/main.vx -o build/securl.o
	cc build/securl.o $(TLS_LIBS) $(LIBS) -o $@

# A build that counts where it goes runs each case of the bench once, and llvm-profdata merges
# the counts into pgo/securl.profdata.
profile: $(SRCS) $(TLS_DEPS)
	@mkdir -p build/pgo
	PATH="$(LLVM_BIN):$$PATH" $(VXC) $(VXFLAGS) --profile-generate $(PKGS) -c src/main.vx \
	  -o build/pgo/securl.o
	cc build/pgo/securl.o $(TLS_LIBS) $(LIBS) -Wl,-u,__llvm_profile_runtime $(PROFILE_RT) \
	  -o build/pgo/securl
	rm -f build/pgo/*.profraw
	SECURL=build/pgo/securl LLVM_PROFILE_FILE=$(CURDIR)/build/pgo/securl-%m.profraw \
	  python3 -I tests/bench/run.py --once
	$(LLVM_BIN)/llvm-profdata merge -o pgo/securl.profdata build/pgo/*.profraw

# The trusted code of the program, the check that the code with no trusted code makes no raw
# pointer (tools/check-no-pointers.sh), and the check that only auth.vx sends a password
# (tools/check-secrets.sh).
# The size of the heap block of each task, which Vx can make too small (Vx #4633).
task-blocks:
	VXC="$(VXC)" PKGS="$(PKGS)" LLVM_BIN="$(LLVM_BIN)" tools/check-task-blocks.sh

audit:
	tools/check-no-pointers.sh
	tools/check-secrets.sh
	tools/check-vx-leaks.sh
	PATH="$(LLVM_BIN):$$PATH" $(VXC) $(PKGS) --audit src/main.vx

unit: $(TLS_DEPS)
	VXC="$(VXC)" VX_LIBDIR="$(VX_LIBDIR)" LLVM_BIN="$(LLVM_BIN)" TLS_LIBS="$(TLS_LIBS)" \
	  ./tests/unit/run.sh

test: build/securl
	./tests/run-curl-tests.sh $(CURL_SRC) $(TESTS)

# Build the libFuzzer targets of tests/fuzz, and run each for FUZZ_TIME seconds.
FUZZ_TIME ?= 60
fuzz: $(TLS_DEPS)
	VXC="$(VXC)" VX_LIBDIR="$(VX_LIBDIR)" LLVM_BIN="$(LLVM_BIN)" TLS_LIBS="$(TLS_LIBS)" \
	  tools/build-fuzzers.sh
	tools/run-fuzzers.sh $(FUZZ_TIME)

# The TLS tests, against local servers with the test certificates in tests/tls/certs.
test-tls: build/securl
	./tests/tls/run.sh

# The HTTP/2 tests, against a server built on the h2 package (made in build/h2-venv).
test-h2: build/securl
	./tests/h2/run.sh

# The HTTP/3 tests, against a server built on aioquic (made in build/h3-venv).
test-h3: build/securl
	./tests/h3/run.sh

# securl against a reference curl (CURL=...) on the same transfers from a local nginx.
bench: build/securl
	python3 -I tests/bench/run.py

# The HTTP tests that use only options that securl has (tests/scan-supported-tests.py).
test-supported: build/securl
	./tests/run-curl-tests.sh $(CURL_SRC) $$(cat tests/supported-tests.txt)

# OpenSSL builds out of its source tree, with only what a TLS client needs, and again when the
# submodule moves to another version.
$(OPENSSL_STAMP): $(wildcard $(OPENSSL_SRC)/VERSION.dat)
	@test -f $(OPENSSL_SRC)/Configure || \
	  { echo "OpenSSL is missing. Run: git submodule update --init --depth 1"; exit 1; }
	@mkdir -p $(OPENSSL_BUILD)
	cd $(OPENSSL_BUILD) && perl $(CURDIR)/$(OPENSSL_SRC)/Configure \
	  no-shared no-tests no-docs no-apps no-module no-dso no-engine > configure.log
	$(MAKE) -C $(OPENSSL_BUILD) -j$(JOBS) build_libs > $(OPENSSL_BUILD)/build.log
	@touch $@

openssl: $(TLS_DEPS)

# The headers and static libraries of the OpenSSL build, installed under build/openssl-dev, for
# building curl's own test suite with a crypto library (docs/testing.md).
OPENSSL_DEV = build/openssl-dev
openssl-dev: $(OPENSSL_STAMP)
	$(MAKE) -C $(OPENSSL_BUILD) install_dev DESTDIR=$(CURDIR)/$(OPENSSL_DEV) > $(OPENSSL_BUILD)/install.log
	@echo "OpenSSL for cmake: -DOPENSSL_ROOT_DIR=$(CURDIR)/$(OPENSSL_DEV)/usr/local"

# The option list of the website and the man page, from man/options.txt, checked against
# src/securl/options.vx.
docs:
	python3 -I tools/gen-options.py

# securl, Vx's runtime library, which it loads, and the man page, under PREFIX. The installed
# binary looks for the library next to it, so the Vx build may go away. patchelf comes with the
# Vx build (tools/build-vx.sh).
PREFIX ?= /usr/local
BINDIR = $(DESTDIR)$(PREFIX)/bin
LIBDIR = $(DESTDIR)$(PREFIX)/lib/securl
MANDIR = $(DESTDIR)$(PREFIX)/share/man/man1
install: build/securl
	install -d $(BINDIR) $(LIBDIR) $(MANDIR)
	install -m 755 build/securl $(BINDIR)/securl
	install -m 644 $(VX_LIBDIR)/libvx_std_core.so $(LIBDIR)/libvx_std_core.so
	patchelf --set-rpath '$$ORIGIN/../lib/securl' $(BINDIR)/securl
	install -m 644 man/securl.1 $(MANDIR)/securl.1

uninstall:
	rm -f $(BINDIR)/securl $(LIBDIR)/libvx_std_core.so $(MANDIR)/securl.1
	-rmdir $(LIBDIR)

# `clean` keeps the OpenSSL build, which takes minutes. `distclean` removes it too.
clean:
	rm -rf build/securl build/securl.o build/unit build/pgo

distclean:
	rm -rf build

.PHONY: all audit task-blocks unit test test-supported test-tls test-h2 test-h3 fuzz bench profile clean distclean openssl openssl-dev docs install uninstall
