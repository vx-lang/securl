#!/bin/sh
# The TLS and time-limit tests of securl: each case runs build/securl against the servers of
# servers.py and checks the exit code and the output. They need python3, and no network but
# 127.0.0.1.
#
#   tests/tls/run.sh
#   CURL=/usr/bin/curl tests/tls/run.sh     # the same checks against another curl
set -u
# The proxy checks set these themselves.
unset http_proxy HTTP_PROXY https_proxy HTTPS_PROXY all_proxy ALL_PROXY no_proxy NO_PROXY
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
curl=${CURL:-${SECURL:-$root/build/securl}}
certs=$here/certs
work=$root/build/tls-tests
# securl reads ~/.curlrc as curl does: a home of its own keeps the config file of the user
# out of the checks.
HOME=$work/home
export HOME
unset CURL_HOME XDG_CONFIG_HOME
mkdir -p "$work"
# The loopback interface and its number, and the errno of a bind to a network device that is
# not there: Linux and macOS differ.
loop_if=lo
no_device="19: No such device"
if [ "$(uname -s)" = Darwin ]; then
  loop_if=lo0
  no_device="6: No such device or address"
fi
loop_index=$(python3 -I -c 'import socket, sys; print(socket.if_nametoindex(sys.argv[1]))' "$loop_if")
: > "$work/proxy.log"
: > "$work/ports"

python3 -I "$here/servers.py" "$certs" "$work/ports" "$work/proxy.log" &
server=$!
trap 'kill $server 2>/dev/null' EXIT
tries=0
while [ ! -s "$work/ports" ] && [ $tries -lt 300 ]; do
  sleep 0.1
  tries=$((tries + 1))
done
read -r https http proxy mute socks mtls tlsproxy usock usocks usocks5 tls12 haproxy mtlsproxy \
  optmtls hole holes < "$work/ports"

fail=0
# check NAME EXPECTED_EXIT EXPECTED_STDOUT CURL_ARGUMENTS...
# It runs curl with the variables of `curl_env`, such as `https_proxy=...`, in its environment.
curl_env=
check() {
  name=$1
  want_exit=$2
  want_out=$3
  shift 3
  # shellcheck disable=SC2086
  out=$(env $curl_env timeout 20 "$curl" "$@" 2> "$work/stderr")
  got=$?
  if [ "$got" -ne "$want_exit" ] || [ "$out" != "$want_out" ]; then
    echo "FAIL $name: exit $got (want $want_exit), output '$out' (want '$want_out')"
    sed 's/^/     stderr: /' "$work/stderr"
    fail=1
  else
    echo "ok   $name"
  fi
}

# check_fails NAME CURL_ARGUMENTS...: curl fails with an error of its own: no crash and no
# timeout. For a failure where securl's code differs from curl's.
check_fails() {
  name=$1
  shift
  # shellcheck disable=SC2086
  env $curl_env timeout 20 "$curl" "$@" > /dev/null 2> "$work/stderr"
  got=$?
  if [ "$got" -eq 0 ] || [ "$got" -ge 124 ]; then
    echo "FAIL $name: exit $got (want a failure of curl's own)"
    sed 's/^/     stderr: /' "$work/stderr"
    fail=1
  else
    echo "ok   $name"
  fi
}

# stderr_has NAME TEXT: the standard error of the last check holds TEXT.
# stderr_lacks NAME TEXT: the standard error of the last check does not hold TEXT.
stderr_lacks() {
  if grep -qF "$2" "$work/stderr"; then
    echo "FAIL $1: '$2' in the standard error"
    fail=1
  else
    echo "ok   $1"
  fi
}

stderr_has() {
  if grep -qF "$2" "$work/stderr"; then
    echo "ok   $1"
  else
    echo "FAIL $1: no '$2' in the standard error:"
    sed 's/^/     /' "$work/stderr"
    fail=1
  fi
}

# stderr_order NAME TEXT...: the standard error of the last check has lines that hold these
# texts, in this order. file_order NAME FILE TEXT...: so has FILE.
stderr_order() {
  name=$1
  shift
  file_order "$name" "$work/stderr" "$@"
}

file_order() {
  name=$1
  file=$2
  shift 2
  at=0
  for text in "$@"; do
    found=$(T="$text" awk -v from="$at" 'NR > from && index($0, ENVIRON["T"]) { print NR; exit }' \
      "$file")
    if [ -z "$found" ]; then
      echo "FAIL $name: no '$text' after line $at of $file:"
      sed 's/^/     /' "$file"
      fail=1
      return
    fi
    at=$found
  done
  echo "ok   $name"
}

# file_match NAME FILE REGEX: a line of FILE matches the extended regular expression REGEX.
# file_lacks NAME FILE TEXT: no line of FILE holds TEXT, and FILE is there.
file_match() {
  if grep -qE "$3" "$2"; then
    echo "ok   $1"
  else
    echo "FAIL $1: no line of $2 matches '$3':"
    sed 's/^/     /' "$2"
    fail=1
  fi
}

file_lacks() {
  if [ ! -f "$2" ]; then
    echo "FAIL $1: no file $2"
    fail=1
  elif grep -qF "$3" "$2"; then
    echo "FAIL $1: '$3' in $2"
    fail=1
  else
    echo "ok   $1"
  fi
}

# sockopts NAME EXPECTED CURL_ARGUMENTS...: the TCP options that securl sets on its connection,
# as strace shows them, such as `TCP_NODELAY=1 SO_KEEPALIVE=1`. IP_RECVERR comes from the
# connect of the Vx runtime. Skipped when strace is not installed.
sockopts() {
  name=$1
  want=$2
  shift 2
  if ! command -v strace > /dev/null 2>&1; then
    echo "skip $name: no strace"
    return
  fi
  timeout 20 strace -f -qq -e trace=setsockopt -o "$work/strace" "$curl" "$@" \
    > /dev/null 2> "$work/stderr"
  got=$(sed -n 's/.*setsockopt([0-9]*, SOL_[A-Z0-9]*, \([A-Z0-9_]*\), \[\([0-9]*\)\].*/\1=\2/p' \
    "$work/strace" | grep -v IP_RECVERR | tr '\n' ' ' | sed 's/ $//')
  if [ "$got" != "$want" ]; then
    echo "FAIL $name: '$got' (want '$want')"
    fail=1
  else
    echo "ok   $name"
  fi
}

check "trusted CA" 0 "hello over tls" \
  -sS --cacert "$certs/ca.pem" "https://localhost:$https/"
check "unknown CA" 60 "" \
  -sS "https://localhost:$https/"
check "-k skips the check" 0 "hello over tls" \
  -sSk "https://localhost:$https/"
check "IP address in the certificate" 0 "hello over tls" \
  -sS --cacert "$certs/ca.pem" "https://127.0.0.1:$https/"
check "host name not in the certificate" 60 "" \
  -sS --cacert "$certs/ca.pem" --resolve "other.example:$https:127.0.0.1" \
  "https://other.example:$https/"
# 999.1.1.1 is no IPv4 address, so it is a host name, and the certificate does not name it.
# OpenSSL refuses it as an address, so a check of it as an address would check nothing.
check "a name that looks like an address" 60 "" \
  -sS --cacert "$certs/ca.pem" --resolve "999.1.1.1:$https:127.0.0.1" \
  "https://999.1.1.1:$https/"
# -g, or curl reads the brackets as a glob.
check "a bad IPv6 address" 3 "" \
  -sS -g --cacert "$certs/ca.pem" "https://[1:2:3]:$https/"
stderr_has "  with curl's message" "URL rejected: Bad IPv6 address"
check "an IPv6 zone is not part of the name" 3 "" \
  -sS -g --cacert "$certs/ca.pem" "https://[::1%25lo%zz]:$https/"
# curl checks that the file exists while it reads the command line.
check "missing --cacert file" 2 "" \
  -sS --cacert "$work/no-such-file.pem" "https://localhost:$https/"
stderr_has "  with curl's message" "provided to --cacert does not exist"
# As curl's `existingfile`: in the order of the command line, before the options after it, and
# with no line of its own after -s without -S.
check "  with -s before it" 2 "" -s --cacert "$work/no-such-file.pem" \
  "https://localhost:$https/"
stderr_lacks "  says only that the option is badly used" "does not exist"
check "  and the first missing file" 2 "" -sS --crlfile "$work/no-such-crl.pem" \
  --cacert "$work/no-such-file.pem" "https://localhost:$https/"
stderr_has "  is the one curl names" "curl: option --crlfile: is badly used here"
check "  before an unknown option" 2 "" -sS --cacert "$work/no-such-file.pem" --no-such-option \
  "https://localhost:$https/"
stderr_has "  with curl's message" "curl: option --cacert: is badly used here"
check "  and an empty name" 2 "" -sS --cacert= "https://localhost:$https/"
stderr_has "  with curl's message" "curl: The file '' provided to --cacert does not exist"
printf 'cacert = %s\n' "$work/no-such-file.pem" > "$work/cacert.cfg"
# Wide lines, so that curl does not cut the long path.
curl_env="COLUMNS=1000"
check "  in a config file" 2 "" -sS -K "$work/cacert.cfg" "https://localhost:$https/"
curl_env=
stderr_order "  with curl's lines" "curl: The file '$work/no-such-file.pem' provided to --cacert" \
  "curl: $work/cacert.cfg:1 config file option 'cacert' is badly used here" \
  "curl: option -K: is badly used here"
check "a --cacert file that holds no certificate" 77 "" \
  -sS --cacert "$here/run.sh" "https://localhost:$https/"
# As libcurl, a certificate of --cacert that is not self-signed is a trust anchor too, here the
# certificate of the server itself. Not with --crlfile, below.
check "--cacert with the certificate of the server" 0 "hello over tls" -sS \
  --cacert "$certs/server.pem" "https://localhost:$https/"
check "  and --proxy-cacert with that of the proxy" 0 "hello over tls" -sS -k \
  -x "https://localhost:$tlsproxy" --proxy-cacert "$certs/server.pem" "https://localhost:$https/"
# --no- reverses only the options of curl that are on or off.
check "--no- before an option with a value" 2 "" -sS --no-cacert x "https://localhost:$https/"
stderr_has "  with curl's message" \
  "curl: option --no-cacert: the given option cannot be reversed with a --no- prefix"
check "  and before --http1.1" 2 "" -sS --no-http1.1 "https://localhost:$https/"
stderr_has "  with curl's message" \
  "curl: option --no-http1.1: the given option cannot be reversed with a --no- prefix"
# libcurl keeps the message of an error in 256 bytes with the zero, so curl prints at most 255
# bytes of it, and -w %{errormsg} has as many.
long=$(printf '%060d' 0 | tr 0 a)
long="$long.$long.$long.$long.$long.invalid"
cut=$(printf 'Could not resolve host: %s' "$long" | head -c 255)
check "an error of more than 255 bytes" 6 "$cut" -sS -w '%{errormsg}' "http://$long/"
stderr_has "  is cut as curl cuts it" "curl: (6) $cut"
stderr_lacks "  and not longer" ".invalid"
check "1 MiB in chunks" 0 "200 1048576" \
  -sS --cacert "$certs/ca.pem" -o "$work/big" -w '%{http_code} %{size_download}' \
  "https://localhost:$https/big"
check "redirect from http to https" 0 "hello over tls" \
  -sSL --cacert "$certs/ca.pem" "http://localhost:$http/to-https"
# --proto and --proto-redir: the protocols that the URLs and the redirects may use, as in curl.
check "--proto refuses a protocol" 1 "" -sS --proto =https "http://127.0.0.1:$http/"
stderr_has "  with curl's message" 'curl: (1) Protocol "http" is disabled'
check "  and allows the others" 0 "hello over tls" -sS --proto -all,https \
  --cacert "$certs/ca.pem" "https://localhost:$https/"
check "  and holds for a redirect" 1 "" -sSL --proto =http "http://localhost:$http/to-https"
stderr_has "  with curl's message" 'curl: (1) Protocol "https" is disabled (in redirect)'
check "--proto-redir allows a redirect to https" 0 "hello over tls" -sSL --proto-redir =https \
  --cacert "$certs/ca.pem" "http://localhost:$http/to-https"
check "  and refuses one to http" 1 "" -sSL --proto-redir =https \
  "http://127.0.0.1:$http/to?http://127.0.0.1:$http/"
stderr_has "  with curl's message" 'curl: (1) Protocol "http" is disabled (in redirect)'
check "  and a protocol it does not know" 2 "" -sS --proto-redir +nope "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "curl: unrecognized protocol 'nope'"
stderr_has "  and its second line" "curl: option --proto-redir: is badly used here"
check "  and a list of none" 2 "" -sS --proto -all "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "curl: option --proto: is badly used here"
# shellcheck disable=SC2086
got=$(env $curl_env "$curl" -s --proto =https --proto-redir -all,+https --libcurl - -o /dev/null \
  "http://127.0.0.1:$http/" | grep -o 'PROTOCOLS_STR, "[a-z,]*"' | tr '\n' ' ')
if [ "$got" = 'PROTOCOLS_STR, "https" PROTOCOLS_STR, "https" ' ]; then
  echo "ok     and --libcurl"
else
  echo "FAIL   and --libcurl: '$got'"
  fail=1
fi
check "a redirect to a scheme that is not there" 1 "" -sSL "http://127.0.0.1:$http/to?foo://x/"
stderr_has "  with curl's message" \
  "curl: (1) The redirect target URL could not be parsed: Unsupported URL scheme"
check "https through a CONNECT proxy" 0 "hello over tls" \
  -sS --cacert "$certs/ca.pem" -x "127.0.0.1:$proxy" "https://localhost:$https/"
if grep -q "^CONNECT localhost:$https HTTP/1.1\$" "$work/proxy.log"; then
  echo "ok   the proxy got CONNECT localhost:$https"
else
  echo "FAIL the proxy log has no CONNECT line:"
  sed 's/^/     /' "$work/proxy.log"
  fail=1
fi

check "a chunk size of 2^63" 56 "" \
  -sS "http://127.0.0.1:$http/huge-chunk"
stderr_has "  with curl's message" "invalid chunk size: '8000000000000000'"
# A peer that never ends a line must not make securl read on: each line has a limit, 100 KiB
# for a status or header line and 4 KiB for a trailer, as in libcurl.
check "a status line with no end" 100 "" -sS "http://127.0.0.1:$http/endless-status"
stderr_has "  with curl's message" "A value or data field grew larger than allowed"
check "a header line with no end" 100 "" -sS "http://127.0.0.1:$http/endless-header"
stderr_has "  with curl's message" "A value or data field grew larger than allowed"
# curl reads the extension of a chunk-size line with no limit, so it waits until -m. securl
# stops at 100 KiB.
if [ -z "${CURL:-}" ]; then
  check "a chunk-size line with no end" 56 "" -sS "http://127.0.0.1:$http/endless-chunk-line"
else
  echo "skip a chunk-size line with no end: curl waits for -m there, and securl does not"
fi
check "a trailer with no end" 100 "" -sS "http://127.0.0.1:$http/endless-trailer"
stderr_has "  with curl's message" "Out of memory in chunked-encoding"
check "chunk data with no CRLF after it" 56 "hello" -sS "http://127.0.0.1:$http/chunk-junk"
stderr_has "  with curl's message" "Malformed encoding found in chunked-encoding"

# The bugs of curl's security advisories that securl had (docs/advisories.md).
# CVE-2023-38039: `100 Continue` heads for ever count in the limit of the heads of a request.
check "heads of 1xx responses for ever" 56 "" -sS -i -o /dev/null \
  "http://127.0.0.1:$http/endless-1xx"
stderr_has "  with curl's message" "Too large response headers: 307223 > 307200"
# CVE-2014-8150: a control byte or a space in a URL, which would go into the request.
crlf=$(printf '\r\nx')
crlf=${crlf%x}
check "CR and LF in the path of a URL" 3 "" -sS \
  "http://127.0.0.1:$http/a${crlf}X-Injected: yes"
stderr_has "  with curl's message" "URL rejected: Bad path"
check "CR and LF in the query of a URL" 3 "" -sS -x "http://127.0.0.1:$http" \
  "http://example.com/?a=1${crlf}X-Injected: yes"
stderr_has "  with curl's message" "URL rejected: Bad query"
check "a space in the user of a URL" 3 "" -sS "http://us er@127.0.0.1:$http/"
stderr_has "  with curl's message" "URL rejected: Bad user"
# CVE-2014-0139: an IPv4 address in another form is an address for the certificate check.
check "0177.0.0.1 is the address 127.0.0.1" 0 "hello over tls" -sS \
  --cacert "$certs/ca.pem" "https://0177.0.0.1:$https/"
check "127.1 is the address 127.0.0.1" 0 "http://127.0.0.1:$http/" -s -o /dev/null \
  -w '%{url_effective}' "http://127.1:$http/"
# As curl: a percent-encoded host name is decoded, and a trailing dot is no part of the name
# that the certificate must hold.
check "a percent-encoded host name" 0 "localhost:$http" -sS "http://loc%61lhost:$http/host"
check "a host name with a trailing dot" 0 "hello over tls" -sS --cacert "$certs/ca.pem" \
  --resolve "localhost.:$https:127.0.0.1" "https://localhost.:$https/"
# As curl: `-w @FILE` takes the format from a file, or from standard input for `-`, without
# its CR and LF bytes, and a file that does not open fails with exit code 26.
printf '%%{http_code}\r\n %%{url_effective}\n' > "$work/format"
check "-w @file" 0 "200 http://127.0.0.1:$http/" -s -o /dev/null -w "@$work/format" \
  "http://127.0.0.1:$http/"
check "-w @-" 0 "200 http://127.0.0.1:$http/" -s -o /dev/null -w @- \
  "http://127.0.0.1:$http/" < "$work/format"
check "-w @ with no file" 26 "" -sS -o /dev/null -w "@$work/no-such-format" \
  "http://127.0.0.1:$http/"
stderr_has "-w @ with no file" "Failed to open"
# CVE-2026-94266's fix: %{url_effective} never shows the user and password of the URL.
check "no login in %{url_effective}" 0 "http://127.0.0.1:$http/host" -s -o /dev/null \
  -w '%{url_effective}' "http://joe:secret@127.0.0.1:$http/host"
# As libcurl, a cookie that the jar refuses does not count in the 50 of one response.
check "refused cookies do not count in 50" 0 "auth= cookie=ok=1" -s -b "" -o /dev/null \
  "http://127.0.0.1:$http/cookies-50-bad" "http://127.0.0.1:$http/secrets"
# A body that ends when the connection closes is whole only when TLS ends it with its close
# message. A plain TCP close or a reset could cut it, so they fail, as in curl.
check "a body that TLS ends with close_notify" 0 "body until close" \
  -sS --cacert "$certs/ca.pem" "https://localhost:$https/close-notify"
check "a TLS body cut by a TCP close" 56 "body until close" \
  -sS --cacert "$certs/ca.pem" "https://localhost:$https/close-cut"
stderr_has "  with curl's message" "SSL routines::unexpected eof while reading"
# Whether the body shows depends on when the reset comes, before or after securl reads it. So
# only the error counts.
check "a TLS body cut by a reset" 56 "" \
  -sS --cacert "$certs/ca.pem" -o /dev/null "https://localhost:$https/close-reset"
stderr_has "  with curl's message" "Recv failure: Connection reset by peer"
check "-m stops a stalled body" 28 "" \
  -sS -m 1 -o "$work/stalled" "http://127.0.0.1:$http/stall"
stderr_has "  with curl's message" "with 10 out of 100 bytes received"
check "-m stops a stalled body over TLS" 28 "" \
  -sS -m 1 --cacert "$certs/ca.pem" -o "$work/stalled" "https://localhost:$https/stall"
stderr_has "  with curl's message" "with 10 out of 100 bytes received"
check "--connect-timeout stops a TLS handshake" 28 "" \
  -sS --connect-timeout 1 "https://127.0.0.1:$mute/"
stderr_has "  with curl's message" "Connection timed out after"
check "--connect-timeout leaves a slow body alone" 28 "" \
  -sS --connect-timeout 1 -m 2 -o "$work/stalled" "http://127.0.0.1:$http/stall"
stderr_has "  and -m ends it" "Operation timed out after"
# The head of the reply of a CONNECT proxy goes out with -i, as in curl.
# first_line NAME EXPECTED CURL_ARGUMENTS...: the first line of the output, without its CR.
first_line() {
  name=$1
  want=$2
  shift 2
  got=$(timeout 20 "$curl" "$@" 2> "$work/stderr" | head -n 1 | tr -d '\r')
  if [ "$got" = "$want" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name: '$got' (want '$want')"
    fail=1
  fi
}
first_line "-i shows the reply of the proxy" "HTTP/1.1 200 Connection established" \
  -si --cacert "$certs/ca.pem" -x "127.0.0.1:$proxy" "https://localhost:$https/"
first_line "  unless --suppress-connect-headers" "HTTP/1.1 200 OK" -si \
  --suppress-connect-headers --cacert "$certs/ca.pem" -x "127.0.0.1:$proxy" \
  "https://localhost:$https/"
check "a tunnel that the proxy refuses" 7 "" -sS -x "127.0.0.1:$proxy" "https://localhost:1/"
stderr_has "  with curl's message" "CONNECT tunnel failed, response 403"
first_line "  and -i shows the refusal" "HTTP/1.1 403 Forbidden" -si -x "127.0.0.1:$proxy" \
  "https://localhost:1/"
# A byte after the reply to CONNECT, in the same write, is the proxy's: TLS and HTTP wait for the
# client to speak first (#56). securl fails with 97, curl with 35 or 1.
check_fails "a byte after the reply to CONNECT, then TLS" -sS -x "127.0.0.1:$proxy" \
  "https://localhost:2/"
check_fails "  and then HTTP, with -p" -sS -p -x "127.0.0.1:$proxy" "http://localhost:2/"
# -6 and an IPv4 address, of the server or of the proxy: nothing to connect to (#71).
check "-6 and an IPv4 address" 7 "" -sS -6 "http://127.0.0.1:$http/"
check "  and an IPv4 address of the proxy" 7 "" -sS -6 -x "127.0.0.1:$proxy" \
  "https://localhost:$https/"

# An HTTPS proxy: TLS to the proxy, and for an https:// URL, TLS to the server inside it.
# --cacert is for the server only. The proxy has --proxy-cacert, or the CAs of the system.
pcert="--proxy-cacert $certs/ca.pem"
# shellcheck disable=SC2086
check "https through an HTTPS proxy" 0 "hello over tls" -sS $pcert \
  -x "https://localhost:$tlsproxy" --cacert "$certs/ca.pem" "https://localhost:$https/"
check "  which must have a certificate that securl trusts" 60 "" -sS \
  -x "https://localhost:$tlsproxy" --cacert "$certs/ca.pem" "https://localhost:$https/"
stderr_has "  with curl's message" "SSL certificate problem: unable to get local issuer certificate"
check "  unless --proxy-insecure" 0 "hello over tls" -sS --proxy-insecure \
  -x "https://127.0.0.1:$tlsproxy" --cacert "$certs/ca.pem" "https://localhost:$https/"
# shellcheck disable=SC2086
check "  1 MiB in chunks, TLS inside TLS" 0 "200 1048576" -s $pcert \
  -x "https://localhost:$tlsproxy" --cacert "$certs/ca.pem" -o /dev/null \
  -w '%{http_code} %{size_download}' "https://localhost:$https/big"
# The server sends its alert and closes. When the reset of that close reaches the proxy first,
# the alert is lost on the way, and the error is "unexpected eof while reading". So only the
# exit code is checked here.
# shellcheck disable=SC2086
check "  a server that refuses inside the tunnel" 56 "" -sS $pcert \
  -x "https://localhost:$tlsproxy" -k "https://localhost:$mtls/whoami"
# shellcheck disable=SC2086
check "  a tunnel that it refuses" 7 "" -sS $pcert -x "https://localhost:$tlsproxy" \
  "https://localhost:1/"
# shellcheck disable=SC2086
check "http through an HTTPS proxy" 0 "405" -s $pcert -x "https://localhost:$tlsproxy" \
  -o /dev/null -w '%{http_code}' "http://127.0.0.1:$http/"
# shellcheck disable=SC2086
check "  and with -p, through a tunnel" 0 "hello over tls" -sS $pcert -p \
  -x "https://localhost:$tlsproxy" "http://127.0.0.1:$http/"
curl_env="https_proxy=https://localhost:$tlsproxy"
# shellcheck disable=SC2086
check "an https:// proxy in https_proxy" 0 "hello over tls" -sS $pcert \
  --cacert "$certs/ca.pem" "https://localhost:$https/"
curl_env=
check "a --proxy-cacert file that does not exist" 2 "" -sS --proxy-cacert "$work/no-such-file" \
  -x "https://localhost:$tlsproxy" "https://localhost:$https/"

# Proxies from the environment, as libcurl reads them. The proxy of servers.py does only
# CONNECT and answers 405 to anything else, so a request that went to it directly gives 405.
p=http://127.0.0.1:$proxy
: > "$work/proxy.log"
curl_env="https_proxy=$p"
check "https_proxy" 0 "hello over tls" -sS --cacert "$certs/ca.pem" "https://localhost:$https/"
if grep -q "^CONNECT localhost:$https " "$work/proxy.log"; then
  echo "ok     through a CONNECT of the proxy"
else
  echo "FAIL   no CONNECT in the log of the proxy"
  fail=1
fi
curl_env="HTTPS_PROXY=$p"
check "HTTPS_PROXY" 0 "hello over tls" -sS --cacert "$certs/ca.pem" "https://localhost:$https/"
curl_env="all_proxy=$p"
check "all_proxy" 0 "hello over tls" -sS --cacert "$certs/ca.pem" "https://localhost:$https/"
curl_env="http_proxy=$p"
check "http_proxy" 0 "405" -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$http/"
check "http_proxy with -p goes through a tunnel" 0 "hello over tls" \
  -sS -p "http://127.0.0.1:$http/"
check "  and --proxytunnel too" 0 "hello over tls" -sS --proxytunnel "http://127.0.0.1:$http/"
curl_env="HTTP_PROXY=$p"
check "no HTTP_PROXY in upper case" 0 "hello over tls" -sS "http://127.0.0.1:$http/"
curl_env="http_proxy=$p no_proxy=localhost,127.0.0.1"
check "no_proxy" 0 "hello over tls" -sS "http://127.0.0.1:$http/"
curl_env="http_proxy=$p NO_PROXY=*"
check "NO_PROXY=*" 0 "hello over tls" -sS "http://127.0.0.1:$http/"
curl_env="http_proxy=$p no_proxy=example.com,127.0.0.0/8"
check "no_proxy with an address range" 0 "hello over tls" -sS "http://127.0.0.1:$http/"
curl_env="http_proxy=$p"
check "--noproxy with an address range" 0 "hello over tls" -sS --noproxy 127.0.0.0/8 \
  "http://127.0.0.1:$http/"
check "  and one that does not hold the host" 0 "405" -s --noproxy 10.0.0.0/8 -o /dev/null \
  -w '%{http_code}' "http://127.0.0.1:$http/"
check "  and * in a list is no wildcard" 0 "405" -s --noproxy 'example.com,*' -o /dev/null \
  -w '%{http_code}' "http://127.0.0.1:$http/"
curl_env="http_proxy=$p no_proxy=127.0.0.1"
check "--noproxy '' wins over no_proxy" 0 "405" -s --noproxy '' -o /dev/null \
  -w '%{http_code}' "http://127.0.0.1:$http/"
curl_env="http_proxy=$p"
check "-x '' turns the variables off" 0 "hello over tls" -sS -x '' "http://127.0.0.1:$http/"
curl_env="http_proxy=http://127.0.0.1:$mute"
check "-x wins over http_proxy" 0 "405" -s -x "$p" -o /dev/null -w '%{http_code}' \
  "http://127.0.0.1:$http/"
curl_env="https_proxy=$p"
check "-v names the variable" 0 "hello over tls" -sS -v --cacert "$certs/ca.pem" \
  "https://localhost:$https/"
stderr_has "  with curl's message" "Uses proxy env variable https_proxy == '$p'"
curl_env=

# A proxy that is not a URL is exit 5, and the message names the proxy as it was given.
check "a proxy with no host" 5 "" -sS -x "/server" "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "curl: (5) Unsupported proxy syntax in '/server': No host present"
check "a proxy with a bad port" 5 "" -sS -x "localhost:99999" "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "curl: (5) Unsupported proxy syntax in 'localhost:99999': Port number was not a decimal number between 0 and 65535"
curl_env="http_proxy=/server"
check "  and one from the environment" 5 "" -sS "http://127.0.0.1:$http/"
curl_env=
check "a URL with no host" 3 "" -sS "http://:$http/"
stderr_has "  with curl's message" "curl: (3) URL rejected: No host present"

# logged NAME TEXT: the log of the proxies has TEXT.
logged() {
  if grep -qF -- "$2" "$work/proxy.log"; then
    echo "ok   $1"
  else
    echo "FAIL $1: no '$2' in the log of the proxies:"
    sed 's/^/     /' "$work/proxy.log" | tail -5
    fail=1
  fi
}

# SOCKS proxies. SOCKS4 and SOCKS5 get the address of the server, which curl looks up; SOCKS4a
# and SOCKS5h get its name. The proxy of servers.py logs what it got.
s=127.0.0.1:$socks
check "SOCKS4 looks up the name" 0 "hello over tls" -sS -x "socks4://$s" "http://localhost:$http/"
logged "  and sends the address" "SOCKS4 127.0.0.1:$http user="
check "SOCKS4a sends the name" 0 "hello over tls" -sS --socks4a "$s" "http://localhost:$http/"
logged "  to the proxy" "SOCKS4a localhost:$http user="
check "SOCKS5 with --resolve" 0 "hello over tls" -sS --socks5 "$s" \
  --resolve "name.test:$http:127.0.0.1" "http://name.test:$http/"
logged "  sends that address" "SOCKS5 atyp=1 127.0.0.1:$http user="
# The proxy cannot reach ::1, where nothing listens, and says so with code 5.
check "SOCKS5 takes the IPv6 address of a name first" 97 "" -sS -x "socks5://$s" \
  "http://localhost:$http/"
logged "  and sends it" "SOCKS5 atyp=4 ::1:$http user="
stderr_has "  with curl's message" "cannot complete SOCKS5 connection to localhost. (5)"
# Any other name goes to the resolver of the system. ip6-localhost is ::1 in the /etc/hosts of
# Debian and Ubuntu, and the proxy cannot reach it either.
if getent hosts ip6-localhost > /dev/null 2>&1; then
  check "SOCKS5 looks up a name with the resolver" 97 "" -sS -x "socks5://$s" \
    "http://ip6-localhost:$http/"
  stderr_has "  and sends its address" "cannot complete SOCKS5 connection to ip6-localhost. (5)"
fi
# curl 8.23 gives the error of its resolver, not the "error 6 resolving SOCKS destination" of its
# SOCKS code.
check "SOCKS5 with a name that has no address" 6 "" -sS -x "socks5://$s" \
  "http://no-such-host.invalid:$http/"
stderr_has "  with curl's message" "curl: (6) Could not resolve host: no-such-host.invalid"
check "SOCKS4 with a name that has no address" 6 "" -sS -x "socks4://$s" \
  "http://no-such-host.invalid:$http/"
check "SOCKS5h sends the name" 0 "hello over tls" -sS -x "socks5h://$s" "http://localhost:$http/"
logged "  to the proxy" "SOCKS5 atyp=3 localhost:$http user="
check "  and so does --socks5-hostname" 0 "hello over tls" -sS --socks5-hostname "$s" \
  "http://localhost:$http/"
check "HTTPS through SOCKS5h" 0 "hello over tls" -sS --cacert "$certs/ca.pem" \
  -x "socks5h://$s" "https://localhost:$https/"
check "a SOCKS5 user and password" 0 "hello over tls" -sS -x "socks5h://user:secret@$s" \
  "http://localhost:$http/"
logged "  reach the proxy" "SOCKS5 atyp=3 localhost:$http user=user"
check "  and -U too" 0 "hello over tls" -sS -x "socks5h://$s" -U user:secret \
  "http://localhost:$http/"
check "  and --socks5-basic" 0 "hello over tls" -sS --socks5-basic -x "socks5h://$s" \
  -U user:secret "http://localhost:$http/"
logged "  reach the proxy" "SOCKS5 atyp=3 localhost:$http user=user"
check "a SOCKS5 password that the proxy refuses" 97 "" -sS -x "socks5h://user:wrong@$s" \
  "http://localhost:$http/"
stderr_has "  with curl's message" "User was rejected by the SOCKS5 server (1 1)."
check "a SOCKS4 proxy that refuses" 97 "" -sS --socks4 "$s" "http://127.0.0.1:1/"
stderr_has "  with curl's message" \
  "[SOCKS] cannot complete SOCKS4 connection to 127.0.0.1:1. (91), request rejected or failed."
check "a SOCKS5 proxy that refuses" 97 "" -sS --socks5 "$s" "http://127.0.0.1:1/"
stderr_has "  with curl's message" "cannot complete SOCKS5 connection to 127.0.0.1. (2)"
check "a SOCKS proxy that does not listen" 7 "" -sS --socks5 127.0.0.1:1 "http://127.0.0.1:$http/"
check_fails "a byte after the reply of SOCKS5" -sS --socks5-hostname "$s" "http://localhost:2/"
check_fails "  and of SOCKS4, then TLS" -sS --socks4 "$s" "https://127.0.0.1:2/"
check "a blank --socks5" 2 "" -sS --socks5 '' "http://127.0.0.1:$http/"
curl_env="all_proxy=socks5h://$s"
check "all_proxy with a SOCKS URL" 0 "hello over tls" -sS "http://localhost:$http/"
curl_env=

# Client certificates. The server on $mtls asks for one signed by client-ca.pem and answers
# with its common name.
who="https://localhost:$mtls/whoami"
check "a client certificate and key in PEM" 0 "hello securl test client" -sS \
  --cacert "$certs/ca.pem" --cert "$certs/client.pem" --key "$certs/client.key" "$who"
check "  both in one file" 0 "hello securl test client" -sS --cacert "$certs/ca.pem" \
  -E "$certs/client-both.pem" "$who"
check "  with -k too" 0 "hello securl test client" -sSk -E "$certs/client-both.pem" "$who"
check "an encrypted key with --pass" 0 "hello securl test client" -sS --cacert "$certs/ca.pem" \
  --cert "$certs/client.pem" --key "$certs/client-enc.key" --pass secret "$who"
check "  and with the password after the file name" 0 "hello securl test client" -sS \
  --cacert "$certs/ca.pem" --cert "$certs/client.pem:secret" --key "$certs/client-enc.key" "$who"
check "  and a wrong password" 43 "" -sS --cacert "$certs/ca.pem" --cert "$certs/client.pem" \
  --key "$certs/client-enc.key" --pass wrong "$who"
stderr_has "  with curl's message" "unable to set private key file: '$certs/client-enc.key' type PEM"
check "a certificate and key in DER" 0 "hello securl test client" -sS --cacert "$certs/ca.pem" \
  --cert "$certs/client.der" --cert-type DER --key "$certs/client-key.der" --key-type der "$who"
# OpenSSL 3 refuses a key that does not match while it loads it.
check "a key that does not match the certificate" 43 "" -sS --cacert "$certs/ca.pem" \
  --cert "$certs/client.pem" --key "$certs/server.key" "$who"
stderr_has "  with curl's message" "unable to set private key file: '$certs/server.key' type PEM"
check "a file that holds no certificate" 58 "" -sS --cacert "$certs/ca.pem" \
  --cert "$certs/client.key" --key "$certs/client.key" "$who"
stderr_has "  with curl's message" "could not load PEM client certificate from $certs/client.key"
check "a certificate type that curl does not know" 43 "" -sS --cacert "$certs/ca.pem" \
  --cert "$certs/client.pem" --cert-type XYZ "$who"
stderr_has "  with curl's message" "not supported file type 'XYZ' for certificate"
# A TLS 1.3 server refuses with an alert after the handshake, which comes with the response.
check "no client certificate" 56 "" -sS --cacert "$certs/ca.pem" "$who"
stderr_has "  with curl's message" "SSL routines::tlsv13 alert certificate required, errno 0"
check "--cert does nothing for http://" 0 "hello over tls" -sS --cert "$work/no-such.pem" \
  "http://127.0.0.1:$http/"
# As libcurl, the client certificate is only for the first origin of a transfer: its scheme,
# host and port. The server on $optmtls asks for one but does without, and its /whoami says
# "hello nobody" when none came. A redirect to another origin shows that server none, even
# with --location-trusted, and a connection or TLS session of one goes to no other.
opt="https://localhost:$optmtls/whoami"
check "--cert at the first origin" 0 "hello securl test client" -sS --cacert "$certs/ca.pem" \
  -E "$certs/client-both.pem" "$opt"
check "  not after a redirect to another origin" 0 "hello nobody" -sS -L \
  --cacert "$certs/ca.pem" --cert "$certs/client.pem" --key "$certs/client.key" \
  "https://localhost:$https/to?$opt"
check "  nor from http:// to https://" 0 "hello nobody" -sS -L --cacert "$certs/ca.pem" \
  -E "$certs/client-both.pem" "http://localhost:$http/to?$opt"
check "  nor to another name of the same server" 0 "hello nobody" -sSk -L \
  -E "$certs/client-both.pem" "https://localhost:$optmtls/to?https://127.0.0.1:$optmtls/whoami"
check "  nor with --location-trusted" 0 "hello nobody" -sS -L --location-trusted \
  --cacert "$certs/ca.pem" -E "$certs/client-both.pem" "https://localhost:$https/to?$opt"
check "  but again back at the first origin" 0 "hello securl test client" -sS -L \
  --cacert "$certs/ca.pem" -E "$certs/client-both.pem" -H "Connection: close" \
  "https://localhost:$optmtls/to?https://localhost:$https/to?$opt"
check "  and in the next transfer, on a connection of its own" 0 "hello nobody
hello securl test client" -sS -L --cacert "$certs/ca.pem" -E "$certs/client-both.pem" \
  "https://localhost:$https/to?$opt" "$opt"
check "  whose session the redirect does not resume" 0 "hello securl test client
hello nobody" -sS -L --cacert "$certs/ca.pem" -E "$certs/client-both.pem" \
  -H "Connection: close" "$opt" "https://localhost:$https/to?$opt"

# --compressed: gzip in chunks, and deflate (zlib), decoded as they arrive. The body has 5000
# lines, 203890 bytes.
check "--compressed decodes gzip" 0 "203890" -s --compressed -w '%{size_delivered}' \
  -o "$work/gz" "http://127.0.0.1:$http/gzip"
if [ "$(tail -n 1 "$work/gz")" = "line 4999 of a body that compresses well" ]; then
  echo "ok     to the last line"
else
  echo "FAIL   the last line is '$(tail -n 1 "$work/gz")'"
  fail=1
fi
check "  and deflate" 0 "203890" -s --compressed -w '%{size_delivered}' -o "$work/df" \
  "http://127.0.0.1:$http/deflate"
check "  over TLS" 0 "203890" -s --compressed -w '%{size_delivered}' -o "$work/df" \
  --cacert "$certs/ca.pem" "https://localhost:$https/gzip"
check "no --compressed, no decoding" 0 "200" -s -o "$work/raw" -w '%{http_code}' \
  "http://127.0.0.1:$http/gzip"
check "a gzip body cut short" 61 "" -sS --compressed -o /dev/null "http://127.0.0.1:$http/gzip-cut"
stderr_has "  with curl's message" "Gzip stream ended before completion"
check "a gzip body with a bad CRC" 61 "" -sS --compressed -o /dev/null \
  "http://127.0.0.1:$http/gzip-bad-crc"
stderr_has "  with curl's message" \
  "Error while processing content unencoding: incorrect data check"
check "an encoding curl does not know" 61 "" -sS --compressed -o /dev/null \
  "http://127.0.0.1:$http/compress"
stderr_has "  with curl's message" "Unrecognized content encoding type"
check "six encodings" 61 "" -sS --compressed -o /dev/null "http://127.0.0.1:$http/six"
stderr_has "  with curl's message" "Reject response exceeding limit of 5 content encodings"

# zstd, when the servers can make it and the curl under test has it. The body is the same.
if python3 -I -c 'import compression.zstd' 2> /dev/null && "$curl" -V | grep -q '^Features:.* zstd'; then
  check "--compressed decodes zstd" 0 "203890" -s --compressed -w '%{size_delivered}' \
    -o "$work/zst" "http://127.0.0.1:$http/zstd"
  if cmp -s "$work/zst" "$work/gz"; then
    echo "ok     to the last byte"
  else
    echo "FAIL   the zstd body differs"
    fail=1
  fi
  check "  in two frames with a skippable frame between" 0 "203890" -s --compressed \
    -w '%{size_delivered}' -o "$work/zst" "http://127.0.0.1:$http/zstd-frames"
  check "  and zstd, gzip" 0 "203890" -s --compressed -w '%{size_delivered}' -o "$work/zst" \
    "http://127.0.0.1:$http/zstd-gzip"
  check "a zstd body cut short" 61 "" -sS --compressed -o /dev/null \
    "http://127.0.0.1:$http/zstd-cut"
  stderr_has "  with curl's message" "Zstd stream ended before completion"
  # libcurl's zstd decoder has no message for the error, and then says the stream ended.
  check "a zstd body with a bad checksum" 61 "" -sS --compressed -o /dev/null \
    "http://127.0.0.1:$http/zstd-bad-sum"
  stderr_has "  with curl's message" "Zstd stream ended before completion"
else
  echo "skip zstd: python3 has no compression.zstd, or $curl has no zstd"
fi

# brotli, when the servers can make it and the curl under test has it.
if python3 -I -c 'import ctypes; ctypes.CDLL("libbrotlienc.so.1")' 2> /dev/null \
   && "$curl" -V | grep -q '^Features:.* brotli'; then
  check "--compressed decodes br" 0 "203890" -s --compressed -w '%{size_delivered}' \
    -o "$work/br" "http://127.0.0.1:$http/br"
  if cmp -s "$work/br" "$work/gz"; then
    echo "ok     to the last byte"
  else
    echo "FAIL   the brotli body differs"
    fail=1
  fi
  check "  and br, gzip" 0 "203890" -s --compressed -w '%{size_delivered}' -o "$work/br" \
    "http://127.0.0.1:$http/br-gzip"
  check "a brotli body cut short" 61 "" -sS --compressed -o /dev/null \
    "http://127.0.0.1:$http/br-cut"
  stderr_has "  with curl's message" "Brotli stream ended before completion"
  check "bytes after the brotli stream" 23 "" -sS --compressed -o /dev/null \
    "http://127.0.0.1:$http/br-junk"
  stderr_has "  with curl's message" "Failed writing received data to disk/application"
else
  echo "skip brotli: no libbrotlienc for python3, or $curl has no brotli"
fi

# --max-filesize: a body that decodes to more than the limit fails before the piece that would
# go past it, and a body longer than the limit gives the bytes up to it.
check "--max-filesize stops a decoded body" 63 "" -sS --compressed --max-filesize 100000 \
  -o "$work/limited" "http://127.0.0.1:$http/gzip"
stderr_has "  with curl's message" "Would have exceeded max file size"
check "--max-filesize=1000 cuts a chunked body" 63 "1000" -sS --max-filesize=1000 \
  -o "$work/limited" -w '%{size_download}' --cacert "$certs/ca.pem" "https://localhost:$https/big"
stderr_has "  with curl's message" "Exceeded the maximum allowed file size (1000) with 1000 bytes"
if [ "$(wc -c < "$work/limited")" -eq 1000 ]; then
  echo "ok     and keeps 1000 bytes"
else
  echo "FAIL   the file has $(wc -c < "$work/limited") bytes"
  fail=1
fi
# A Content-Length over the limit fails before the -o file opens, which keeps what it held (#62).
echo precious > "$work/kept"
check "--max-filesize below the Content-Length" 63 "" -sS --max-filesize 5 -o "$work/kept" \
  --cacert "$certs/ca.pem" "https://localhost:$https/"
if [ "$(cat "$work/kept")" = precious ]; then
  echo "ok     and leaves the -o file as it was"
else
  echo "FAIL   the -o file holds '$(cat "$work/kept")'"
  fail=1
fi
# 1 GB from 261 bytes in three layers of gzip: each layer gives at most about 1 MB before the
# next takes it, so --max-filesize stops it at once, in little memory, as curl does (#62). Each
# layer decoded all of a read before, past the limit of 1 GB of address space.
# macOS has no limit of address space: there the check runs with none.
(
  ulimit -v 1000000 2> /dev/null
  check "1 GB in three layers of gzip, with --max-filesize" 63 "" -sS --compressed \
    --max-filesize 1000 -o /dev/null "http://127.0.0.1:$http/gzip-bomb"
  exit $fail
) || fail=1

# --retry: a 503 is tried again after the wait, with curl's warning, and the exit code is the
# one of the last try.
check "--retry tries a 503 again" 0 "busy
fine" --retry 2 --retry-delay 0.25 "http://127.0.0.1:$http/flaky/a"
stderr_has "  with curl's warning" "Warning: Problem : HTTP error. Retrying in 0.250 seconds. 2 retries left."
check "  and with -f" 0 "fine" -sS -f --retry 1 --retry-delay 0.1 "http://127.0.0.1:$http/flaky/b"
check "no --retry, no second try" 22 "" -sS -f "http://127.0.0.1:$http/flaky/c"

# -C: go on with a file. The full text is in $work/gz, 203890 bytes.
head -c 1000 "$work/gz" > "$work/part"
check "-C - goes on from the size of the file" 0 "206 202890" -s -C - -o "$work/part" \
  -w '%{http_code} %{size_download}' "http://127.0.0.1:$http/ranged"
if cmp -s "$work/part" "$work/gz"; then
  echo "ok     and the file is whole"
else
  echo "FAIL   the file is not the text"
  fail=1
fi
check "  and a whole file gets 416, which is fine" 0 "416" -s -C - -o "$work/part" -w '%{http_code}' \
  "http://127.0.0.1:$http/ranged"
check "a server that ignores the range" 33 "" -sS -C 100 -o "$work/part2" \
  "http://127.0.0.1:$http/no-ranges"
stderr_has "  with curl's message" "HTTP server does not seem to support byte ranges. Cannot resume."
check "-C with -d" 43 "" -sS -C 5 -d x "http://127.0.0.1:$http/ranged"
stderr_has "  with curl's message" "HTTP upload cannot be resumed"

# -J: the file name comes from the Content-Disposition, in --output-dir, and an existing file
# with that name stays as it is.
rm -rf "$work/jdir" && mkdir -p "$work/jdir"
check "-J -O takes the name of Content-Disposition" 0 "$work/jdir/named.txt" -s -J -O \
  --output-dir "$work/jdir" -w '%{filename_effective}' "http://127.0.0.1:$http/cd/file"
if [ "$(cat "$work/jdir/named.txt")" = "named" ] && [ ! -e "$work/jdir/file" ]; then
  echo "ok     with the body, and no file of the URL name"
else
  echo "FAIL   the files of -J are wrong"
  fail=1
fi
echo "older" > "$work/jdir/named.txt"
check "  and does not write over an existing file" 23 "" -s -J -O --output-dir "$work/jdir" \
  "http://127.0.0.1:$http/cd/file"
if [ "$(cat "$work/jdir/named.txt")" = "older" ]; then
  echo "ok     which keeps its bytes"
else
  echo "FAIL   -J wrote over the file"
  fail=1
fi
# The output file opens when the first bytes arrive, so a transfer that fails before leaves an
# existing file alone.
echo "precious" > "$work/kept"
check "a failed transfer leaves an existing -o file alone" 7 "" -s -o "$work/kept" \
  "http://127.0.0.1:1/"
if [ "$(cat "$work/kept")" = "precious" ]; then
  echo "ok     with its bytes"
else
  echo "FAIL   the file is '$(cat "$work/kept")'"
  fail=1
fi

# --tr-encoding: gzip as a transfer coding. Without it, curl refuses one that it did not ask for.
check "--tr-encoding decodes Transfer-Encoding: gzip" 0 "203890" -s --tr-encoding \
  -w '%{size_delivered}' -o "$work/te" "http://127.0.0.1:$http/te-gzip"
check "  and without it, curl refuses it" 61 "" -sS -o /dev/null "http://127.0.0.1:$http/te-gzip"
stderr_has "  with curl's message" "Unsolicited Transfer-Encoding (gzip) found"

# HSTS: the file of --hsts, the Strict-Transport-Security headers of HTTPS responses, and the
# switch from http:// to https:// for the hosts in the file. /sts?VALUE sends VALUE as the
# header.
# hsts_is NAME FILE EXPECTED: the entries of the HSTS file FILE, one per line joined with '|',
# with each date that starts with 20 shown as DATE.
hsts_is() {
  got=$(grep -v '^#' "$2" | sed 's/"20[0-9]\{6\} [0-9:]\{8\}"/"DATE"/' | tr '\n' '|')
  if [ "$got" = "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: the file has '$got' (want '$3')"
    fail=1
  fi
}
hsts=$work/hsts
rm -f "$hsts"
check "an HTTPS response adds a host to the HSTS file" 0 "sts" -s --hsts "$hsts" \
  --cacert "$certs/ca.pem" "https://localhost:$https/sts?max-age=1000;%20includeSubDomains"
hsts_is "  with its subdomains" "$hsts" '.localhost "DATE"|'
check "then http:// goes over HTTPS, on the port of the URL" 0 "https://localhost:$https/" -s \
  --hsts "$hsts" --cacert "$certs/ca.pem" -o /dev/null -w '%{url_effective}' \
  "http://localhost:$https/"
check "  and so does a subdomain" 0 "hello over tls" -s -k --hsts "$hsts" \
  --resolve "a.localhost:$https:127.0.0.1" "http://a.localhost:$https/"
check "  and -v says so" 0 "hello over tls" -sv --hsts "$hsts" --cacert "$certs/ca.pem" \
  "http://localhost:$https/"
stderr_has "  with curl's message" \
  "Switched from HTTP to HTTPS due to HSTS => https://localhost:$https/"
check "a header without max-age" 0 "sts" -sv --hsts "$hsts" --cacert "$certs/ca.pem" \
  "https://localhost:$https/sts?includeSubDomains"
stderr_has "  is skipped" "Illegal STS header skipped"
check "max-age=0 removes the host" 0 "sts" -s --hsts "$hsts" --cacert "$certs/ca.pem" \
  "https://localhost:$https/sts?max-age=0"
hsts_is "  from the file" "$hsts" ''
check "a longer max-age than two years" 0 "sts" -s --hsts "$hsts" --cacert "$certs/ca.pem" \
  "https://localhost:$https/sts?max-age=99999999999999999999"
two_years=$(date -u -d "@$(($(date +%s) + 63072000))" +%Y%m%d)
if grep -q "^localhost \"$two_years " "$hsts"; then
  echo "ok     is cut to two years"
else
  echo "FAIL  is cut to two years: the file has '$(grep -v '^#' "$hsts")' (want $two_years)"
  fail=1
fi
rm -f "$hsts"
check "an HTTP response cannot add a host" 0 "sts" -s --hsts "$hsts" \
  --resolve "localhost:$http:127.0.0.1" "http://localhost:$http/sts?max-age=1000"
hsts_is "  to the file" "$hsts" ''
check "an IP address gets no entry" 0 "sts" -s --hsts "$hsts" --cacert "$certs/ca.pem" \
  "https://127.0.0.1:$https/sts?max-age=1000"
hsts_is "  in the file" "$hsts" ''
printf 'old.example "20101001 04:47:41"\nlocalhost "unlimited"\n' > "$hsts"
check "a host that never expires" 0 "hello over tls" -s --hsts "$hsts" \
  --cacert "$certs/ca.pem" "http://localhost:$https/"
hsts_is "  stays, and an expired one goes" "$hsts" 'localhost "unlimited"|'
python3 -c 'print("a.example \"20391001 04:47:41\"\n" + "x" * 4094)' > "$hsts"
check "a line of 4095 bytes in the HSTS file" 100 "" -s --hsts "$hsts" "http://127.0.0.1:$http/"
hsts_is "  ends the file there" "$hsts" 'a.example "DATE"|'
# Without --hsts, curl keeps the cache for the run, in the data its transfers share.
check "without --hsts, a header holds for the rest of the run" 0 \
  "https://localhost:$https/sts?max-age=1000;https://localhost:$https/;" -sv \
  --cacert "$certs/ca.pem" -o /dev/null -o /dev/null -w '%{url_effective};' \
  "https://localhost:$https/sts?max-age=1000" "http://localhost:$https/"
stderr_has "  and -v says so" \
  "Switched from HTTP to HTTPS due to HSTS => https://localhost:$https/"
check "  and in the next group of --next" 0 "https://localhost:$https/" -s \
  --cacert "$certs/ca.pem" -o /dev/null "https://localhost:$https/sts?max-age=1000" --next \
  --cacert "$certs/ca.pem" -o /dev/null -w '%{url_effective}' "http://localhost:$https/"
check "  and for a redirect" 0 "https://localhost:$https/" -sL --cacert "$certs/ca.pem" \
  -o /dev/null -w '%{url_effective}' "https://localhost:$https/sts-to?http://localhost:$https/"

# -v names both ends of each connect that fails, as curl does.
# stderr_matches NAME REGEX: a line of the standard error of the last check matches REGEX.
stderr_matches() {
  if grep -qE "$2" "$work/stderr"; then
    echo "ok   $1"
  else
    echo "FAIL $1: no line like '$2' in the standard error:"
    sed 's/^/     stderr: /' "$work/stderr"
    fail=1
  fi
}
check "-v of a refused connect" 7 "" -sv "http://127.0.0.1:1/"
stderr_matches "  names its local port" \
  '^\* connect to 127\.0\.0\.1 port 1 from 127\.0\.0\.1 port [0-9]+ failed: Connection refused$'
check "  and with --local-port" 7 "" -sv --local-port 45300-45399 "http://127.0.0.1:1/"
stderr_matches "  that port" \
  '^\* connect to 127\.0\.0\.1 port 1 from 127\.0\.0\.1 port 453[0-9][0-9] failed: Connection refused$'
if python3 -c 'import socket; socket.socket(socket.AF_INET6).bind(("::1", 0))' 2> /dev/null; then
  check "  and over IPv6" 7 "" -sv "http://[::1]:1/"
  stderr_matches "  without brackets" \
    '^\* connect to ::1 port 1 from ::1 port [0-9]+ failed: Connection refused$'
fi

# Happy eyeballs. On $hole a connect to ::1 gets no answer and 127.0.0.1 has the plain HTTP
# server, and on $holes neither answers. --resolve gives the name "two" both addresses, IPv6 or
# IPv4 first: curl starts with IPv6 either way, and the next address after 200 ms.
# eyeballs NAME EXIT VARIABLE MIN MAX CURL_ARGUMENTS...: curl exits with EXIT, and the time of
# -w VARIABLE is from MIN to MAX seconds. Its standard error is for the checks after it.
eyeballs() {
  name=$1
  want_exit=$2
  variable=$3
  lo=$4
  hi=$5
  shift 5
  t=$(timeout 20 "$curl" -o /dev/null -w "%{$variable}" "$@" 2> "$work/stderr")
  got=$?
  if [ "$got" -ne "$want_exit" ] ||
     ! awk -v t="$t" -v lo="$lo" -v hi="$hi" 'BEGIN { exit !(t >= lo && t < hi) }'; then
    echo "FAIL $name: exit $got (want $want_exit), $variable $t (want $lo to $hi)"
    sed 's/^/     stderr: /' "$work/stderr"
    fail=1
  else
    echo "ok   $name"
  fi
}
if [ "$hole" != 0 ]; then
  two="two:$hole:::1,127.0.0.1"
  eyeballs "happy eyeballs: IPv4 after 200 ms" 0 time_connect 0.19 1.5 -sv --resolve "$two" \
    "http://two:$hole/"
  stderr_order "  after IPv6" "Trying [::1]:$hole..." "Trying 127.0.0.1:$hole..." \
    "Established connection to two (127.0.0.1 port $hole)"
  stderr_lacks "  and says nothing of the IPv6 connect" "connect to ::1"
  eyeballs "  also with IPv4 first in the list" 0 time_connect 0.19 1.5 -sv \
    --resolve "two:$hole:127.0.0.1,::1" "http://two:$hole/"
  stderr_order "  which it tries second" "Trying [::1]:$hole..." "Trying 127.0.0.1:$hole..."
  eyeballs "--happy-eyeballs-timeout-ms 0 starts both at once" 0 time_connect 0 0.15 -s \
    --happy-eyeballs-timeout-ms 0 --resolve "$two" "http://two:$hole/"
  eyeballs "--happy-eyeballs-timeout-ms 1000 waits a second" 0 time_connect 0.99 2.5 -s \
    --happy-eyeballs-timeout-ms 1000 --resolve "$two" "http://two:$hole/"
  eyeballs "a refused connect starts the next one at once" 0 time_connect 0.39 1.5 -sv \
    --resolve "two:$hole:::1,127.0.0.2,127.0.0.1" "http://two:$hole/"
  stderr_order "  and the families take turns" "Trying [::1]:$hole..." \
    "Trying 127.0.0.2:$hole..." "connect to 127.0.0.2 port $hole from" \
    "Trying 127.0.0.1:$hole..."
  eyeballs "-4 tries IPv4 alone" 0 time_connect 0 0.15 -sv -4 --resolve "$two" \
    "http://two:$hole/"
  stderr_lacks "  and not ::1" "Trying [::1]"
  eyeballs "-6 waits for IPv6 alone" 28 time_total 0.99 2.5 -sv -6 --connect-timeout 1 \
    --resolve "$two" "http://two:$hole/"
  stderr_lacks "  and not 127.0.0.1" "Trying 127.0.0.1"
  check "-6 with only IPv4 addresses" 6 "" -s -6 --resolve "two:$hole:127.0.0.1" \
    "http://two:$hole/"
  eyeballs "--connect-timeout ends the connects" 28 time_total 0.99 2.5 -sv --connect-timeout 1 \
    --resolve "two:$holes:::1,127.0.0.1" "http://two:$holes/"
  stderr_order "  after both started" "Trying [::1]:$holes..." "Trying 127.0.0.1:$holes..." \
    "Connection timed out after"
  eyeballs "  also before the second one is due" 28 time_total 0.99 2.5 -sv --connect-timeout 1 \
    --happy-eyeballs-timeout-ms 2000 --resolve "two:$holes:::1,127.0.0.1" "http://two:$holes/"
  stderr_lacks "  so it never starts" "Trying 127.0.0.1"
  eyeballs "  and so does -m" 28 time_total 0.99 2.5 -s -m 1 \
    --resolve "two:$holes:::1,127.0.0.1" "http://two:$holes/"
  src=$("$curl" -s --happy-eyeballs-timeout-ms 500 --resolve "$two" --libcurl - -o /dev/null \
    "http://two:$hole/" 2>&1)
  if printf '%s\n' "$src" | grep -qF "CURLOPT_HAPPY_EYEBALLS_TIMEOUT_MS, 500L);"; then
    echo "ok   --libcurl writes CURLOPT_HAPPY_EYEBALLS_TIMEOUT_MS"
  else
    echo "FAIL --libcurl writes CURLOPT_HAPPY_EYEBALLS_TIMEOUT_MS:"
    printf '%s\n' "$src" | sed 's/^/     /'
    fail=1
  fi
else
  echo "skip happy eyeballs: no port where a connect gets no answer"
fi
check "--happy-eyeballs-timeout-ms takes no negative number" 2 "" \
  -s --happy-eyeballs-timeout-ms -1 "http://127.0.0.1:$http/"
stderr_has "  and says so" \
  "option --happy-eyeballs-timeout-ms: expected a positive numerical parameter"

# The output file of a transfer that fails. curl makes the file at the first byte, so a failed
# connect leaves none. --remove-on-error removes a file that got bytes, but only a regular one.
rm -f "$work/out1" "$work/out2" "$work/out3"
check "a failed connect makes no output file" 7 "" -s -o "$work/out1" "http://127.0.0.1:1/"
if [ -e "$work/out1" ]; then
  echo "FAIL   and yet there is one"
  fail=1
else
  echo "ok     there is none"
fi
check "--remove-on-error after a cut body" 61 "" -s --compressed --remove-on-error \
  -o "$work/out2" "http://127.0.0.1:$http/gzip-cut"
if [ -e "$work/out2" ]; then
  echo "FAIL   removes the file: it is still there"
  fail=1
else
  echo "ok     removes the file"
fi
check "  and -v says so" 61 "" -v --compressed --remove-on-error -o "$work/out2" \
  "http://127.0.0.1:$http/gzip-cut"
stderr_has "  with curl's note" "Note: Removed output file: "
check "without it, the cut body stays" 61 "" -s --compressed -o "$work/out3" \
  "http://127.0.0.1:$http/gzip-cut"
if [ -s "$work/out3" ]; then
  echo "ok     in its file"
else
  echo "FAIL   in its file: the file is missing or empty"
  fail=1
fi
check "--remove-on-error leaves what is no regular file" 61 "" --compressed --remove-on-error \
  -o /dev/null "http://127.0.0.1:$http/gzip-cut"
stderr_has "  with curl's warning" "Warning: Skipping removal; not a regular file: /dev/null"

# --limit-rate: 1 MiB at 512 KiB per second takes 2 seconds, as in curl.
started=$(date +%s%N)
check "--limit-rate 512k" 0 "1048576" -s --limit-rate 512k -o /dev/null -w '%{size_download}' \
  "http://127.0.0.1:$http/big"
took=$((($(date +%s%N) - started) / 1000000))
if [ "$took" -ge 1900 ]; then
  echo "ok     takes 2 seconds or more ($took ms)"
else
  echo "FAIL   takes 2 seconds or more: $took ms"
  fail=1
fi
check "  and -m still stops it" 28 "" -s --limit-rate 512k -m 1 -o /dev/null \
  "http://127.0.0.1:$http/big"

# --speed-limit and --speed-time: a transfer slower than the limit for the whole time stops.
check "--speed-limit stops a stalled body" 28 "" -sS -Y 1000 -y 1 -o "$work/stalled" \
  "http://127.0.0.1:$http/stall"
stderr_has "  with curl's message" \
  "curl: (28) Operation too slow. Less than 1000 bytes/sec transferred the last 1 seconds"
check "  and over TLS" 28 "" -sS -Y 1000 -y 1 --cacert "$certs/ca.pem" -o "$work/stalled" \
  "https://localhost:$https/stall"
check "  and leaves a fast body alone" 0 "1048576" -sS -Y 1000 -y 1 -o /dev/null \
  -w '%{size_download}' "http://127.0.0.1:$http/big"
check "  and a bad number" 2 "" -sS -Y 1k "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "curl: option -Y: expected a proper numerical parameter"
# Either option alone gives the other curl's default: 30 seconds, or 1 byte per second.
for pair in "--speed-limit 5 5 30" "--speed-time 7 1 7"; do
  # shellcheck disable=SC2086
  set -- $pair
  # shellcheck disable=SC2086
  got=$(env $curl_env "$curl" -s "$1" "$2" --libcurl - -o /dev/null "http://127.0.0.1:$http/" \
    | grep -o 'LOW_SPEED_[A-Z]*, [0-9]*' | tr '\n' ' ')
  if [ "$got" = "LOW_SPEED_LIMIT, $3 LOW_SPEED_TIME, $4 " ]; then
    echo "ok   $1 alone"
  else
    echo "FAIL $1 alone: '$got'"
    fail=1
  fi
done

# %{size_upload}: the body of the last request, chunks with their framing.
check "%{size_upload}" 0 "6" -s -d abcdef -o /dev/null -w '%{size_upload}' \
  "http://127.0.0.1:$http/"
printf 'hello world' > "$work/upload.txt"
check "  of a chunked upload" 0 "21" -s -T "$work/upload.txt" -H 'Transfer-Encoding: chunked' \
  -o /dev/null -w '%{size_upload}' "http://127.0.0.1:$http/"

# The progress meter: as libcurl, a line when the connection is up, one each second while no
# bytes move, two when the response is complete (one before a redirect), and a last one.
meter_lines() {
  got=$(tr -cd '\r' < "$work/stderr" | wc -c)
  if [ "$got" -eq "$2" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: $got lines, want $2"
    fail=1
  fi
}
check "the meter of a request" 0 "" -o /dev/null "http://127.0.0.1:$http/"
meter_lines "  draws 4 lines" 4
check "  and of a redirect that -L follows" 0 "" -L -o /dev/null "http://127.0.0.1:$http/to-host"
meter_lines "  draws 7" 7
# meter_has NAME REGEX: a line of the meter matches REGEX.
meter_has() {
  if tr '\r' '\n' < "$work/stderr" | grep -qE "$2"; then
    echo "ok   $1"
  else
    echo "FAIL $1: no line like '$2':"
    tr '\r' '\n' < "$work/stderr" | sed 's/^/     /'
    fail=1
  fi
}
check "  goes on while a body stalls" 28 "" -m 2 -o "$work/stalled" "http://127.0.0.1:$http/stall"
meter_has "  with a line after 1 second" "^ 10 +100 +10 +10 .* 00:01 "
check "  and while the head waits" 0 "" -o /dev/null "http://127.0.0.1:$http/late-head"
meter_has "  with a line after 1 second" "^  0 +0 +0 +0 .* 00:01 "

# --crlf: each LF of a body that does not follow a CR goes as CRLF, and the body goes in chunks,
# as in curl. The 9 bytes become 11, and 21 with the chunks.
printf 'a\nb\r\nc\rd\n' > "$work/lines.txt"
check "--crlf with -T" 0 "21" -s --crlf -T "$work/lines.txt" -o /dev/null -w '%{size_upload}' \
  "http://127.0.0.1:$http/"
check "  and with --data-binary" 0 "21" -s --crlf --data-binary @"$work/lines.txt" -o /dev/null \
  -w '%{size_upload}' "http://127.0.0.1:$http/"
check "  and an empty body" 0 "0" -s --crlf -d '' -o /dev/null -w '%{size_upload}' \
  "http://127.0.0.1:$http/"
check "  and HTTP/1.0" 25 "" -sS --crlf -0 -T "$work/lines.txt" "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "curl: (25) Chunky upload is not supported by HTTP 1.0"

# The path of a request goes as libcurl's CURLU_URLENCODE makes it: bytes from 127 up as %XX,
# and %xx in upper case. The query goes as it is.
e=$(printf '\303\251')
check "the path of a request" 0 "" -sv -o /dev/null "http://127.0.0.1:$http/d%2fx/caf$e%7e?q=%2f$e"
stderr_has "  is encoded as in curl" "> GET /d%2Fx/caf%C3%A9%7E?q=%2f$e HTTP/1.1"

# -F with ( and ): a multipart part with its own type and boundary, as in curl.
form=$(env $curl_env "$curl" -s -F '=(;type=multipart/alternative' -F '=plain' \
  -F '= <b>h</b>;type=text/html' -F '=)' -F 'x=(' -F 'y=1' "http://127.0.0.1:$http/echo-body" \
  | tr -d '\r' | sed -E 's/-{10,}[0-9A-Za-z]+/B/g' | tr '\n' '|')
want='B|Content-Disposition: form-data|Content-Type: multipart/alternative; boundary=B||B||plain|B|'
want="${want}Content-Type: text/html||<b>h</b>|B--||B|Content-Disposition: form-data; name=\"x\"|"
want="${want}Content-Type: multipart/mixed; boundary=B||B|Content-Disposition: attachment; "
want="${want}name=\"y\"||1|B--||B--|"
if [ "$form" = "$want" ]; then
  echo "ok   -F with ( and )"
else
  echo "FAIL -F with ( and ): '$form'"
  fail=1
fi
check "  and a ) with no (" 2 "" -F '=)' "http://127.0.0.1:$http/echo-body"
stderr_has "  with curl's warning" "Warning: no multipart to terminate"
check "  which -s hides" 2 "" -s -F '=)' "http://127.0.0.1:$http/echo-body"
stderr_lacks "  and hides" "Warning"

# A request that goes again for credentials gets curl's line, with the URL as given.
check "-v of a request again for Digest" 0 "ok" -sv --digest \
  "http://u:p@127.0.0.1:$http/digest"
stderr_has "  says so" "* Issue another request to this URL: 'http://u:p@127.0.0.1:$http/digest'"

# Dot segments go as in libcurl's dedotdotify, also when a dot is written %2e.
check "dot segments" 0 "http://127.0.0.1:$http/c" -s -o /dev/null -w '%{url_effective}' \
  "http://127.0.0.1:$http/a/../b/%2e%2e/c"
check "  and %2E at the end" 0 "http://127.0.0.1:$http/a/b/" -s -o /dev/null \
  -w '%{url_effective}' "http://127.0.0.1:$http/a/%2E/b/."

# An HTTP/1.0 response: curl's lines of -v before the status line and the keep-alive header.
check "-v of an HTTP/1.0 response" 0 "ok" -sv "http://127.0.0.1:$http/http10"
if grep -A1 -F "* HTTP 1.0, assume close after body" "$work/stderr" | grep -qF "< HTTP/1.0 200 OK"; then
  echo "ok     says it closes, before the status line"
else
  echo "FAIL   says it closes, before the status line"
  fail=1
fi
check "  and one with keep-alive" 0 "ok" -sv "http://127.0.0.1:$http/http10-keep"
if grep -A1 -F "* HTTP/1.0 connection set to keep alive" "$work/stderr" \
    | grep -qF "< Connection: keep-alive"; then
  echo "ok     says it stays open, before that header"
else
  echo "FAIL   says it stays open, before that header"
  fail=1
fi

# --trace-ids: the transfer and the connection of each line of -v, as in curl.
check "--trace-ids" 0 "" -sv --trace-ids -o /dev/null -o /dev/null "http://127.0.0.1:$http/" \
  "http://127.0.0.1:$http/"
stderr_has "  on the first transfer" "[0-0] *   Trying 127.0.0.1:$http..."
stderr_has "  and on the second, on the same connection" "[1-0] > GET / HTTP/1.1"
check "  and --trace-config ids" 0 "" -sv --trace-config ids -o /dev/null \
  "http://127.0.0.1:$http/"
stderr_has "  the same" "[0-0] > GET / HTTP/1.1"
check "  and with no connection yet" 6 "" -sv --trace-ids "http://nonexistent.invalid/"
stderr_has "  has the transfer" "[0-0] * Could not resolve host: nonexistent.invalid"
check "  and not after it with -v" 0 "" -s --trace-ids -v -o /dev/null "http://127.0.0.1:$http/"
stderr_lacks "  which turns it off" "[0-0]"

# --trace and --trace-ascii: curl's dump of each part of the transfers, to a file, to standard
# output with `-`, or to standard error with `%`.
trace=$work/trace
rm -f "$trace"
check "--trace-ascii" 0 "hello over tls" -sS --trace-ascii "$trace" "http://127.0.0.1:$http/"
file_order "  dumps the request and the response" "$trace" "*   Trying 127.0.0.1:$http..." \
  "=> Send header, " "0000: GET / HTTP/1.1" "0010: Host: 127.0.0.1:$http" \
  "* Request completely sent off" "<= Recv header, 17 bytes (0x11)" "0000: HTTP/1.1 200 OK" \
  "<= Recv header, 2 bytes (0x2)" "<= Recv data, 15 bytes (0xf)" "0000: hello over tls." \
  "* Connection #0 to host 127.0.0.1:$http left intact"
file_lacks "  and no line of -v" "$trace" "> GET"
if [ -s "$work/stderr" ]; then
  echo "FAIL   and nothing on the standard error"
  sed 's/^/     /' "$work/stderr"
  fail=1
else
  echo "ok     and nothing on the standard error"
fi
check "  of a chunked body" 0 "hello chunks" -sS --trace-ascii "$trace" \
  "http://127.0.0.1:$http/two-chunks"
file_order "  has the chunks as they came" "$trace" "<= Recv data, 39 bytes (0x27)" "0000: 6" \
  "0003: hello " "000b: 7" "000e: chunks." "0017: 0" "001a: X-Sum: 13" "0025: "
file_lacks "  and no header for the trailer" "$trace" "<= Recv header, 11 bytes"
check "  and -v" 0 "hello chunks" -sv "http://127.0.0.1:$http/two-chunks"
stderr_lacks "  shows no line for the trailer of HTTP/1, as libcurl" "< X-Sum"
check "  of a body that goes" 0 "hello" -sS --trace-ascii "$trace" -d hello \
  "http://127.0.0.1:$http/echo-body"
file_order "  dumps it after the head" "$trace" "=> Send header, " "=> Send data, 5 bytes (0x5)" \
  "0000: hello" "* upload completely sent off: 5 bytes" "<= Recv data, 5 bytes (0x5)"
check "  over TLS" 0 "hello over tls" -sS --cacert "$certs/ca.pem" --trace-ascii "$trace" \
  "https://localhost:$https/"
file_order "  dumps the TLS messages" "$trace" "=> Send SSL data, 5 bytes (0x5)" \
  "* TLSv1.3 (OUT), TLS handshake, Client hello (1):" "=> Send SSL data, " \
  "<= Recv SSL data, 5 bytes (0x5)" "* TLSv1.3 (IN), TLS handshake, Server hello (2):" \
  "* SSL connection using TLSv1.3" "=> Send header, " \
  "<= Recv header, 17 bytes (0x11)" "<= Recv SSL data, 1 bytes (0x1)" \
  "<= Recv data, 15 bytes (0xf)"
check "--trace" 0 "hello over tls" -sS --trace "$trace" "http://127.0.0.1:$http/"
file_order "  dumps in hex" "$trace" "=> Send header, " \
  "0000: 47 45 54 20 2f 20 48 54 54 50 2f 31 2e 31 0d 0a GET / HTTP/1.1.." \
  "<= Recv data, 15 bytes (0xf)" \
  "0000: 68 65 6c 6c 6f 20 6f 76 65 72 20 74 6c 73 0a    hello over tls."
"$curl" -s --trace-ascii - "http://127.0.0.1:$http/" > "$work/trace-out" 2> "$work/stderr"
file_order "--trace-ascii - writes to standard output" "$work/trace-out" "=> Send header, " \
  "<= Recv data, 15 bytes (0xf)" "hello over tls"
"$curl" -s --trace-ascii - "http://127.0.0.1:$http/two-chunks" > "$work/trace-out" \
  2> "$work/stderr"
file_order "  a read of chunks before the body it holds" "$work/trace-out" \
  "<= Recv data, 39 bytes (0x27)" "0025: " "hello chunks"
check "--trace-ascii % writes to standard error" 0 "hello over tls" -s --trace-ascii % \
  "http://127.0.0.1:$http/"
stderr_order "  the dump" "=> Send header, " "<= Recv data, 15 bytes (0xf)"
check "--trace-ascii with --trace-ids" 0 "hello over tls" -s --trace-ids --trace-ascii % \
  "http://127.0.0.1:$http/"
stderr_order "  has the ids before each part" "[0-0] *   Trying 127.0.0.1:$http..." \
  "[0-0] => Send header, " "0000: GET / HTTP/1.1"
check "--trace-ascii with --trace-time" 0 "hello over tls" -s --trace-time --trace-ascii "$trace" \
  "http://127.0.0.1:$http/"
file_match "  has the time before each part" "$trace" \
  '^[0-2][0-9]:[0-5][0-9]:[0-6][0-9]\.[0-9]{6} => Send header, [0-9]+ bytes \(0x[0-9a-f]+\)$'
check "-v with --trace-time" 0 "hello over tls" -s -v --trace-time "http://127.0.0.1:$http/"
file_match "  has the time before each line" "$work/stderr" \
  '^[0-2][0-9]:[0-5][0-9]:[0-6][0-9]\.[0-9]{6} > GET / HTTP/1\.1'
check "  but not before it, which turns it off" 0 "hello over tls" -s --trace-time -v \
  "http://127.0.0.1:$http/"
file_match "  the same" "$work/stderr" '^> GET / HTTP/1\.1'
check "  unless --trace-config turned it on" 0 "hello over tls" -s --trace-config time -v \
  "http://127.0.0.1:$http/"
file_match "  the same" "$work/stderr" '^[0-2][0-9]:[0-5][0-9]:[0-6][0-9]\.[0-9]{6} > GET / '
check "-vv shows the times and the ids" 0 "hello over tls" -s -vv "http://127.0.0.1:$http/"
file_match "  the same" "$work/stderr" \
  '^[0-2][0-9]:[0-5][0-9]:[0-6][0-9]\.[0-9]{6} \[0-0\] > GET / HTTP/1\.1'
check "  and -vvv the dump" 0 "hello over tls" -s -vvv "http://127.0.0.1:$http/"
file_match "  the same" "$work/stderr" \
  '^[0-2][0-9]:[0-5][0-9]:[0-6][0-9]\.[0-9]{6} \[0-0\] => Send header, '
rm -f "$trace"
check "-v after --trace-ascii" 0 "hello over tls" --trace-ascii "$trace" -v \
  "http://127.0.0.1:$http/"
stderr_order "  takes its place, with curl's warning" \
  "Warning: -v, --verbose overrides an earlier trace option" "> GET / HTTP/1.1"
if [ -e "$trace" ]; then
  echo "FAIL   and makes no file"
  fail=1
else
  echo "ok     and makes no file"
fi
check "--trace after -v" 0 "hello over tls" -v --trace "$trace" "http://127.0.0.1:$http/"
stderr_has "  warns" "Warning: --trace overrides an earlier trace/verbose option"
stderr_lacks "  and shows no line of -v" "> GET"
check "--trace-ascii after --trace" 0 "hello over tls" --trace "$trace" --trace-ascii "$trace" \
  "http://127.0.0.1:$http/"
stderr_has "  warns" "Warning: --trace-ascii overrides an earlier trace/verbose option"
rm -f "$trace"
check "--no-verbose after --trace-ascii" 0 "hello over tls" -s --trace-ascii "$trace" \
  --no-verbose "http://127.0.0.1:$http/"
if [ -e "$trace" ]; then
  echo "FAIL   turns it off"
  fail=1
else
  echo "ok     turns it off"
fi

# The parts of curl's trace, which --trace-config names and -vv and on turn on: `* [NAME] text`
# lines among those of -v, at the steps where curl writes them.
check "-vv shows the protocol parts" 0 "hello over tls" -s -vv "http://127.0.0.1:$http/"
stderr_order "  the setup" "[SETUP] happy eyeballing to origin 127.0.0.1:$http" \
  "Trying 127.0.0.1:$http..." "[SETUP] query ALPN" "[SETUP] using HTTP/1.x" "> GET / HTTP/1.1"
check "  -vvv the reads and the writes" 0 "hello over tls" -s -vvv "http://127.0.0.1:$http/"
stderr_has "  the same" "[WRITE] client_write(type=1, len=15) -> 0"
check "  and -vvvv the network" 0 "hello over tls" -s -vvvv "http://127.0.0.1:$http/"
stderr_has "  the same" "[TCP] connected on fd="
check "-v shows none of them" 0 "hello over tls" -s -v "http://127.0.0.1:$http/"
stderr_lacks "  the same" "[SETUP]"
check "--trace-config without -v shows nothing" 0 "hello over tls" -s --trace-config all \
  "http://127.0.0.1:$http/"
stderr_lacks "  the same" "[SETUP]"
check "--trace-config tcp" 0 "hello over tls" -s -v --trace-config tcp "http://127.0.0.1:$http/"
stderr_order "  the socket" "Trying 127.0.0.1:$http..." "[TCP] cf_socket_open() -> 0, fd=" \
  "[TCP] local address 127.0.0.1 port " "[TCP] connected on fd=" "[TCP] send(len=" \
  "> GET / HTTP/1.1" "[TCP] recv(len=102400) -> 0, " "< HTTP/1.1 200 OK"
stderr_lacks "  and no other part" "[SETUP]"
check "  and -tcp after it" 0 "hello over tls" -s -v --trace-config tcp,-tcp \
  "http://127.0.0.1:$http/"
stderr_lacks "  turns it off" "[TCP]"
check "--trace-config unix" 0 "hello over tls" -s -v --trace-config unix,setup \
  --unix-socket "$usock" "http://localhost/"
stderr_order "  the socket" "[SETUP] happy eyeballing to origin $usock:0" \
  "[UNIX] cf_socket_open() -> 0, fd=" "[UNIX] local address  port 0" "[UNIX] connected on fd=" \
  "[SETUP] using HTTP/1.x" "[UNIX] send(len=" "[UNIX] recv(len=102400) -> 0, "
check "--trace-config ssl,https-connect,setup" 0 "hello over tls" -s -v --cacert "$certs/ca.pem" \
  --trace-config ssl,https-connect,setup "https://localhost:$https/"
stderr_order "  the TLS connection" "[HTTPS-CONNECT] connect, init" \
  "[HTTPS-CONNECT] 1st attempt uses h2 from wanted versions" \
  "[SETUP] happy eyeballing to origin localhost:$https" "[SETUP] added SSL filter for origin" \
  "[SSL] cf_connect()" "[SSL] ossl_connect, step1" "[SSL] ossl_connect, step2" \
  "[SSL] SSL_connect() -> want recv" "[SSL] ossl_connect, step3" "[SSL] ossl_connect, done" \
  "[SSL] cf_connect() -> 0, done=1" "[SETUP] query ALPN" "[SSL] query ALPN: returning '(nil)'" \
  "[SETUP] using HTTP/1.x" "[HTTPS-CONNECT] connect -> 0, done=1" "> GET / HTTP/1.1" \
  "[SSL] ossl_recv(len="
check "  with --http1.1" 0 "hello over tls" -s -v --cacert "$certs/ca.pem" --http1.1 \
  --trace-config https-connect "https://localhost:$https/"
stderr_has "  the same" "[HTTPS-CONNECT] 1st attempt uses h1 from wanted versions"
check "--trace-config proxy,setup through a tunnel" 0 "hello over tls" -s -v \
  --cacert "$certs/ca.pem" --trace-config proxy,setup -x "http://127.0.0.1:$proxy" \
  "https://localhost:$https/"
stderr_order "  the tunnel" "[SETUP] happy eyeballing to proxy 127.0.0.1:$proxy" \
  "Trying 127.0.0.1:$proxy..." "[SETUP] added HTTP proxy tunnel filter" "[HTTP-PROXY] CONNECT" \
  "CONNECT: no ALPN negotiated" "[HTTP-PROXY] installing subfilter for HTTP/1.1" \
  "[H1-PROXY] connect" "[H1-PROXY] CONNECT start" \
  "Establishing HTTP proxy tunnel to localhost:$https" "[H1-PROXY] new tunnel state 'connect'" \
  "[H1-PROXY] CONNECT send" "> CONNECT localhost:$https HTTP/1.1" \
  "[H1-PROXY] new tunnel state 'receive'" "[H1-PROXY] CONNECT receive" "< HTTP/1.1 200" \
  "[H1-PROXY] CONNECT HTTP status 200" "[H1-PROXY] new tunnel state 'response'" \
  "[H1-PROXY] CONNECT response" "[H1-PROXY] new tunnel state 'established'" \
  "CONNECT phase completed for HTTP proxy" "[SETUP] added SSL filter for origin" \
  "[SETUP] using HTTP/1.x"
check "  and through an HTTPS proxy" 0 "hello over tls" -s -v --cacert "$certs/ca.pem" \
  --proxy-cacert "$certs/ca.pem" --trace-config ssl,ssl-proxy,setup \
  -x "https://localhost:$tlsproxy" "https://localhost:$https/"
stderr_order "  the TLS of the proxy and in its tunnel" \
  "[SETUP] happy eyeballing to proxy localhost:$tlsproxy" \
  "[SETUP] added SSL filter for HTTP proxy" "[SETUP] added HTTP proxy tunnel filter" \
  "[SSL-PROXY] cf_connect()" "[SSL-PROXY] ossl_connect, step1" "[SSL-PROXY] ossl_connect, done" \
  "[SSL-PROXY] cf_connect() -> 0, done=1" "[SSL-PROXY] query ALPN" \
  "[SSL-PROXY] query ALPN: returning '(nil)'" "CONNECT: no ALPN negotiated" \
  "[SETUP] added SSL filter for origin" "[SSL] cf_connect()" "[SSL] ossl_connect, done" \
  "[SSL] cf_connect() -> 0, done=1" "[SETUP] query ALPN" "[SSL] query ALPN: returning '(nil)'" \
  "[SETUP] using HTTP/1.x"
# The proxy takes only CONNECT, and answers 405 to a request that it would forward.
check "  and to HTTP through an HTTPS proxy" 0 "405" -s -v -o /dev/null -w '%{http_code}' \
  --proxy-cacert "$certs/ca.pem" --trace-config ssl-proxy,setup -x "https://localhost:$tlsproxy" \
  "http://127.0.0.1:$http/"
stderr_order "  the same" "[SETUP] added SSL filter for origin" "[SETUP] query ALPN" \
  "[SSL-PROXY] query ALPN: returning '(nil)'" "[SETUP] using HTTP/1.x"
check "--trace-config socks,setup over SOCKS5" 0 "hello over tls" -s -v \
  --trace-config socks,setup --socks5 "127.0.0.1:$socks" "http://127.0.0.1:$http/"
stderr_order "  the handshake" "[SETUP] happy eyeballing to origin 127.0.0.1:$socks" \
  "Trying 127.0.0.1:$socks..." "[SETUP] added SOCKS filter to 127.0.0.1:$http" \
  "[SOCKS] SOCKS5: connecting to 127.0.0.1:$http" \
  "[SOCKS] SOCKS5 connect to 127.0.0.1:$http (locally resolved)" \
  "[SOCKS] SOCKS5 request granted." "Opened SOCKS connection"
check "  and SOCKS5 with the name" 0 "hello over tls" -s -v --trace-config socks \
  --socks5-hostname "127.0.0.1:$socks" "http://localhost:$http/"
stderr_has "  the same" "[SOCKS] SOCKS5 connect to localhost:$http (remotely resolved)"
check "  and SOCKS4" 0 "hello over tls" -s -v --trace-config socks --socks4 "127.0.0.1:$socks" \
  "http://127.0.0.1:$http/"
stderr_order "  the same" "[SOCKS] SOCKS4 connecting to 127.0.0.1:$http" \
  "[SOCKS] SOCKS4 connect to IPv4 127.0.0.1 (locally resolved)" "[SOCKS] SOCKS4 request granted."
check "  and SOCKS4a" 0 "hello over tls" -s -v --trace-config socks --socks4a "127.0.0.1:$socks" \
  "http://localhost:$http/"
stderr_order "  the same" "[SOCKS] SOCKS4a connecting to localhost:$http" \
  "[SOCKS] SOCKS4a request granted."
check "--trace-config setup with --haproxy-protocol" 0 \
  "PROXY TCP4 127.0.0.1 127.0.0.1 N $haproxy" -s -v --cacert "$certs/ca.pem" \
  --trace-config setup --haproxy-protocol "https://localhost:$haproxy/haproxy"
stderr_order "  the filters" "[SETUP] happy eyeballing to origin localhost:$haproxy" \
  "[SETUP] added HAPROXY filter" "[SETUP] added SSL filter for origin"
check "--trace-config read,write" 0 "hello" -s -v --trace-config read,write -d hello \
  "http://127.0.0.1:$http/echo-body"
stderr_order "  the body that goes and the response" "[READ] client_read(len=" \
  "[WRITE] client_write(type=c, len=17) -> 0" "[WRITE] client_write(type=4, len=2) -> 0" \
  "[WRITE] client_write(type=1, len=5) -> 0"
stderr_has "  all of the body in one read" ", nread=5, eos=1"

# The TCP options of libcurl, in its order: TCP_NODELAY, then keepalive after 60 seconds, every
# 60 seconds, 9 times.
sockopts "TCP_NODELAY and keepalive by default" \
  "TCP_NODELAY=1 SO_KEEPALIVE=1 TCP_KEEPIDLE=60 TCP_KEEPINTVL=60 TCP_KEEPCNT=9" \
  -s "http://127.0.0.1:$http/"
sockopts "--keepalive-time, --keepalive-cnt and --no-tcp-nodelay" \
  "SO_KEEPALIVE=1 TCP_KEEPIDLE=17 TCP_KEEPINTVL=17 TCP_KEEPCNT=3" \
  -s --keepalive-time 17 --keepalive-cnt 3 --no-tcp-nodelay "http://127.0.0.1:$http/"
sockopts "--no-keepalive" "TCP_NODELAY=1" -s --no-keepalive "http://127.0.0.1:$http/"
# --resolve, because curl also tries ::1 for localhost, which sets the options on a second
# socket.
sockopts "the same options over TLS" \
  "TCP_NODELAY=1 SO_KEEPALIVE=1 TCP_KEEPIDLE=60 TCP_KEEPINTVL=60 TCP_KEEPCNT=9" \
  -s --cacert "$certs/ca.pem" --resolve "localhost:$https:127.0.0.1" "https://localhost:$https/"
# --ip-tos and --vlan-priority: curl sets them in its socket option callback, after its own
# options and before the connect. securl sets them after the connect, in the same order.
sockopts "--ip-tos and --vlan-priority after the TCP options" \
  "TCP_NODELAY=1 SO_KEEPALIVE=1 TCP_KEEPIDLE=60 TCP_KEEPINTVL=60 TCP_KEEPCNT=9 IP_TOS=184 SO_PRIORITY=3" \
  -s --ip-tos EF --vlan-priority 3 "http://127.0.0.1:$http/"
sockopts "  a number for --ip-tos" "TCP_NODELAY=1 IP_TOS=8" \
  -s --no-keepalive --ip-tos 8 "http://127.0.0.1:$http/"
sockopts "  0 sets neither" "TCP_NODELAY=1" \
  -s --no-keepalive --ip-tos CS0 --vlan-priority 0 "http://127.0.0.1:$http/"
sockopts "  a Unix socket gets the priority alone" "SO_PRIORITY=3" \
  -s --ip-tos EF --vlan-priority 3 --unix-socket "$usock" "http://example.com/"
# Without CAP_NET_ADMIN, Linux refuses a priority above 6, and curl warns. macOS has no
# priority, and there curl sets none and does not warn.
if [ "$(uname -s)" = Darwin ]; then
  check "--vlan-priority 7 on macOS" 0 "hello over tls" -v --no-progress-meter \
    --vlan-priority 7 "http://127.0.0.1:$http/"
  stderr_lacks "  sets nothing, with no warning" "Warning"
elif [ "$(id -u)" -ne 0 ]; then
  check "--vlan-priority 7 without CAP_NET_ADMIN" 0 "hello over tls" -v --no-progress-meter \
    --vlan-priority 7 "http://127.0.0.1:$http/"
  stderr_order "  warns after the try and before the connection" "Trying 127.0.0.1:$http..." \
    "Warning: VLAN priority 7 failed with errno 1: Operation not permitted" \
    "Established connection to 127.0.0.1 (127.0.0.1 port $http)"
  check "  once for a connection used twice" 0 "hello over tls
hello over tls" --no-progress-meter --vlan-priority 7 "http://127.0.0.1:$http/" \
    "http://127.0.0.1:$http/"
  if [ "$(grep -c "^Warning: VLAN priority 7" "$work/stderr")" -eq 1 ]; then
    echo "ok     one warning"
  else
    echo "FAIL   not one warning:"
    sed 's/^/     /' "$work/stderr"
    fail=1
  fi
  check "  and none with -s" 0 "hello over tls" -s --vlan-priority 7 "http://127.0.0.1:$http/"
  stderr_lacks "  no warning" "Warning"
fi
"$curl" -s --ip-tos EF --libcurl "$work/libcurl.c" -o /dev/null "http://127.0.0.1:$http/"
file_order "--libcurl names the socket option callback, as curl" "$work/libcurl.c" \
  "CURLOPT_STDERR was set to an object pointer" \
  "CURLOPT_SOCKOPTFUNCTION was set to a function pointer" \
  "CURLOPT_SOCKOPTDATA was set to an object pointer"
check "--ip-tos with a name in lower case" 2 "" -sS --ip-tos ef "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "curl: option --ip-tos: expected a proper numerical parameter"
check "--vlan-priority 8" 2 "" -sS --vlan-priority 8 "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "curl: option --vlan-priority: too large number"

# --unix-socket: the request names the host of the URL, and goes to the socket file. A proxy,
# --connect-to and --resolve do not apply to it, as in curl.
check "HTTP over a Unix socket" 0 "example.com" -sS --unix-socket "$usock" \
  "http://example.com/host"
check "  with the port of the URL in Host" 0 "example.com:8080" -sS --unix-socket "$usock" \
  "http://example.com:8080/host"
check "  and no proxy" 0 "example.com" -sS --unix-socket "$usock" -x "127.0.0.1:$mute" \
  "http://example.com/host"
curl_env="http_proxy=http://127.0.0.1:$mute"
check "  nor one from the environment" 0 "example.com" -sS --unix-socket "$usock" \
  "http://example.com/host"
curl_env=
check "  nor --connect-to" 0 "example.com" -sS --unix-socket "$usock" \
  --connect-to "example.com:80:127.0.0.1:1" "http://example.com/host"
check "HTTPS over a Unix socket" 0 "hello over tls" -sS --cacert "$certs/ca.pem" \
  --unix-socket "$usocks" "https://localhost/"
check "  checks the name of the URL in the certificate" 60 "" -sS --cacert "$certs/ca.pem" \
  --unix-socket "$usocks" "https://example.com/"
check "-m stops a stalled body over a Unix socket" 28 "" -sS -m 1 -o "$work/stalled" \
  --unix-socket "$usock" "http://example.com/stall"
check "a socket file with no server" 7 "" -sS --unix-socket "$work/no-such.sock" \
  "http://example.com/"
stderr_has "  with curl's message" \
  "curl: (7) Failed to connect to example.com:80 over unix://$work/no-such.sock after "
long=/tmp/$(printf '%0120d' 0)
check "a socket path longer than 107 bytes" 6 "" -sS --unix-socket "$long" "http://example.com/"
stderr_has "  with curl's message" "curl: (6) Unix socket path too long: '$long'"
check "a blank --unix-socket" 2 "" -sS --unix-socket "" "http://example.com/"
rm -f "$work/-x"
check "a file name that looks like an option" 0 "" --unix-socket "$usock" --output-dir "$work" \
  -o -x "http://example.com/host"
stderr_has "  gets curl's warning" "Warning: The filename argument '-x' looks like a flag."
if [ "$(cat "$work/-x" 2>/dev/null)" = "example.com" ]; then
  echo "ok     and is still the name of the file"
else
  echo "FAIL   no file $work/-x with the body"
  fail=1
fi
sockopts "a Unix socket gets no TCP options" "" -s --unix-socket "$usock" "http://example.com/"
# A SOCKS proxy on the host localhost with a path is the Unix-domain socket at that path.
: > "$work/proxy.log"
check "SOCKS5h on a Unix socket" 0 "hello over tls" -sS -x "socks5h://localhost$usocks5" \
  "http://localhost:$http/"
logged "  gets the name" "SOCKS5 atyp=3 localhost:$http user="
check "  and --socks5 with HTTPS" 0 "hello over tls" -sS --cacert "$certs/ca.pem" \
  --socks5 "localhost$usocks5" "https://127.0.0.1:$https/"
check "a SOCKS socket file with no server" 7 "" -sS -x "socks5h://localhost$work/no-such.sock" \
  "http://localhost:$http/"
stderr_has "  with curl's message" \
  "curl: (7) Failed to connect to localhost:$http over proxy $work/no-such.sock after "

# --stderr: what would go to standard error goes to the file from that option on, or to
# standard output with `-`.
# file_is NAME FILE TEXT: FILE holds exactly TEXT.
file_is() {
  if [ "$(cat "$2" 2>/dev/null)" = "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: '$2' holds '$(cat "$2" 2>/dev/null)' (want '$3')"
    fail=1
  fi
}
echo old > "$work/stderr.txt"
check "--stderr FILE" 1 "" -sS --stderr "$work/stderr.txt" "hej://moo"
file_is "  gets the error, in place of what the file held" "$work/stderr.txt" \
  'curl: (1) Protocol "hej" not supported'
check "--stderr - sends it to standard output" 1 'curl: (1) Protocol "hej" not supported' \
  -sS --stderr - "hej://moo"
check "-w %{stderr} with --stderr" 0 "" -s --stderr "$work/stderr.txt" -o /dev/null \
  -w '%{stderr}%{http_code}' "http://127.0.0.1:$http/"
file_is "  writes to the file" "$work/stderr.txt" "200"
check "-v with --stderr" 0 "hello over tls" -s -v --stderr "$work/stderr.txt" \
  "http://127.0.0.1:$http/"
if grep -q "^> GET / HTTP/1.1" "$work/stderr.txt"; then
  echo "ok     writes the request to the file"
else
  echo "FAIL   no request in $work/stderr.txt"
  fail=1
fi
check "a warning before --stderr stays on standard error" 1 "" --unix-socket -a \
  --stderr "$work/stderr.txt" -o -b "hej://moo"
stderr_has "  where it was" "Warning: The filename argument '-a' looks like a flag."
file_is "  and the ones after it go to the file" "$work/stderr.txt" \
  "$(printf '%s\n%s' "Warning: The filename argument '-b' looks like a flag." \
    'curl: (1) Protocol "hej" not supported')"
check "a --stderr file that does not open" 1 "" -S --stderr "/no-such-dir/x" "hej://moo"
stderr_has "  gets curl's warning" "Warning: Warning: Failed to open /no-such-dir/x"
printf 'stderr = "%s"\nurl = "hej://moo"\n' "$work/stderr.txt" > "$work/stderr.cfg"
check "--stderr in a config file" 1 "" -K "$work/stderr.cfg"
file_is "  works too" "$work/stderr.txt" 'curl: (1) Protocol "hej" not supported'
# The config file of the user, as curl finds it: $CURL_HOME/.curlrc, $XDG_CONFIG_HOME/curlrc,
# ~/.curlrc, then .config/curlrc in $CURL_HOME and ~ when XDG_CONFIG_HOME is not set.
rc=$work/rc
hello="hello over tls"
mkdir -p "$rc/a" "$rc/b" "$rc/x" "$rc/c/.config" "$rc/u" "$rc/bad" "$rc/none"
printf '# a comment\nwrite-out = "rc:a"\n' > "$rc/a/.curlrc"
printf -- '-w rc:b\n' > "$rc/b/.curlrc"
printf 'write-out = "rc:xdg"\n' > "$rc/x/curlrc"
printf 'write-out = "rc:config"\n' > "$rc/c/.config/curlrc"
printf 'url = "http://127.0.0.1:%s/"\nwrite-out = "rc:url"\n' "$http" > "$rc/u/.curlrc"
printf 'write-out = "rc:bad"\n--no-such-option\nsilent\n' > "$rc/bad/.curlrc"
curl_env="HOME=$rc/a"
check "~/.curlrc" 0 "$hello
rc:a" -sS "http://127.0.0.1:$http/"
check "  not with -q first" 0 "hello over tls" -q -sS "http://127.0.0.1:$http/"
check "  nor with --disable first" 0 "hello over tls" --disable -sS "http://127.0.0.1:$http/"
check "  but with -q later on" 0 "$hello
rc:a" -sS -q "http://127.0.0.1:$http/"
check "  and the command line wins" 0 "$hello
rc:cmd" -sS -w rc:cmd \
  "http://127.0.0.1:$http/"
curl_env="COLUMNS=1000 HOME=$rc/a"
check "  -v says so" 0 "rc:a" -v -o /dev/null "http://127.0.0.1:$http/"
stderr_has "  with curl's note" "Note: Read config file from '$rc/a/.curlrc'"
check "  and -s says nothing" 0 "rc:a" -v -s -o /dev/null "http://127.0.0.1:$http/"
stderr_lacks "  of it" "Note: Read config file"
curl_env="HOME=$rc/a CURL_HOME=$rc/b"
check "\$CURL_HOME/.curlrc first" 0 "$hello
rc:b" -sS "http://127.0.0.1:$http/"
curl_env="HOME=$rc/a XDG_CONFIG_HOME=$rc/x"
check "\$XDG_CONFIG_HOME/curlrc before ~/.curlrc" 0 "$hello
rc:xdg" -sS \
  "http://127.0.0.1:$http/"
curl_env="HOME=$rc/c"
check "~/.config/curlrc" 0 "$hello
rc:config" -sS "http://127.0.0.1:$http/"
curl_env="HOME=$rc/none CURL_HOME=$rc/c"
check "  and \$CURL_HOME/.config/curlrc" 0 "$hello
rc:config" -sS \
  "http://127.0.0.1:$http/"
curl_env="HOME=$rc/c XDG_CONFIG_HOME=$rc/none"
check "  but not with XDG_CONFIG_HOME set" 0 "hello over tls" -sS "http://127.0.0.1:$http/"
curl_env="HOME=$rc/u"
check "a URL in it is enough with no arguments" 0 "$hello
rc:url"
curl_env="HOME=$rc/none"
check "no arguments and no URL" 2 ""
file_is "  says what curl says" "$work/stderr" "curl: try 'curl --help' for more information"
curl_env="COLUMNS=1000 HOME=$rc/bad"
check "an unknown option in it stops the file, not the run" 0 "$hello
rc:bad" -S \
  "http://127.0.0.1:$http/"
stderr_has "  with curl's error" \
  "curl: $rc/bad/.curlrc:2 config file option '--no-such-option' is unknown"
curl_env=
# Connection reuse: a connection stays open after a transfer, and a later request for the same
# place uses it, as in curl. %{num_connects} counts the new connections of each transfer.
nc='%{num_connects}\n'
two() {
  printf '%s\n%s' "$1" "$2"
}
check "reuse: a later --next group to the same server" 0 "$(two 1 0)" -s -o /dev/null \
  -w "$nc" "http://127.0.0.1:$http/" --next -o /dev/null -w "$nc" "http://127.0.0.1:$http/"
check "reuse: two URLs of one group" 0 "$(two 1 0)" -s -o /dev/null -o /dev/null -w "$nc" \
  "http://127.0.0.1:$http/" "http://127.0.0.1:$http/"
check "reuse: a redirect to the same server" 0 "1" -s -L -o /dev/null -w "$nc" \
  "http://127.0.0.1:$http/to-host"
check "reuse: HTTPS" 0 "$(two 1 0)" -s -k -o /dev/null -w "$nc" "https://localhost:$https/" \
  --next -k -o /dev/null -w "$nc" "https://localhost:$https/"
check "reuse: other credentials of the server" 0 "$(two 1 0)" -s -u a:b -o /dev/null -w "$nc" \
  "http://127.0.0.1:$http/" --next -u c:d -o /dev/null -w "$nc" "http://127.0.0.1:$http/"
check "reuse: the host name in another case" 0 "$(two 1 0)" -s -o /dev/null -w "$nc" \
  "http://LOCALHOST:$http/" --next -o /dev/null -w "$nc" "http://localhost:$http/"
check "reuse: a CONNECT tunnel" 0 "$(two 1 0)" -s -k -x "http://127.0.0.1:$proxy" \
  -o /dev/null -w "$nc" "https://localhost:$https/" --next -k -x "http://127.0.0.1:$proxy" \
  -o /dev/null -w "$nc" "https://localhost:$https/"
check "reuse: a Unix-domain socket" 0 "$(two 1 0)" -s --unix-socket "$usock" -o /dev/null \
  -w "$nc" "http://x/" --next --unix-socket "$usock" -o /dev/null -w "$nc" "http://x/"
check "no reuse: another host name for the same server" 0 "$(two 1 1)" -s -o /dev/null \
  -w "$nc" "http://localhost:$http/" --next -o /dev/null -w "$nc" "http://127.0.0.1:$http/"
check "no reuse: other TLS settings" 0 "$(two 1 1)" -s -k -o /dev/null -w "$nc" \
  "https://localhost:$https/" --next --cacert "$certs/ca.pem" -o /dev/null -w "$nc" \
  "https://localhost:$https/"
# CVE-2022-27782: a connection made for one range of TLS versions does not serve another.
check "no reuse: another range of TLS versions" 0 "$(two 1 1)" -s --cacert "$certs/ca.pem" \
  -o /dev/null -w "$nc" "https://localhost:$https/" --next --tls-max 1.2 \
  --cacert "$certs/ca.pem" -o /dev/null -w "$nc" "https://localhost:$https/"
check "  and --tlsv1.3 refuses a TLS 1.2 connection that is open" 35 "TLSv1.2" -s \
  --cacert "$certs/ca.pem" "https://localhost:$tls12/tls-version" --next --tlsv1.3 \
  --cacert "$certs/ca.pem" "https://localhost:$tls12/tls-version"
check "no reuse: other credentials of the proxy" 0 "$(two 1 1)" -s -k \
  -x "http://127.0.0.1:$proxy" -U a:b -o /dev/null -w "$nc" "https://localhost:$https/" \
  --next -k -x "http://127.0.0.1:$proxy" -U c:d -o /dev/null -w "$nc" "https://localhost:$https/"
check "no reuse: --connect-to and then none" 0 "$(two 1 1)" -s \
  --connect-to "a.test:$http:127.0.0.1:$http" -o /dev/null -w "$nc" "http://a.test:$http/" \
  --next --resolve "a.test:$http:127.0.0.1" -o /dev/null -w "$nc" "http://a.test:$http/"
check "no reuse: a Unix-domain socket and then TCP" 0 "$(two 1 1)" -s --unix-socket "$usock" \
  -o /dev/null -w "$nc" "http://127.0.0.1:$http/" --next -o /dev/null -w "$nc" \
  "http://127.0.0.1:$http/"
check "no reuse: after Connection: close" 0 "$(two 1 1)" -s -o /dev/null -w "$nc" \
  "http://127.0.0.1:$http/close-cut" --next -o /dev/null -w "$nc" "http://127.0.0.1:$http/"
# /linger closes the connection after 0.3 seconds, during the second transfer, which waits for
# the mute server for a second. The third finds the connection closed and opens a new one.
check "no reuse: a connection that the server closed" 0 "$(two 1 1)" -s -o /dev/null \
  -w "$nc" "http://127.0.0.1:$http/linger" --next -m 1 -o /dev/null "http://127.0.0.1:$mute/" \
  --next -o /dev/null -w "$nc" "http://127.0.0.1:$http/"
# As libcurl, the check of an idle TLS connection reads nothing, so OpenSSL sends no alert of
# its own when the server closed it.
check "no reuse: a TLS connection that the server closed" 0 "$(two 1 1)" -s -v -k \
  -H 'Connection: close' -o /dev/null -w "$nc" "https://localhost:$https/" --next -k \
  -o /dev/null -w "$nc" "https://localhost:$https/"
stderr_has "  with curl's line" "Connection 0 seems to be dead, terminating"
stderr_lacks "  and no alert" "TLS alert"
# After /die-next, the server closes the connection at the next request, with no response. As
# curl, securl sends the request again on a new connection.
check "a reused connection that dies is tried again" 0 "$(two 1 1)" -s -v -o /dev/null \
  -w "$nc" "http://127.0.0.1:$http/die-next" --next -o /dev/null -w "$nc" \
  "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "Connection died, retrying a fresh connect (retry count: 1)"
# Where the credentials and the cookies of the user go. /secrets shows the Authorization and
# Cookie headers that arrive, and /to?URL redirects to URL. The credentials of -u, the cookies
# of -b and the Authorization and Cookie headers of -H go only to the scheme, host and port of
# the first URL, unless --location-trusted. The credentials that a URL holds go only to the
# origin of that URL, with the request for it, as in curl 8.23.
to="http://127.0.0.1:$http/to?"
here_s="http://127.0.0.1:$http/secrets"
other_host="http://localhost:$http/secrets"
other_port="https://127.0.0.1:$https/secrets"
sent="auth=Basic YTpi cookie=c=1"
none="auth= cookie="
check "credentials: go to the server" 0 "$sent" -s -u a:b -b c=1 "$here_s"
# --disallow-username-in-url refuses any user part, even one with only a password (#65).
check "credentials: --disallow-username-in-url and only a password" 67 "" -s \
  --disallow-username-in-url "http://:secret@127.0.0.1:$http/secrets"
check "  and an empty user part" 67 "" -s --disallow-username-in-url \
  "http://@127.0.0.1:$http/secrets"
# -: (--next) ends a word of short options, as in curl: the letters after it, here u, would
# give the credentials to the URL before it (#68). The word after it is then a URL.
check "credentials: -: in a word of short options" 3 "$none" -s "$here_s" -:u a:b
# -u or -U with no password asks for it, as curl's getpass_r: on the terminal with the echo off,
# or on standard input when there is no terminal. setsid runs securl with no terminal.
# asks NAME EXPECTED_STDOUT INPUT CURL_ARGUMENTS...: as check, with INPUT on standard input.
asks() {
  name=$1
  want_out=$2
  input=$3
  shift 3
  out=$(printf '%s' "$input" | setsid -w timeout 20 "$curl" "$@" 2> "$work/stderr")
  got=$?
  if [ "$got" -ne 0 ] || [ "$out" != "$want_out" ]; then
    echo "FAIL $name: exit $got (want 0), output '$out' (want '$want_out')"
    sed 's/^/     stderr: /' "$work/stderr"
    fail=1
  else
    echo "ok   $name"
  fi
}
if command -v setsid > /dev/null 2>&1; then
  asks "-u with no password asks for it" "auth=Basic YWxpY2U6c2VjcmV0 cookie=" 'secret
' -sS -u alice "$here_s"
  file_is "  as curl asks" "$work/stderr" "Enter host password for user 'alice':"
  asks "  and -U for the proxy's" "hello over tls" 'secret
' -sS -U bob -x "http://127.0.0.1:$proxy" --cacert "$certs/ca.pem" "https://localhost:$https/"
  file_is "  as curl asks" "$work/stderr" "Enter proxy password for user 'bob':"
  asks "  in each group, which it names" "$(two "auth=Basic YWxpY2U6c2VjcmV0 cookie=" \
    "auth=Basic Ym9iOg== cookie=")" 'secret
' -sS -u alice "$here_s" --next -u bob "$here_s"
  file_is "  as curl asks" "$work/stderr" "$(two "Enter host password for user 'alice' on URL #1:" \
    "Enter host password for user 'bob' on URL #2:")"
  asks "  but not with a : after the user" "auth=Basic YWxpY2U6 cookie=" 'secret
' -sS -u alice: "$here_s"
  file_is "  so it asks nothing" "$work/stderr" ""
else
  echo "skip   -u with no password: no setsid"
fi
check "credentials: a redirect on the same server keeps them" 0 "$sent" -s -L -u a:b -b c=1 \
  "$to$here_s"
check "credentials: not after a redirect to another host" 0 "$none" -s -L -u a:b -b c=1 \
  "$to$other_host"
check "credentials: not after a redirect to another scheme and port" 0 "$none" -s -k -L \
  -u a:b -b c=1 "$to$other_port"
check "credentials: --location-trusted sends them to another host" 0 "$sent" -s -L \
  --location-trusted -u a:b -b c=1 "$to$other_host"
check "credentials: those of the URL, not after a redirect to another host" 0 "$none" -s -L \
  -b c=1 "http://a:b@127.0.0.1:$http/to?$other_host"
check "credentials: those of the URL, not with --location-trusted either" 0 "$none" -s -L \
  --location-trusted "http://a:b@127.0.0.1:$http/to?$other_host"
check "credentials: those of the URL, not after a redirect to a URL without them" 0 "$none" \
  -s -L "http://a:b@127.0.0.1:$http/to?$here_s"
check "credentials: those of the URL, after a relative redirect" 0 "auth=Basic YTpi cookie=" \
  -s -L "http://a:b@127.0.0.1:$http/to?/secrets"
check "credentials: those of a redirect URL go to its host" 0 "auth=Basic eDp5 cookie=" -s -L \
  "${to}http://x:y@localhost:$http/secrets"
check "credentials: those of a redirect URL, not to the host after it" 0 "$none" -s -L \
  "${to}http://x:y@localhost:$http/to?$here_s"
check "credentials: those of a redirect URL to another host, not those of -u" 0 \
  "auth=Basic eDp5 cookie=" -s -L -u a:b "${to}http://x:y@localhost:$http/secrets"
check "credentials: -u on the same server, not those of the redirect URL" 0 "$sent" -s -L \
  -u a:b -b c=1 "${to}http://x:y@127.0.0.1:$http/secrets"
check "credentials: -H Authorization and Cookie on the same server" 0 "auth=Bearer t cookie=k=v" \
  -s -L -H "Authorization: Bearer t" -H "Cookie: k=v" "$to$here_s"
check "credentials: -H Authorization and Cookie, not to another host" 0 "$none" -s -L \
  -H "Authorization: Bearer t" -H "Cookie: k=v" "$to$other_host"
check "credentials: those of a proxy do not go to the server" 0 "$none" -s -p \
  -x "http://u:p@127.0.0.1:$proxy" "$here_s"
# --aws-sigv4 signs with the secret key of -u, so it goes where -u may go. A -H Host and a -H
# date make the signature the same in each run; curl signs the Host of -H even where it does
# not send it.
aws="auth=AWS4-HMAC-SHA256 Credential=AKID/20240101/us-east-1/s3/aws4_request, SignedHeaders=host;x-amz-content-sha256;x-amz-date, Signature=dde96008da11a2a32998cc414b31e6f88e0c5b3223143b595bd80c800666b141 cookie="
check "aws-sigv4: the signature goes to the server" 0 "$aws" -s -u AKID:SECRET \
  --aws-sigv4 aws:amz:us-east-1:s3 -H "Host: bucket.example" \
  -H "X-Amz-Date: 20240101T000000Z" "$here_s"
check "aws-sigv4: not after a redirect to another host" 0 "$none" -s -L -u AKID:SECRET \
  --aws-sigv4 aws:amz:us-east-1:s3 "$to$other_host"
check "aws-sigv4: --location-trusted signs for another host" 0 "$aws" -s -L --location-trusted \
  -u AKID:SECRET --aws-sigv4 aws:amz:us-east-1:s3 -H "Host: bucket.example" \
  -H "X-Amz-Date: 20240101T000000Z" "$to$other_host"
# curl's CVE-2026-86409: a signature went on after the option was gone.
check "aws-sigv4: not in the next --next group" 0 "$aws
$none" -s -u AKID:SECRET --aws-sigv4 aws:amz:us-east-1:s3 -H "Host: bucket.example" \
  -H "X-Amz-Date: 20240101T000000Z" "$here_s" --next "$here_s"
check "aws-sigv4: no service in the host name" 3 "" -sS -u a:b --aws-sigv4 aws:amz \
  "http://localhost:$http/secrets"
stderr_has "  with curl's message" "aws-sigv4: service missing in parameters and hostname"
# -w %{time_*}: libcurl's timers, which never go down in this order: the lookup, the connect,
# the TLS handshake (0 without TLS), the request sent, its body sent, the first byte, and the
# total. A redirect sets time_redirect.
tw='%{time_namelookup} %{time_connect} %{time_appconnect} %{time_pretransfer} %{time_posttransfer} %{time_starttransfer} %{time_redirect} %{time_total}'
timers() {
  name=$1
  want_redirect=$2
  shift 2
  got=$(env $curl_env timeout 20 "$curl" -s -o /dev/null -w "$tw" "$@" 2> "$work/stderr")
  verdict=$(echo "$got" | awk -v r="$want_redirect" '{
    ok = ($1 > 0 && $1 <= $2 && $2 <= $4 && $4 <= $5 && $5 <= $6 && $6 <= $8);
    if ($3 > 0) ok = ok && $2 <= $3 && $3 <= $4;
    if (r == "yes") ok = ok && $7 > 0 && $7 <= $8; else ok = ok && $7 == 0;
    print (ok ? "ok" : "bad") }')
  if [ "$verdict" = "ok" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name: timers '$got'"
    fail=1
  fi
}
timers "timers: HTTP" no "http://127.0.0.1:$http/"
timers "timers: HTTPS" no -k "https://localhost:$https/"
timers "timers: a redirect" yes -L "http://127.0.0.1:$http/to-host"
timers "timers: an upload" no -d @"$here/run.sh" "http://127.0.0.1:$http/"
# A server that answers before it reads the body, and closes the connection. The body is more
# than the buffers of the sockets take, so a send waits, and then fails with a reset. The
# answer came first and stays to be read; curl reads it, as it reads before it writes.
# -H "Expect:" sends the body at once, which a body of more than 1 MiB would not.
head -c 8388608 /dev/zero > "$work/big-body"
check "a body that the server refuses before it reads it" 0 "413" -s -o /dev/null \
  -w '%{http_code}' -H "Expect:" --data-binary @"$work/big-body" \
  "http://127.0.0.1:$http/refuse-body"
# Over TLS, a send that fails ends the connection, so the answer must come first. The server
# waits a second before the reset, for a slow machine.
check "  and over TLS" 0 "413" -sk -o /dev/null -w '%{http_code}' -H "Expect:" \
  --data-binary @"$work/big-body" "https://localhost:$https/refuse-body-wait"
check "  and -v" 0 "" -v -o /dev/null -H "Expect:" --data-binary @"$work/big-body" \
  "http://127.0.0.1:$http/refuse-body"
stderr_order "    says that the body stopped" "< HTTP/1.1 413" \
  "HTTP error before end of send, stop sending" "abort upload after having sent "
stderr_lacks "    and not that the send failed" "Send failure"
stderr_lacks "    nor that it all went" "upload completely sent off"
# An answer with Connection: close, as the 501 of a POST to /: libcurl says so once it read the
# answer.
check "  and one that closes the connection" 0 "501" -s -o /dev/null -w '%{http_code}' \
  -H "Expect:" --data-binary @"$work/big-body" "http://127.0.0.1:$http/"
check "  with -v" 0 "" -v -o /dev/null -H "Expect:" --data-binary @"$work/big-body" \
  "http://127.0.0.1:$http/"
stderr_order "    says so after the answer" "< HTTP/1.1 501" \
  "we are done reading and this is set to close, stop send" "abort upload after having sent "
stderr_lacks "    and not before it" "HTTP error before end of send"
# The versions of TLS: --tlsv1.x sets the lowest, --tls-max the highest.
check "TLS 1.3 by default" 0 "TLSv1.3" \
  -sS --cacert "$certs/ca.pem" "https://localhost:$https/tls-version"
check "--tls-max 1.2" 0 "TLSv1.2" \
  -sS --tls-max 1.2 --cacert "$certs/ca.pem" "https://localhost:$https/tls-version"
check "--tlsv1.2 takes a TLS 1.2 server" 0 "TLSv1.2" \
  -sS --tlsv1.2 --cacert "$certs/ca.pem" "https://localhost:$tls12/tls-version"
check "--tlsv1.3 refuses a TLS 1.2 server" 35 "" \
  -s --tlsv1.3 --cacert "$certs/ca.pem" "https://localhost:$tls12/tls-version"
check "--tls-max below --tlsv1.3" 2 "" --tlsv1.3 --tls-max 1.2 "https://localhost:$https/"
stderr_has "  with curl's message" "curl: --tls-max set lower than minimum accepted version"
check "--tlsv1.3 above --tls-max" 2 "" --tls-max 1.2 --tlsv1.3 "https://localhost:$https/"
stderr_has "  with curl's message" "curl: Minimum TLS version set higher than max"
check "--tls-max takes no other value" 2 "" --tls-max 1.4 "https://localhost:$https/"
stderr_has "  with curl's message" "curl: option --tls-max: is badly used here"
check "--proxy-tlsv1 still reaches an HTTPS proxy" 0 "hello over tls" \
  -sS --proxy-tlsv1 --proxy-cacert "$certs/ca.pem" --cacert "$certs/ca.pem" \
  -x "https://localhost:$tlsproxy" "https://localhost:$https/"

# --ciphers, --tls13-ciphers, --curves and --sigalgs go to OpenSSL as in curl, with its lines
# of -v and its errors.
check "--ciphers" 0 "TLSv1.2" -sv --tls-max 1.2 --ciphers ECDHE-RSA-AES256-GCM-SHA384 \
  --cacert "$certs/ca.pem" "https://localhost:$https/tls-version"
stderr_has "  says so" "* Cipher selection: ECDHE-RSA-AES256-GCM-SHA384"
stderr_has "  and uses it" "* SSL connection using TLSv1.2 / ECDHE-RSA-AES256-GCM-SHA384 /"
check "--tls13-ciphers" 0 "TLSv1.3" -sv --tls13-ciphers TLS_AES_128_GCM_SHA256 \
  --cacert "$certs/ca.pem" "https://localhost:$https/tls-version"
stderr_has "  says so" "* TLS 1.3 cipher selection: TLS_AES_128_GCM_SHA256"
stderr_has "  and uses it" "* SSL connection using TLSv1.3 / TLS_AES_128_GCM_SHA256 /"
check "--curves" 0 "TLSv1.3" -sv --curves P-256 --cacert "$certs/ca.pem" \
  "https://localhost:$https/tls-version"
stderr_has "  uses it" " / secp256r1 / "
check "--sigalgs" 0 "TLSv1.3" -sS --sigalgs rsa_pss_rsae_sha384 --cacert "$certs/ca.pem" \
  "https://localhost:$https/tls-version"
check "a cipher list that OpenSSL refuses" 59 "" -sS --ciphers nope --cacert "$certs/ca.pem" \
  "https://localhost:$https/"
stderr_has "  with curl's message" "curl: (59) failed setting cipher list: nope"
check "  and a TLS 1.3 one" 59 "" -sS --tls13-ciphers nope --cacert "$certs/ca.pem" \
  "https://localhost:$https/"
stderr_has "  with curl's message" "curl: (59) failed setting TLS 1.3 cipher suite: nope"
check "  and curves" 59 "" -sS --curves nope --cacert "$certs/ca.pem" "https://localhost:$https/"
stderr_has "  with curl's message" "curl: (59) failed setting curves list: 'nope'"
check "  and signature algorithms" 59 "" -sS --sigalgs nope --cacert "$certs/ca.pem" \
  "https://localhost:$https/"
stderr_has "  with curl's message" "curl: (59) failed setting signature algorithms: 'nope'"
check "  but not over plain HTTP" 0 "hello over tls" -sS --ciphers nope "http://127.0.0.1:$http/"
check "--ciphers is not blank" 2 "" -sS --ciphers '' "https://localhost:$https/"
stderr_has "  with curl's message" "curl: option --ciphers: blank argument where content is expected"
# As curl's getstr with DENY_BLANK: these options refuse an empty value too.
for o in -X --url -o -r --capath --proxy-capath -D --trace --trace-ascii; do
  check "$o is not blank" 2 "" -sS "$o" '' "http://127.0.0.1:$http/"
  stderr_has "  with curl's message" "curl: option $o: blank argument where content is expected"
done
check "an empty URL is blank too" 2 "" -sS ''
stderr_has "  with curl's message" "curl: option : blank argument where content is expected"
# --no-alpn: no ALPN in the handshake, and no lines of -v about it. --no-sessionid: no session
# of an earlier connection is resumed.
check "--no-alpn" 0 "hello over tls" -sv --no-alpn --cacert "$certs/ca.pem" "https://localhost:$https/"
stderr_lacks "  and no ALPN line" "ALPN"
check "a session for the next connection" 0 "" -sv --cacert "$certs/ca.pem" -o /dev/null \
  -H 'Connection: close' "https://localhost:$https/" -o /dev/null "https://localhost:$https/"
stderr_has "  is resumed" "SSL reusing session"
check "  also with --tls13-ciphers" 0 "" -sv --tls13-ciphers TLS_AES_128_GCM_SHA256 \
  --cacert "$certs/ca.pem" -o /dev/null -H 'Connection: close' "https://localhost:$https/" \
  -o /dev/null "https://localhost:$https/"
stderr_has "  is resumed" "SSL reusing session"
# Sessions of two servers in turn: each comes out of the cache whole (securl freed one twice).
check "sessions of two servers in turn" 0 "200 200 200 200 " -s -k -H 'Connection: close' \
  -o /dev/null -o /dev/null -o /dev/null -o /dev/null -w '%{http_code} ' \
  "https://localhost:$https/" "https://127.0.0.1:$https/" "https://localhost:$https/" \
  "https://127.0.0.1:$https/"
check "  but not with --no-sessionid" 0 "" -sv --no-sessionid --cacert "$certs/ca.pem" \
  -o /dev/null -H 'Connection: close' "https://localhost:$https/" -o /dev/null \
  "https://localhost:$https/"
stderr_lacks "  resumes none" "SSL reusing session"
# Through an HTTPS proxy, the sessions of the proxy and of the server each go to their own peer.
# curl's CVE-2021-22890 gave the server a session ticket of the proxy.
# shellcheck disable=SC2086
check "sessions of an HTTPS proxy and of the server" 0 "" -sv $pcert --cacert "$certs/ca.pem" \
  -x "https://localhost:$tlsproxy" -H 'Connection: close' -o /dev/null \
  "https://localhost:$https/" -o /dev/null "https://localhost:$https/"
stderr_order "  each resumed for its own peer" "* Server certificate:" \
  "* SSL reusing session" "* Proxy certificate:" "* CONNECT tunnel established" \
  "* SSL reusing session" "* Server certificate:"
check "--ssl-sessions" 2 "" -sS --ssl-sessions "$work/sessions" "https://localhost:$https/"
stderr_has "  is not in this libcurl" \
  "curl: option --ssl-sessions: the installed libcurl version does not support this"

# --proxy-ciphers and --proxy-tls13-ciphers: the lists for an HTTPS proxy, which libcurl sets
# for the proxy as --ciphers for the server, and not for the server.
# shellcheck disable=SC2086
check "--proxy-tls13-ciphers" 0 "hello over tls" -sv $pcert --cacert "$certs/ca.pem" \
  -x "https://localhost:$tlsproxy" --proxy-tls13-ciphers TLS_AES_128_GCM_SHA256 \
  "https://localhost:$https/"
stderr_order "  is for the proxy only" "* TLS 1.3 cipher selection: TLS_AES_128_GCM_SHA256" \
  "* SSL connection using TLSv1.3 / TLS_AES_128_GCM_SHA256 /" "* Proxy certificate:" \
  "* SSL connection using TLSv1.3 / TLS_AES_256_GCM_SHA384 /" "* Server certificate:"
# shellcheck disable=SC2086
check "--proxy-ciphers" 0 "405" -sv $pcert -x "https://localhost:$tlsproxy" \
  --proxy-ciphers ECDHE-RSA-AES256-GCM-SHA384 -o /dev/null -w '%{http_code}' \
  "http://127.0.0.1:$http/"
stderr_has "  says so" "* Cipher selection: ECDHE-RSA-AES256-GCM-SHA384"
# shellcheck disable=SC2086
check "  a list that OpenSSL refuses" 59 "" -sS $pcert -x "https://localhost:$tlsproxy" \
  --proxy-ciphers nope "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "curl: (59) failed setting cipher list: nope"
# shellcheck disable=SC2086
check "  and a TLS 1.3 one" 59 "" -sS $pcert -x "https://localhost:$tlsproxy" \
  --proxy-tls13-ciphers nope "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "curl: (59) failed setting TLS 1.3 cipher suite: nope"
check "  but not for the server" 0 "hello over tls" -sS --proxy-ciphers nope \
  --cacert "$certs/ca.pem" "https://localhost:$https/"
# shellcheck disable=SC2086
check "--ciphers is not for the proxy" 0 "405" -s $pcert -x "https://localhost:$tlsproxy" \
  --ciphers nope -o /dev/null -w '%{http_code}' "http://127.0.0.1:$http/"
check "--proxy-ciphers is not blank" 2 "" -sS --proxy-ciphers '' "https://localhost:$https/"
stderr_has "  with curl's message" \
  "curl: option --proxy-ciphers: blank argument where content is expected"

# --proxy-cert and the options that go with it: the client certificate for an HTTPS proxy. The
# proxy on $mtlsproxy asks for one signed by client-ca.pem.
mp="https://localhost:$mtlsproxy"
# shellcheck disable=SC2086
check "--proxy-cert and --proxy-key" 0 "hello over tls" -sS $pcert -x "$mp" \
  --proxy-cert "$certs/client.pem" --proxy-key "$certs/client.key" --cacert "$certs/ca.pem" \
  "https://localhost:$https/"
# shellcheck disable=SC2086
check "  both in one file" 0 "hello over tls" -sS $pcert -x "$mp" \
  --proxy-cert "$certs/client-both.pem" --cacert "$certs/ca.pem" "https://localhost:$https/"
# shellcheck disable=SC2086
check "  an encrypted key with --proxy-pass" 0 "hello over tls" -sS $pcert -x "$mp" \
  --proxy-cert "$certs/client.pem" --proxy-key "$certs/client-enc.key" --proxy-pass secret \
  --cacert "$certs/ca.pem" "https://localhost:$https/"
# shellcheck disable=SC2086
check "  and with the password after the file name" 0 "hello over tls" -sS $pcert -x "$mp" \
  --proxy-cert "$certs/client.pem:secret" --proxy-key "$certs/client-enc.key" \
  --cacert "$certs/ca.pem" "https://localhost:$https/"
# shellcheck disable=SC2086
check "  and a wrong password" 43 "" -sS $pcert -x "$mp" --proxy-cert "$certs/client.pem" \
  --proxy-key "$certs/client-enc.key" --proxy-pass wrong "https://localhost:$https/"
stderr_has "  with curl's message" "unable to set private key file: '$certs/client-enc.key' type PEM"
# shellcheck disable=SC2086
check "  in DER" 0 "hello over tls" -sS $pcert -x "$mp" --proxy-cert "$certs/client.der" \
  --proxy-cert-type DER --proxy-key "$certs/client-key.der" --proxy-key-type der \
  --cacert "$certs/ca.pem" "https://localhost:$https/"
# shellcheck disable=SC2086
check "  a key that does not match" 43 "" -sS $pcert -x "$mp" --proxy-cert "$certs/client.pem" \
  --proxy-key "$certs/server.key" "https://localhost:$https/"
stderr_has "  with curl's message" "unable to set private key file: '$certs/server.key' type PEM"
# shellcheck disable=SC2086
check "  a type that curl does not know" 43 "" -sS $pcert -x "$mp" \
  --proxy-cert "$certs/client.pem" --proxy-cert-type XYZ "https://localhost:$https/"
stderr_has "  with curl's message" "curl: (43) not supported file type 'XYZ' for certificate"
# shellcheck disable=SC2086
check "  an empty --proxy-key, which curl takes" 43 "" -sS $pcert -x "$mp" \
  --proxy-cert "$certs/client-both.pem" --proxy-key '' "https://localhost:$https/"
stderr_has "  as a file name" "curl: (43) unable to set private key file: '' type PEM"
# shellcheck disable=SC2086
check "  a file that holds no certificate" 58 "" -sS $pcert -x "$mp" \
  --proxy-cert "$certs/client.key" "https://localhost:$https/"
stderr_has "  with curl's message" \
  "could not load PEM client certificate from $certs/client.key"
# shellcheck disable=SC2086
check "  none, which the proxy refuses" 56 "" -sS $pcert -x "$mp" "https://localhost:$https/"
stderr_has "  with curl's message" "SSL routines::tlsv13 alert certificate required, errno 0"
# shellcheck disable=SC2086
check "  and --cert, which is for the server" 56 "" -sS $pcert -x "$mp" \
  --cert "$certs/client-both.pem" "https://localhost:$https/"
# shellcheck disable=SC2086
check "  and for http:// through the proxy" 0 "405" -s $pcert -x "$mp" \
  --proxy-cert "$certs/client-both.pem" -o /dev/null -w '%{http_code}' "http://127.0.0.1:$http/"
check "  but nothing without an HTTPS proxy" 0 "hello over tls" -sS \
  --proxy-cert "$work/no-such.pem" -x "127.0.0.1:$proxy" --cacert "$certs/ca.pem" \
  "https://localhost:$https/"
check "--proxy-cert is not blank" 2 "" -sS --proxy-cert '' "https://localhost:$https/"
stderr_has "  with curl's message" \
  "curl: option --proxy-cert: blank argument where content is expected"
# shellcheck disable=SC2086
check "reuse: a tunnel through the proxy" 0 "$(two 1 0)" -s $pcert -x "$mp" \
  --proxy-cert "$certs/client-both.pem" --cacert "$certs/ca.pem" -o /dev/null -w "$nc" \
  "https://localhost:$https/" --next $pcert -x "$mp" --proxy-cert "$certs/client-both.pem" \
  --cacert "$certs/ca.pem" -o /dev/null -w "$nc" "https://localhost:$https/"
# shellcheck disable=SC2086
check "no reuse: another --proxy-cert" 0 "$(two 1 1)" -s $pcert -x "$mp" \
  --proxy-cert "$certs/client-both.pem" --cacert "$certs/ca.pem" -o /dev/null -w "$nc" \
  "https://localhost:$https/" --next $pcert -x "$mp" --proxy-cert "$certs/client.pem" \
  --proxy-key "$certs/client.key" --cacert "$certs/ca.pem" -o /dev/null -w "$nc" \
  "https://localhost:$https/"

# --libcurl writes the new options in curl's order, and the CRL file for the proxy too.
# shellcheck disable=SC2086
got=$(env $curl_env "$curl" -s --libcurl - -o /dev/null --crlfile "$certs/ca.pem" \
  --pinnedpubkey sha256//AAAA --cert-status --proxy-cert pc.pem --proxy-cert-type PEM \
  --proxy-key pk.pem --proxy-key-type DER --proxy-pass ppass --proxy-ciphers C12 \
  --proxy-tls13-ciphers C13 --proxy-pinnedpubkey sha256//BBBB -x "https://127.0.0.1:1" \
  "http://127.0.0.1:1/" | grep -E 'CRLFILE|PINNED|_KEYPASSWD|PROXY_SSL[CK]|VERIFYSTATUS|CIPHER' \
  | sed 's/^ *curl_easy_setopt(curl, CURLOPT_//; s/);$//' | tr '\n' '|')
want="PROXY_KEYPASSWD, \"ppass\"|CRLFILE, \"$certs/ca.pem\"|PROXY_CRLFILE, \"$certs/ca.pem\"|"
want="${want}PINNEDPUBLICKEY, \"sha256//AAAA\"|PROXY_PINNEDPUBLICKEY, \"sha256//BBBB\"|"
want="${want}PROXY_SSLCERT, \"pc.pem\"|PROXY_SSLCERTTYPE, \"PEM\"|PROXY_SSLKEY, \"pk.pem\"|"
want="${want}PROXY_SSLKEYTYPE, \"DER\"|SSL_VERIFYSTATUS, 1L|PROXY_SSL_CIPHER_LIST, \"C12\"|"
want="${want}PROXY_TLS13_CIPHERS, \"C13\"|"
if [ "$got" = "$want" ]; then
  echo "ok   --libcurl of the TLS options for the proxy"
else
  echo "FAIL --libcurl of the TLS options for the proxy: '$got' (want '$want')"
  fail=1
fi

# --pinnedpubkey and --proxy-pinnedpubkey: the public key of the peer, in a file in PEM or DER,
# or as sha256// hashes of its DER, which curl checks after the other checks of the handshake.
if command -v openssl > /dev/null 2>&1; then
  openssl x509 -in "$certs/server.pem" -pubkey -noout > "$work/pub.pem"
  openssl pkey -pubin -in "$work/pub.pem" -outform der -out "$work/pub.der"
  openssl x509 -in "$certs/client.pem" -pubkey -noout > "$work/client-pub.pem"
  pin=$(openssl dgst -sha256 -binary "$work/pub.der" | openssl base64)
  check "--pinnedpubkey with the hash of the key" 0 "hello over tls" -sS \
    --cacert "$certs/ca.pem" --pinnedpubkey "sha256//$pin" "https://localhost:$https/"
  check "  in a list of hashes" 0 "hello over tls" -sS --cacert "$certs/ca.pem" \
    --pinnedpubkey "sha256//AAAA;sha256//$pin" "https://localhost:$https/"
  check "  and another hash" 90 "" -sS --cacert "$certs/ca.pem" --pinnedpubkey "sha256//AAAA" \
    "https://localhost:$https/"
  stderr_has "  with curl's message" "curl: (90) SSL: public key does not match pinned public key"
  check "  and -v" 90 "" -sv --cacert "$certs/ca.pem" --pinnedpubkey "sha256//AAAA" \
    "https://localhost:$https/"
  stderr_order "  shows the hash of the key after the check of the certificate" \
    "* SSL certificate verified via OpenSSL." "*  public key hash: sha256//$pin" \
    "* SSL: public key does not match pinned public key"
  check "  in a file in PEM" 0 "hello over tls" -sS --cacert "$certs/ca.pem" \
    --pinnedpubkey "$work/pub.pem" "https://localhost:$https/"
  check "  and in DER" 0 "hello over tls" -sS --cacert "$certs/ca.pem" \
    --pinnedpubkey "$work/pub.der" "https://localhost:$https/"
  check "  and another key" 90 "" -sv --cacert "$certs/ca.pem" \
    --pinnedpubkey "$work/client-pub.pem" "https://localhost:$https/"
  stderr_lacks "  with no hash in -v" "public key hash"
  check "  and a file that is not there" 90 "" -sS --cacert "$certs/ca.pem" \
    --pinnedpubkey "$work/no-such-file" "https://localhost:$https/"
  check "  with -k too" 90 "" -sSk --pinnedpubkey "sha256//AAAA" "https://localhost:$https/"
  check "  but not over plain HTTP" 0 "hello over tls" -sS --pinnedpubkey "sha256//AAAA" \
    "http://127.0.0.1:$http/"
  check "  and only for the first host of a transfer" 0 "hello over tls" -sSL \
    --cacert "$certs/ca.pem" --pinnedpubkey "sha256//AAAA" "http://localhost:$http/to-https"
  check "  and not blank" 2 "" -sS --pinnedpubkey '' "https://localhost:$https/"
  stderr_has "  with curl's message" \
    "curl: option --pinnedpubkey: blank argument where content is expected"
  check "no reuse: another --pinnedpubkey" 0 "$(two 1 1)" -s --cacert "$certs/ca.pem" \
    --pinnedpubkey "sha256//$pin" -o /dev/null -w "$nc" "https://localhost:$https/" --next \
    --cacert "$certs/ca.pem" --pinnedpubkey "$work/pub.pem" -o /dev/null -w "$nc" \
    "https://localhost:$https/"
  # shellcheck disable=SC2086
  check "--proxy-pinnedpubkey" 0 "hello over tls" -sS $pcert --cacert "$certs/ca.pem" \
    -x "https://localhost:$tlsproxy" --proxy-pinnedpubkey "sha256//$pin" \
    "https://localhost:$https/"
  # shellcheck disable=SC2086
  check "  and another key" 90 "" -sv $pcert --cacert "$certs/ca.pem" \
    -x "https://localhost:$tlsproxy" --proxy-pinnedpubkey "$work/client-pub.pem" \
    "https://localhost:$https/"
  stderr_order "  fails at the proxy" "* Proxy certificate:" \
    "* SSL: public key does not match pinned public key"
  stderr_lacks "  before the server" "* Server certificate:"
  # shellcheck disable=SC2086
  check "--pinnedpubkey is for the server only" 90 "" -sv $pcert --cacert "$certs/ca.pem" \
    -x "https://localhost:$tlsproxy" --pinnedpubkey "sha256//AAAA" "https://localhost:$https/"
  stderr_order "  after its certificate" "* Proxy certificate:" "* Server certificate:" \
    "*  public key hash: sha256//$pin"
else
  echo "skip --pinnedpubkey: no openssl command"
fi

# --crlfile, --proxy-crlfile and --cert-status, with a certificate authority, a certificate of
# localhost, and CRLs and OCSP responses about it that the openssl command makes here. A second
# set of the servers of servers.py has that certificate, and openssl s_server staples the OCSP
# responses.
rev=$work/rev
if command -v openssl > /dev/null 2>&1 \
   && openssl s_server -help 2>&1 | grep -q -- -status_file; then
  mkdir -p "$rev"
  ec="-newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes"
  # shellcheck disable=SC2086
  openssl req -x509 $ec -keyout "$rev/ca.key" -out "$rev/ca.pem" -days 3650 \
    -subj "/CN=securl test revocation CA" -addext "basicConstraints=critical,CA:TRUE" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" 2> /dev/null
  # shellcheck disable=SC2086
  openssl req -new $ec -keyout "$rev/server.key" -out "$rev/server.csr" -subj "/CN=localhost" \
    2> /dev/null
  printf 'subjectAltName=DNS:localhost,IP:127.0.0.1\n' > "$rev/ext.cnf"
  openssl x509 -req -in "$rev/server.csr" -CA "$rev/ca.pem" -CAkey "$rev/ca.key" \
    -set_serial 4096 -days 3650 -extfile "$rev/ext.cnf" -out "$rev/server.pem" 2> /dev/null
  cp "$certs/client-ca.pem" "$rev/client-ca.pem"
  printf '[ca]\ndefault_ca = rev\n[rev]\ndatabase = %s\ncrlnumber = %s\n' "$rev/index.txt" \
    "$rev/crlnumber" > "$rev/ca.cnf"
  printf 'default_md = sha256\ndefault_crl_days = 30\n' >> "$rev/ca.cnf"
  printf 'V\t361231000000Z\t\t1000\tunknown\t/CN=localhost\n' > "$rev/index-good.txt"
  : > "$rev/index-none.txt"
  : > "$rev/index.txt"
  echo 01 > "$rev/crlnumber"
  ca() {
    openssl ca -config "$rev/ca.cnf" -keyfile "$rev/ca.key" -cert "$rev/ca.pem" "$@" \
      > /dev/null 2>&1
  }
  ca -gencrl -out "$rev/crl-empty.pem"
  ca -revoke "$rev/server.pem" -crl_reason keyCompromise
  ca -gencrl -out "$rev/crl-revoked.pem"
  # shellcheck disable=SC2086
  openssl req -x509 $ec -keyout "$rev/rogue.key" -out "$rev/rogue.pem" -days 3650 \
    -subj "/CN=securl test rogue responder" 2> /dev/null
  # ocsp INDEX SIGNER NAME: an OCSP response about the certificate, from INDEX, signed by
  # SIGNER, in ocsp-NAME.der.
  ocsp() {
    openssl ocsp -index "$rev/$1" -rsigner "$rev/$2.pem" -rkey "$rev/$2.key" -CA "$rev/ca.pem" \
      -issuer "$rev/ca.pem" -cert "$rev/server.pem" -respout "$rev/ocsp-$3.der" -ndays 30 \
      > /dev/null 2>&1
  }
  ocsp index-good.txt ca good
  ocsp index.txt ca revoked
  ocsp index-none.txt ca unknown
  ocsp index-good.txt rogue rogue
  # An OCSP response with the status tryLater (3), and nothing else.
  printf '\060\003\012\001\003' > "$rev/ocsp-trylater.der"
  echo "hello revocation" > "$rev/hello.txt"
  : > "$rev/ports"
  python3 -I "$here/servers.py" "$rev" "$rev/ports" "$rev/proxy.log" &
  rserver=$!
  staplers=
  for kind in good revoked unknown rogue trylater; do
    rm -f "$rev/s-$kind.out"
    (cd "$rev" && exec openssl s_server -accept 127.0.0.1:0 -cert server.pem -key server.key \
      -WWW -status_file "ocsp-$kind.der") > "$rev/s-$kind.out" 2>&1 &
    staplers="$staplers $!"
  done
  trap 'kill $server $rserver $staplers 2>/dev/null' EXIT
  stapler() {
    sed -n 's/^ACCEPT 127.0.0.1:\([0-9]*\)$/\1/p' "$rev/s-$1.out"
  }
  tries=0
  while { [ ! -s "$rev/ports" ] || [ -z "$(stapler trylater)" ] || [ -z "$(stapler good)" ] \
          || [ -z "$(stapler revoked)" ] || [ -z "$(stapler unknown)" ] \
          || [ -z "$(stapler rogue)" ]; } && [ $tries -lt 300 ]; do
    sleep 0.1
    tries=$((tries + 1))
  done
  read -r rhttps _ _ _ _ _ rtlsproxy _ < "$rev/ports"

  check "--crlfile" 0 "hello over tls" -sS --cacert "$rev/ca.pem" \
    --crlfile "$rev/crl-empty.pem" "https://localhost:$rhttps/"
  check "  and -v" 0 "hello over tls" -sv --cacert "$rev/ca.pem" \
    --crlfile "$rev/crl-empty.pem" "https://localhost:$rhttps/"
  stderr_order "  names it with the trust anchors" "Client hello (1):" "* SSL Trust Anchors:" \
    "*   CAfile: $rev/ca.pem" "*  CRLfile: $rev/crl-empty.pem" "Server hello (2):"
  check "  a revoked certificate" 60 "" -sS --cacert "$rev/ca.pem" \
    --crlfile "$rev/crl-revoked.pem" "https://localhost:$rhttps/"
  stderr_has "  with curl's message" "curl: (60) SSL certificate problem: certificate revoked"
  check "  a CRL of another certificate authority" 60 "" -sS --cacert "$certs/ca.pem" \
    --crlfile "$rev/crl-empty.pem" "https://localhost:$https/"
  stderr_has "  with curl's message" \
    "curl: (60) SSL certificate problem: unable to get certificate CRL"
  check "  and no partial chain" 60 "" -sS --cacert "$certs/server.pem" \
    --crlfile "$rev/crl-empty.pem" "https://localhost:$https/"
  stderr_has "  with curl's message" \
    "curl: (60) SSL certificate problem: unable to get local issuer certificate"
  check "  a file that holds no CRL" 82 "" -sS --cacert "$rev/ca.pem" --crlfile "$rev/ca.pem" \
    "https://localhost:$rhttps/"
  stderr_has "  with curl's message" "curl: (82) error loading CRL file: $rev/ca.pem"
  check "  and -v" 82 "" -sv --cacert "$rev/ca.pem" --crlfile "$rev/ca.pem" \
    "https://localhost:$rhttps/"
  stderr_order "  says so after the client hello, twice" "Client hello (1):" \
    "* SSL Trust Anchors:" "* error loading CRL file: $rev/ca.pem" "* SSL Trust Anchors:" \
    "* error loading CRL file: $rev/ca.pem"
  check "  but not with -k" 0 "hello over tls" -sSk --crlfile "$rev/ca.pem" \
    "https://localhost:$rhttps/"
  check "  nor over plain HTTP" 0 "hello over tls" -sS --crlfile "$rev/ca.pem" \
    "http://127.0.0.1:$http/"
  # Wide lines, so that curl does not cut the long path.
  curl_env="COLUMNS=1000"
  check "  a file that is not there" 2 "" -sS --crlfile "$work/no-such-file" \
    "https://localhost:$rhttps/"
  curl_env=
  stderr_has "  with curl's message" "provided to --crlfile does not exist"
  check "  an empty name" 2 "" -sS --crlfile '' "https://localhost:$rhttps/"
  stderr_has "  with curl's message" "curl: The file '' provided to --crlfile does not exist"
  check "no reuse: --crlfile and then none" 0 "$(two 1 1)" -s --cacert "$rev/ca.pem" \
    --crlfile "$rev/crl-empty.pem" -o /dev/null -w "$nc" "https://localhost:$rhttps/" --next \
    --cacert "$rev/ca.pem" -o /dev/null -w "$nc" "https://localhost:$rhttps/"
  # shellcheck disable=SC2086
  check "--crlfile counts for an HTTPS proxy" 60 "" -sS $pcert -x "https://localhost:$tlsproxy" \
    --crlfile "$rev/crl-empty.pem" "http://127.0.0.1:$http/"
  stderr_has "  with curl's message" \
    "curl: (60) SSL certificate problem: unable to get certificate CRL"
  rp="--proxy-cacert $rev/ca.pem"
  # shellcheck disable=SC2086
  check "--proxy-crlfile" 0 "hello over tls" -sS $rp --proxy-crlfile "$rev/crl-empty.pem" \
    -x "https://localhost:$rtlsproxy" --cacert "$certs/ca.pem" "https://localhost:$https/"
  # shellcheck disable=SC2086
  check "  and a revoked proxy" 60 "" -sS $rp --proxy-crlfile "$rev/crl-revoked.pem" \
    -x "https://localhost:$rtlsproxy" --cacert "$certs/ca.pem" "https://localhost:$https/"
  stderr_has "  with curl's message" "curl: (60) SSL certificate problem: certificate revoked"
  # shellcheck disable=SC2086
  check "  in place of --crlfile" 0 "405" -s $rp --proxy-crlfile "$rev/crl-empty.pem" \
    --crlfile "$rev/crl-revoked.pem" -x "https://localhost:$rtlsproxy" -o /dev/null \
    -w '%{http_code}' "http://127.0.0.1:$http/"
  # shellcheck disable=SC2086
  check "  a file that holds no CRL" 82 "" -sS $rp --proxy-crlfile "$rev/ca.pem" \
    -x "https://localhost:$rtlsproxy" "http://127.0.0.1:$http/"
  stderr_has "  with curl's message" "curl: (82) error loading CRL file: $rev/ca.pem"
  curl_env="COLUMNS=1000"
  check "  a file that is not there" 2 "" -sS --proxy-crlfile "$work/no-such-file" \
    -x "https://localhost:$rtlsproxy" "https://localhost:$https/"
  curl_env=
  stderr_has "  with curl's message" "provided to --proxy-crlfile does not exist"

  # --cert-status: the server staples an OCSP response, which must say that its certificate is
  # good.
  st() {
    printf 'https://localhost:%s/hello.txt' "$(stapler "$1")"
  }
  check "--cert-status" 0 "hello revocation" -sS --cacert "$rev/ca.pem" --cert-status \
    "$(st good)"
  check "  and -v" 0 "hello revocation" -sv --cacert "$rev/ca.pem" --cert-status "$(st good)"
  stderr_order "  names the status after the check of the certificate" \
    "* SSL certificate verified via OpenSSL." "* SSL certificate status: good (0)"
  check "  a revoked certificate" 91 "" -sS --cacert "$rev/ca.pem" --cert-status \
    "$(st revoked)"
  stderr_has "  with curl's message" "curl: (91) SSL certificate revocation reason: keyCompromise (1)"
  check "  and -v" 91 "" -sv --cacert "$rev/ca.pem" --cert-status "$(st revoked)"
  stderr_order "  names the status first" "* Server certificate:" \
    "* SSL certificate status: revoked (1)" \
    "* SSL certificate revocation reason: keyCompromise (1)"
  check "  an unknown status" 91 "" -sSv --cacert "$rev/ca.pem" --cert-status "$(st unknown)"
  stderr_has "  with curl's message" "curl: (91) SSL server certificate status verification FAILED"
  stderr_order "  and the status in -v" "* SSL certificate status: unknown (2)" \
    "closing connection"
  stderr_lacks "  but no line of -v for the failure" "* SSL server certificate status"
  check "  a responder that no certificate authority names" 91 "" -sS --cacert "$rev/ca.pem" \
    --cert-status "$(st rogue)"
  stderr_has "  with curl's message" "curl: (91) OCSP response verification failed"
  check "  with -k too" 91 "" -sSk --cert-status "$(st good)"
  stderr_has "  with curl's message" "curl: (91) OCSP response verification failed"
  check "  a response that says try later" 91 "" -sS --cacert "$rev/ca.pem" --cert-status \
    "$(st trylater)"
  stderr_has "  with curl's message" "curl: (91) Invalid OCSP response status: trylater (3)"
  check "  no response" 91 "" -sS --cacert "$rev/ca.pem" --cert-status \
    "https://localhost:$rhttps/"
  stderr_has "  with curl's message" "curl: (91) No OCSP response received"
  check "  resumes no session" 0 "" -sv --cacert "$rev/ca.pem" --cert-status -o /dev/null \
    "$(st good)" -o /dev/null "$(st good)"
  stderr_lacks "  of the first connection" "SSL reusing session"
  # shellcheck disable=SC2086
  check "  and is not for the proxy" 0 "hello revocation" -sS $rp --cacert "$rev/ca.pem" \
    --cert-status -x "https://localhost:$rtlsproxy" "$(st good)"
  kill $rserver $staplers 2> /dev/null
else
  echo "skip --crlfile and --cert-status: the openssl command has no s_server -status_file"
fi

# --preproxy: a SOCKS proxy that connects to the HTTP proxy.
s=127.0.0.1:$socks
check "--preproxy, then a CONNECT tunnel" 0 "hello over tls" -sS --preproxy "socks5://$s" \
  -x "127.0.0.1:$proxy" --cacert "$certs/ca.pem" "https://localhost:$https/"
check "--preproxy to an HTTPS proxy" 0 "hello over tls" -sS --preproxy "socks5h://$s" \
  -x "https://localhost:$tlsproxy" --proxy-cacert "$certs/ca.pem" --cacert "$certs/ca.pem" \
  "https://localhost:$https/"
check "--preproxy is SOCKS4 with no scheme" 0 "hello over tls" -sS --preproxy "$s" \
  -x "127.0.0.1:$proxy" --cacert "$certs/ca.pem" "https://localhost:$https/"
check "--preproxy over a Unix-domain socket" 0 "405" -sS -o /dev/null -w '%{http_code}' \
  --preproxy "socks5h://localhost$usocks5" -x "127.0.0.1:$proxy" "http://localhost:$http/"
check "--preproxy alone is the SOCKS proxy" 0 "hello over tls" -sS --preproxy "socks4://$s" \
  "http://localhost:$http/"
curl_env="https_proxy=http://127.0.0.1:1"
check "  and the proxy variables do not count" 0 "hello over tls" -sS --preproxy "socks5h://$s" \
  --cacert "$certs/ca.pem" "https://localhost:$https/"
curl_env=
check "a --preproxy that does not listen" 7 "" -sS --preproxy socks5://127.0.0.1:1 \
  -x "127.0.0.1:$proxy" --cacert "$certs/ca.pem" "https://localhost:$https/"
check "an HTTP --preproxy" 5 "" -sS --preproxy "http://127.0.0.1:$proxy" \
  -x "127.0.0.1:$proxy" "https://localhost:$https/"
stderr_has "  with curl's message" "curl: (5) Unsupported pre-proxy type for 'http://127.0.0.1:$proxy'"
check "--preproxy and a SOCKS -x" 5 "" -sS --preproxy "socks5://$s" -x "socks5://$s" \
  "https://localhost:$https/"
stderr_has "  with curl's message" \
  "curl: (5) Having a SOCKS pre-proxy and proxy is not supported with 'socks5://$s'"
check "a blank --preproxy" 2 "" --preproxy '' "https://localhost:$https/"
# --create-dirs makes the folders of -o and -D, as curl, with mode 750.
rm -rf "$work/made"
check "--create-dirs for -o and -D" 0 "" -sS --create-dirs -o "$work/made/a/b/out" \
  -D "$work/made/h/head" "http://127.0.0.1:$http/"
if [ "$(cat "$work/made/a/b/out" 2>/dev/null)" = "hello over tls" ] && [ -f "$work/made/h/head" ] \
   && [ "$(stat -c %a "$work/made/a/b")" = 750 ]; then
  echo "ok     the files are there, in folders of mode 750"
else
  echo "FAIL   the files of --create-dirs"
  fail=1
fi
echo x > "$work/made/plain"
check "--create-dirs through a file" 23 "" -sS --create-dirs -o "$work/made/plain/sub/out" \
  "http://127.0.0.1:$http/"
stderr_has "  with curl's message" "curl: Error creating directory"
# -z with a file takes the time of the file.
touch -d "2000-06-13 12:10:00 UTC" "$work/made/dated"
check "-z FILE" 0 "hello over tls" -sS -v -z "$work/made/dated" "http://127.0.0.1:$http/"
stderr_has "  sends the time of the file" "If-Modified-Since: Tue, 13 Jun 2000 12:10:00 GMT"
check "-z with no such file" 0 "hello over tls" -z "$work/made/none" "http://127.0.0.1:$http/"
stderr_has "  warns as curl" "Warning: Failed to get filetime: No such file or directory"
# --doh-url: the names go to DNS over HTTPS at /dns-query of the HTTPS server, which answers
# 127.0.0.1 for the names under .example, and writes each question to the proxy log.
dca="--cacert $certs/ca.pem"
doh="--doh-url https://localhost:$https/dns-query"
# doh_asked NAME HOST TYPES: the types that the DoH server was asked for HOST, in order.
doh_asked() {
  got=$(grep "^DOH [0-9]* $2\$" "$work/proxy.log" | cut -d' ' -f2 | tr '\n' ' ')
  if [ "$got" = "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: asked '$got', want '$3'"
    fail=1
  fi
}
# shellcheck disable=SC2086
check "--doh-url looks the name up" 0 "hello over tls" -sS $dca $doh "http://doh1.example:$http/"
doh_asked "  with AAAA and then A" doh1.example "28 1 "
# shellcheck disable=SC2086
check "  with -v" 0 "hello over tls" -sSv $dca $doh "http://doh2.example:$http/"
stderr_order "    as curl says it" "Host doh2.example:$http was resolved." "IPv6: (none)" \
  "IPv4: 127.0.0.1" "Trying 127.0.0.1:$http..."
# shellcheck disable=SC2086
check "  with -4" 0 "hello over tls" -sS -4 $dca $doh "http://doh3.example:$http/"
doh_asked "    only with A" doh3.example "1 "
# shellcheck disable=SC2086
check "  with an IPv6 address too" 0 "hello over tls" -sSv $dca $doh "http://both.example:$http/"
stderr_has "    which it has" "IPv6: ::1"
stderr_order "    and tries first" "Trying [::1]:$http..." "Trying 127.0.0.1:$http..."
# shellcheck disable=SC2086
check "  twice in a run" 0 "$(printf 'hello over tls\nhello over tls')" -sS $dca $doh \
  "http://doh4.example:$http/" "http://doh4.example:$http/"
doh_asked "    asks once" doh4.example "28 1 "
# shellcheck disable=SC2086
check "  a name with no address" 6 "" -sS $dca $doh "http://nx.example:$http/"
stderr_has "    with curl's message" "curl: (6) Could not resolve host: nx.example"
# shellcheck disable=SC2086
check "    and -v" 6 "" -sv $dca $doh "http://nx.example:$http/"
got=$(grep -c "^\* Could not resolve host: nx.example" "$work/stderr")
if [ "$got" = 1 ]; then
  echo "ok       says it once"
else
  echo "FAIL     says it once: $got times"
  fail=1
fi
stderr_has "      and names the port" "* Could not resolve: nx.example:$http"
# shellcheck disable=SC2086
check "  an answer with an error" 6 "" -sS $dca $doh "http://servfail.example:$http/"
long=$(printf 'a%.0s' $(seq 64))
# shellcheck disable=SC2086
check "  a label of 64 bytes" 27 "" -sS $dca $doh "http://$long.example:$http/"
stderr_has "    with curl's message" "curl: (27) Failed to encode DoH packet [1]"
# shellcheck disable=SC2086
check "  a server that TLS does not trust" 6 "" -sS $doh "http://doh5.example:$http/"
# shellcheck disable=SC2086
check "    and -k, which is for the server" 6 "" -sSk $doh "http://doh5.example:$http/"
# shellcheck disable=SC2086
check "    and --doh-insecure" 0 "hello over tls" -sS --doh-insecure $doh \
  "http://doh5.example:$http/"
# shellcheck disable=SC2086
check "  --doh-cert-status with no stapled OCSP response" 6 "" -sS $dca --doh-cert-status $doh \
  "http://doh6.example:$http/"
# shellcheck disable=SC2086
check "  over http, which curl refuses" 6 "" -sS $dca --doh-url "http://127.0.0.1:$http/dns-query" \
  "http://doh7.example:$http/"
check "  not for an address" 0 "hello over tls" -sS --doh-url "https://localhost:1/" \
  "http://127.0.0.1:$http/"
check "  nor for localhost" 0 "hello over tls" -sS --doh-url "https://localhost:1/" \
  "http://localhost:$http/"
check "  and an empty --doh-url turns it off" 0 "hello over tls" -sS --doh-url "https://localhost:1/" \
  --doh-url "" "http://localhost:$http/"
# The server is not the DoH server: curl's DoH request would wait to share its connection.
# shellcheck disable=SC2086
check "  the name of a proxy" 0 "hello over tls" -sS $dca $doh -p -x "http://proxy.example:$proxy" \
  "http://localhost:$http/"
# shellcheck disable=SC2086
check "  a proxy with no address" 5 "" -sS $dca $doh -p -x "http://nx.example:$proxy" \
  "http://localhost:$http/"
stderr_has "    with curl's message" "curl: (5) Could not resolve proxy: nx.example"
# shellcheck disable=SC2086
check "  the server of a SOCKS4 proxy" 0 "hello over tls" -sS $dca $doh -x "socks4://127.0.0.1:$socks" \
  "http://doh8.example:$http/"
doh_asked "    only with A, as SOCKS4 has no IPv6" doh8.example "1 "
# --libcurl: the URL and the OCSP check, and no line for --doh-insecure, whose 0 curl takes for
# the default.
# shellcheck disable=SC2086
src=$(env $curl_env "$curl" -sS $dca $doh --doh-insecure --doh-cert-status --libcurl - \
  -o /dev/null "http://127.0.0.1:$http/" 2>&1)
for want in "CURLOPT_DOH_URL, \"https://localhost:$https/dns-query\");" \
  "CURLOPT_DOH_SSL_VERIFYSTATUS, 1L);"; do
  if printf '%s\n' "$src" | grep -qF "$want"; then
    echo "ok   --libcurl writes $want"
  else
    echo "FAIL --libcurl writes $want:"
    printf '%s\n' "$src" | sed 's/^/     /'
    fail=1
  fi
done
if printf '%s\n' "$src" | grep -q "DOH_SSL_VERIFYPEER"; then
  echo "FAIL --libcurl has no line for --doh-insecure"
  fail=1
else
  echo "ok   --libcurl has no line for --doh-insecure"
fi

# --alt-svc: the Alt-Svc headers of /alt-svc of the HTTPS server send requests to the server of
# TLS 1.2 ($tls12), which /alt-used tells apart by its TLS version. ALT is an Alt-Svc value
# h1=":$tls12" in a URL.
aca="--cacert $certs/ca.pem"
alt=$work/altsvc
ALT="h1%3D%22%3A$tls12%22"
moved="TLSv1.2 localhost:$tls12 localhost:$https"
stayed="TLSv1.3 - localhost:$https"
# alt_file LINE...: the file of --alt-svc with these lines, which end in "DATE P 0" for an entry
# that expires in 2099, with persist P.
alt_file() {
  : > "$alt"
  for line in "$@"; do
    printf '%s\n' "$line" | sed 's/DATE/"20991231 00:00:00"/' >> "$alt"
  done
}
rm -f "$alt"
# shellcheck disable=SC2086
check "--alt-svc takes an Alt-Svc header" 0 "alt" -sSv $aca --alt-svc "$alt" \
  "https://localhost:$https/alt-svc?$ALT"
stderr_order "  and says so before the header" "Added alt-svc: localhost:$tls12 over h1" \
  "< Alt-Svc: h1=\":$tls12\""
file_order "  and writes curl's file" "$alt" \
  "# Your alt-svc cache. https://curl.se/docs/alt-svc.html" \
  "# This file was generated by libcurl! Edit at your own risk."
file_match "    with the entry for a day" "$alt" \
  "^h1 localhost $https h1 localhost $tls12 \"[0-9]{8} [0-9]{2}:[0-9]{2}:[0-9]{2}\" 0 0\$"
# shellcheck disable=SC2086
check "  which sends a later run to the other server" 0 "$moved" -sSv $aca --alt-svc "$alt" \
  "https://localhost:$https/alt-used"
stderr_order "    as curl says it" \
  "Alt-svc connecting from [h1]localhost:$https to [h1]localhost:$tls12" \
  "Trying 127.0.0.1:$tls12..." "Established connection to localhost (127.0.0.1 port $tls12)" \
  "> Host: localhost:$https" "> Alt-Used: localhost:$tls12" \
  "Connection #0 to host localhost:$https left intact"
# shellcheck disable=SC2086
check "  on one connection for two transfers" 0 "$(printf '%s\n%s' "$moved" "$moved")" -sSv $aca \
  --alt-svc "$alt" "https://localhost:$https/alt-used" "https://localhost:$https/alt-used"
stderr_order "    which the second reuses" "Alt-svc connecting from [h1]localhost:$https" \
  "Alt-svc connecting from [h1]localhost:$https" \
  "Reusing existing https: connection with host localhost"
# shellcheck disable=SC2086
check "  but not with --http1.0" 0 "$stayed" -sS $aca --http1.0 --alt-svc "$alt" \
  "https://localhost:$https/alt-used"
# shellcheck disable=SC2086
check "  nor when a --connect-to rule matches" 0 "$stayed" -sSv $aca --alt-svc "$alt" \
  --connect-to "localhost:$https:localhost:$https" "https://localhost:$https/alt-used"
stderr_lacks "    which says nothing of it" "Alt-svc connecting"
# shellcheck disable=SC2086
check "  but when another one does" 0 "$moved" -sS $aca --alt-svc "$alt" \
  --connect-to "other.example:1:localhost:$https" "https://localhost:$https/alt-used"
# shellcheck disable=SC2086
check "  nor for plain HTTP" 0 "alt" -sS --alt-svc "$alt" "http://localhost:$http/alt-svc?clear"
file_match "    whose header counts for nothing" "$alt" "^h1 localhost $https h1 localhost $tls12 "
# As curl's tool, a transfer reads the file before the transfer before it writes it.
rm -f "$alt"
# shellcheck disable=SC2086
check "  not for the next transfer of the run" 0 "$(printf 'alt\n%s' "$stayed")" -sS $aca \
  --alt-svc "$alt" "https://localhost:$https/alt-svc?$ALT" "https://localhost:$https/alt-used"
file_lacks "    which writes its own cache over that one" "$alt" "localhost $tls12"
rm -f "$alt"
# shellcheck disable=SC2086
check "  but for the one after it" 0 "$(printf 'alt\n%s\n%s' "$stayed" "$moved")" -sS $aca \
  --alt-svc "$alt" "https://localhost:$https/alt-svc?$ALT" \
  "https://localhost:$https/alt-used" "https://localhost:$https/alt-used"
rm -f "$alt"
# shellcheck disable=SC2086
check "  but for a redirect of the transfer" 0 "$moved" -sSL $aca --alt-svc "$alt" \
  "https://localhost:$https/alt-svc-to?$ALT"
# shellcheck disable=SC2086
check "  and with an empty name, in memory" 0 "$moved" -sSL $aca --alt-svc "" \
  "https://localhost:$https/alt-svc-to?$ALT"
# shellcheck disable=SC2086
check "  but not without --alt-svc" 0 "$stayed" -sSL $aca "https://localhost:$https/alt-svc-to?$ALT"
alt_file "h1 localhost $https h1 localhost 1 DATE 0 0"
# shellcheck disable=SC2086
check "an alternative that does not answer" 7 "" -sS $aca --alt-svc "$alt" \
  "https://localhost:$https/alt-used"
stderr_has "  fails as curl" "curl: (7) Failed to connect to localhost:$https via localhost:1 after"
# An entry for another HTTP version switches the transfer to it: HTTP/2 alone, which the server
# does not speak, so the request goes with HTTP/1.1.
alt_file "h1 localhost $https h2 localhost $tls12 DATE 0 0"
# shellcheck disable=SC2086
check "an entry for HTTP/2" 0 "$moved" -sSv $aca --alt-svc "$alt" "https://localhost:$https/alt-used"
stderr_has "  as curl says it" "Alt-svc connecting from [h1]localhost:$https to [h2]localhost:$tls12"
stderr_has "  offers HTTP/2 alone" "ALPN: curl offers h2"
stderr_lacks "    and not HTTP/1.1" "ALPN: curl offers h2,http/1.1"
# shellcheck disable=SC2086
check "  and so does the next request of the transfer" 0 "TLSv1.3 - 127.0.0.1:$https" -sSvL $aca \
  --alt-svc "$alt" "https://localhost:$https/to?https://127.0.0.1:$https/alt-used"
stderr_lacks "    to the next origin too" "ALPN: curl offers h2,http/1.1"
# shellcheck disable=SC2086
check "  not with --http1.1" 0 "$stayed" -sS --http1.1 $aca --alt-svc "$alt" \
  "https://localhost:$https/alt-used"
alt_file "h2 localhost $https h1 localhost $tls12 DATE 0 0"
# shellcheck disable=SC2086
check "an entry from HTTP/2 to HTTP/1.1" 0 "$moved" -sSv $aca --alt-svc "$alt" \
  "https://localhost:$https/alt-used"
stderr_has "  offers HTTP/1.1 alone" "ALPN: curl offers http/1.1"
alt_file "h1 localhost $https h1 localhost $https DATE 0 0"
# shellcheck disable=SC2086
check "an entry for the origin itself" 0 "$stayed" -sSv $aca --alt-svc "$alt" \
  "https://localhost:$https/alt-used"
stderr_has "  makes its version the first, here alone" "ALPN: curl offers http/1.1"
stderr_lacks "  with no line" "Alt-svc connecting"
# The file: comments, lines that libcurl cannot read, an expired entry, CRLF.
alt_file "# a comment" "junk" "h1 localhost $https h1 localhost $tls12 DATE 0 1" \
  "h1 localhost $https h1 localhost $tls12 \"20000101 00:00:00\" 0 0" \
  "h1 localhost $https h1 localhost $tls12 DATE 2 0" "h0 localhost $https h1 localhost $tls12 DATE 0 0"
printf '  h1 localhost %s h1 localhost %s "20991231 00:00:00" 1 0\r\n' "$https" "$tls12" >> "$alt"
printf 'h1 [::1] %s h1 [::1] %s "20991231 00:00:00" 0 0' "$https" "$tls12" >> "$alt"
# shellcheck disable=SC2086
check "a file with lines to skip" 0 "$moved" -sS $aca --alt-svc "$alt" \
  "https://localhost:$https/alt-used"
if [ "$(grep -c '^h' "$alt")" = 2 ]; then
  echo "ok     keeps the entries"
else
  echo "FAIL   keeps the entries:"
  sed 's/^/     /' "$alt"
  fail=1
fi
file_match "    with persist" "$alt" "^h1 localhost $https h1 localhost $tls12 \"20991231 00:00:00\" 1 0\$"
file_match "    and IPv6 addresses in brackets" "$alt" \
  "^h1 \\[::1\\] $https h1 \\[::1\\] $tls12 \"20991231 00:00:00\" 0 0\$"
printf '#%05000d\n' 0 > "$alt"
# shellcheck disable=SC2086
check "a line too long" 100 "000" -sS -w '%{http_code}' --retry 2 $aca --alt-svc "$alt" \
  "https://localhost:$https/alt-used" "https://localhost:$https/alt-used"
stderr_has "  fails the transfer before it starts" \
  "curl: (100) A value or data field grew larger than allowed"
# The header: clear, several alternatives, several headers, values that libcurl skips.
alt_file "h1 localhost $https h1 localhost $tls12 DATE 0 0" "h1 other.example 1 h1 localhost 2 DATE 0 0"
# shellcheck disable=SC2086
check "Alt-Svc: clear" 0 "alt" -sS $aca --alt-svc "$alt" "https://localhost:$https/alt-svc?clear"
file_lacks "  takes the entries of the origin off" "$alt" "localhost $https"
file_match "  and keeps the others" "$alt" "^h1 other.example 1 h1 localhost 2 "
alt_file "h1 other.example 1 h1 localhost 2 DATE 0 0"
# shellcheck disable=SC2086
check "several alternatives" 0 "alt" -sSv $aca --alt-svc "$alt" \
  "https://localhost:$https/alt-svc?h2%3D%22%3A1%22%3B%20ma%3D60%3B%20persist%3D1%2C%20foo%3D%22%3A3%22%2C%20h3%3D%22other.example%3A4%22"
stderr_order "  as curl says them" "Added alt-svc: localhost:1 over h2" \
  "Added alt-svc: other.example:4 over h3"
file_match "  with persist" "$alt" "^h1 localhost $https h2 localhost 1 \"[0-9 :]*\" 1 0\$"
file_match "  and HTTP/3" "$alt" "^h1 localhost $https h3 other.example 4 \"[0-9 :]*\" 0 0\$"
# An entry for HTTP/3 would send the requests after it to port 2 over QUIC: they go with
# --http1.1, which keeps them on the origin.
alt_file
# shellcheck disable=SC2086
check "a second Alt-Svc header" 0 "alt" -sS $aca --alt-svc "$alt" \
  "https://localhost:$https/alt-svc?h2%3D%22%3A1%22%0Ah3%3D%22%3A2%22"
file_lacks "  replaces the first" "$alt" "localhost $https h2 localhost 1 "
file_match "  with its own" "$alt" "^h1 localhost $https h3 localhost 2 "
# shellcheck disable=SC2086
check "a bad host name" 0 "alt" -sSv $aca --http1.1 --alt-svc "$alt" \
  "https://localhost:$https/alt-svc?h2%3D%22bad%20host%3A1%22"
stderr_has "  as curl says it" "Bad alt-svc hostname, ignoring."
# shellcheck disable=SC2086
check "a bad port" 0 "alt" -sSv $aca --http1.1 --alt-svc "$alt" \
  "https://localhost:$https/alt-svc?h2%3D%22%3A99999%22"
stderr_has "  as curl says it" "Unknown alt-svc port number, ignoring."
file_match "  keeps the entries before" "$alt" "^h1 localhost $https h3 localhost 2 "
# --libcurl writes the file.
# shellcheck disable=SC2086
src=$("$curl" -sS $aca --alt-svc "$alt" --libcurl - -o /dev/null "https://localhost:$https/" 2>&1)
if printf '%s\n' "$src" | grep -qF "CURLOPT_ALTSVC, \"$alt\");"; then
  echo "ok   --libcurl writes CURLOPT_ALTSVC"
else
  echo "FAIL --libcurl writes CURLOPT_ALTSVC:"
  printf '%s\n' "$src" | sed 's/^/     /'
  fail=1
fi

# --parallel: the transfers run at the same time. /late-head sends its head after 1.5 seconds.
# securl opens a connection for each transfer at once, as curl does with --parallel-immediate:
# without it, curl holds a transfer until the connection of an earlier one to the same host
# shows whether it multiplexes. So the checks give it.
# timed NAME EXIT OUTPUT MIN MAX ARGS...: as check, and the run takes MIN to MAX milliseconds.
timed() {
  name=$1
  want_exit=$2
  want_out=$3
  min=$4
  max=$5
  shift 5
  t0=$(date +%s%N)
  out=$("$curl" "$@" 2> "$work/stderr")
  got=$?
  ms=$(( ($(date +%s%N) - t0) / 1000000 ))
  if [ "$got" -ne "$want_exit" ] || [ "$out" != "$want_out" ] || [ "$ms" -lt "$min" ] \
     || [ "$ms" -gt "$max" ]; then
    echo "FAIL $name: exit $got (want $want_exit), output '$out' (want '$want_out')," \
      "$ms ms (want $min to $max)"
    sed 's/^/     stderr: /' "$work/stderr" | head -20
    fail=1
  else
    echo "ok   $name"
  fi
}
late="http://127.0.0.1:$http/late-head"
three="late
late
late"
pz="-Z --parallel-immediate"
# shellcheck disable=SC2086
timed "--parallel runs the transfers at the same time" 0 "$three" 1400 2900 -sS $pz \
  "$late" "$late" "$late"
# shellcheck disable=SC2086
timed "  at most --parallel-max at once" 0 "$three" 2900 4400 -sS $pz --parallel-max 2 \
  "$late" "$late" "$late"
# shellcheck disable=SC2086
timed "  and --parallel-max-host to one host" 0 "$three" 4400 5900 -sS $pz \
  --parallel-max-host 1 "$late" "$late" "$late"
# shellcheck disable=SC2086
timed "  which leaves other hosts alone" 0 "$three" 2900 4400 -sS $pz --parallel-max-host 1 \
  "$late" "$late" "http://localhost:$http/late-head"
check "  the exit code of the last transfer that failed" 7 "hello over tls" -sS -Z \
  "http://127.0.0.1:1/" "http://127.0.0.1:$http/"
check "  and with --fail-early" 7 "" -sS -Z --fail-early "http://127.0.0.1:1/" "$late"
stderr_has "  which stops the other transfer, with curl's line" \
  "curl: (42) Transfer aborted due to critical error in another transfer"
jar=$work/parallel-jar
rm -f "$jar"
check "  one cookie jar for all" 0 "" -sS -Z -c "$jar" "http://127.0.0.1:$http/cookies-50-bad" \
  "http://localhost:$http/cookies-50-bad"
file_match "  with the cookie of each" "$jar" "^127\.0\.0\.1	FALSE	/	FALSE	0	ok	1\$"
file_match "  of both hosts" "$jar" "^localhost	FALSE	/	FALSE	0	ok	1\$"
# shellcheck disable=SC2086
"$curl" $pz "$late" "$late" -o /dev/null -o /dev/null 2> "$work/meter"
if tr '\r' '\n' < "$work/meter" | grep -qE '^-- +-- +0 +0 +2 +2 '; then
  echo "ok     the meter counts 2 transfers live"
else
  echo "FAIL   the meter counts 2 transfers live:"
  tr '\r' '\n' < "$work/meter" | sed 's/^/     /'
  fail=1
fi

# --haproxy-protocol: the PROXY line goes first on a new connection, after any proxy and before
# TLS, with the two ends of the TCP connection. The server shows N for the source port.
ca="--cacert $certs/ca.pem"
hp="https://localhost:$haproxy/haproxy"
# shellcheck disable=SC2086
check "--haproxy-protocol, before TLS" 0 "PROXY TCP4 127.0.0.1 127.0.0.1 N $haproxy" -sS $ca \
  --haproxy-protocol "$hp"
# shellcheck disable=SC2086
check "--haproxy-clientip names an IPv6 address" 0 \
  "PROXY TCP6 2001:db8::1 2001:db8::1 N $haproxy" -sS $ca --haproxy-clientip 2001:db8::1 "$hp"
# shellcheck disable=SC2086
check "--haproxy-protocol in a CONNECT tunnel" 0 "PROXY TCP4 127.0.0.1 127.0.0.1 N $proxy" \
  -sS $ca --haproxy-protocol -x "127.0.0.1:$proxy" "$hp"
# shellcheck disable=SC2086
check "--haproxy-protocol through an HTTPS proxy" 0 \
  "PROXY TCP4 127.0.0.1 127.0.0.1 N $tlsproxy" -sS $ca --proxy-cacert "$certs/ca.pem" \
  --haproxy-protocol -x "https://localhost:$tlsproxy" "$hp"
# shellcheck disable=SC2086
check "--haproxy-protocol after a SOCKS proxy" 0 "PROXY TCP4 127.0.0.1 127.0.0.1 N $socks" \
  -sS $ca --haproxy-protocol -x "socks5h://127.0.0.1:$socks" "$hp"
# shellcheck disable=SC2086
check "--haproxy-protocol: one line for a reused connection" 0 \
  "$(two "PROXY TCP4 127.0.0.1 127.0.0.1 N $haproxy" 1)
$(two "PROXY TCP4 127.0.0.1 127.0.0.1 N $haproxy" 0)" -sS $ca --haproxy-protocol -w "$nc" \
  "$hp" "$hp"
# --interface and --local-port bind the local end of the connection, to the server or the proxy.
# shellcheck disable=SC2086
check "--interface over TLS" 0 "127.0.0.1" -sS $ca --interface 127.0.0.1 -o /dev/null \
  -w '%{local_ip}' "https://localhost:$https/"
# shellcheck disable=SC2086
check "--interface of the other family" 7 "" -sS $ca --interface ::1 "https://127.0.0.1:$https/"
# shellcheck disable=SC2086
check "--interface with no such host" 45 "" -sS $ca --interface no-such-host.invalid \
  "https://127.0.0.1:$https/"
stderr_has "  with curl's message" "Failed binding local connection end"
check "--local-port binds the connection to the proxy" 0 "$proxy" -sSk -x "127.0.0.1:$proxy" \
  --local-port 45100-45199 -o /dev/null -w '%{remote_port}' "https://localhost:$https/"
check "reuse: the same --local-port" 0 "$(two 1 0)" -sSk --local-port 45200-45299 \
  -o /dev/null -o /dev/null -w "$nc" "https://localhost:$https/" "https://localhost:$https/"
check "reuse: a bound connection for a request with no --local-port" 0 "$(two 1 0)" -sSk \
  --local-port 45300-45399 -o /dev/null -w "$nc" "https://localhost:$https/" --next -k \
  -o /dev/null -w "$nc" "https://localhost:$https/"
check "reuse: none for another --interface" 0 "$(two 1 1)" -sSk --interface 127.0.0.1 \
  -o /dev/null -w "$nc" "https://127.0.0.1:$https/" --next -k --interface 'host!127.0.0.1' \
  -o /dev/null -w "$nc" "https://127.0.0.1:$https/"
check "reuse: none for a --local-port that the first did not have" 0 "$(two 1 1)" -sSk \
  -o /dev/null -w "$nc" "https://localhost:$https/" --next -k --local-port 45400-45499 \
  -o /dev/null -w "$nc" "https://localhost:$https/"

# -v as in curl 8.23: the lines about credentials, cookies, SOCKS, the DNS cache, the bind, the
# errors, and what becomes of the connection.
check "-v names the credentials of the server" 0 "" -sv -u a:b -o /dev/null \
  "http://127.0.0.1:$http/"
stderr_has "  with the user" "* Server auth using Basic with user 'a'"
check "  and of a proxy" 0 "" -sv -U p:q -x "127.0.0.1:$proxy" -o /dev/null \
  "http://127.0.0.1:$http/"
stderr_has "  with its user" "* Proxy auth using Basic with user 'p'"
stderr_has "  and the connection that stays is to the proxy" \
  "* Connection #0 to host 127.0.0.1:$proxy left intact"
check "-v says what the cookie engine did" 0 "" -sv -b "" -o /dev/null \
  "http://127.0.0.1:$http/cookies-50-bad"
stderr_has "  with a cookie that it drops" \
  "* skipped cookie with bad tailmatch domain: elsewhere.example"
if tr -d '\r' < "$work/stderr" | grep -A2 -m1 "skipped cookie" \
   | grep -q "^< Set-Cookie: bad0=1"; then
  echo "ok     before the header of the cookie"
else
  echo "FAIL   before the header of the cookie"
  fail=1
fi
stderr_has "  and one that it takes" '* Added cookie ok="1" for domain 127.0.0.1, path /, expire 0'
check "-v of a SOCKS4 proxy" 0 "" -sv --socks4 "127.0.0.1:$socks" -o /dev/null \
  "http://localhost:$http/"
stderr_has "  with the lookup of the server" "* Host localhost:$http was resolved."
opened="^\* Opened SOCKS connection from 127\.0\.0\.1 port [0-9]+ to localhost port $http"
stderr_matches "  and the connection that it opened" "$opened \(via 127\.0\.0\.1 port $socks\)"
check "-v: an address in the DNS cache" 0 "" -sv -H "Connection: close" -o /dev/null -o /dev/null \
  "http://127.0.0.1:$http/" "http://127.0.0.1:$http/"
stderr_has "  is found there the second time" "* Hostname 127.0.0.1 was found in DNS cache"
check "-v of --interface" 0 "" -sv --interface 127.0.0.1 -o /dev/null "http://127.0.0.1:$http/"
stderr_has "  with the address of the interface" \
  "* Name '127.0.0.1' family 2 resolved to '127.0.0.1' family 2"
stderr_has "  and the port" "* Local port: 0"
check "-v of a URL that libcurl refuses" 3 "" -sv -g "http://[1:2:3]:1/"
stderr_has "  with its line" "* URL rejected: Bad IPv6 address"
check "-v of a chunk size that does not fit" 56 "" -sv "http://127.0.0.1:$http/huge-chunk"
stderr_has "  with the line of the chunked decoder" \
  "* Illegal or missing hexadecimal sequence in chunked-encoding"
check "-v of a gzip body cut short" 61 "" -sv --compressed -o /dev/null \
  "http://127.0.0.1:$http/gzip-cut"
stderr_has "  keeps the connection" "* Connection #0 to host 127.0.0.1:$http left intact"
check "-v of six encodings" 61 "" -sv --compressed -o /dev/null "http://127.0.0.1:$http/six"
stderr_lacks "  stops before their header" "< Content-Encoding"
check "-v of a 416 to -C" 0 "416" -sv -C - -o "$work/part" -w '%{http_code}' \
  "http://127.0.0.1:$http/ranged"
stderr_has "  ignores its body" "* setting size while ignoring"
stderr_has "  and keeps the connection" "* Connection #0 to host 127.0.0.1:$http left intact"
check "-v of a Unix-domain socket that is not there" 7 "" -sv --unix-socket "$work/no-such.sock" \
  "http://example.com/"
stderr_has "  fails at once" "* Immediate connect fail for "
echo "older" > "$work/jdir/named.txt"
check "-J and a file that is there" 23 "" -sS -J -O --output-dir "$work/jdir" \
  "http://127.0.0.1:$http/cd/file"
stderr_has "  fail at the header, with curl's message" "client returned ERROR on write of 55 bytes"
curl_env="COLUMNS=40"
check "a message longer than the terminal" 2 "" -sS --cacert no-such-file.pem \
  "https://localhost:$https/"
curl_env=
stderr_has "  is cut at a blank" "curl: provided to --cacert does not"

# A jar of many cookies loads and saves in a time that grows with its size, not its square.
python3 -I -c '
import sys
with open(sys.argv[1], "w") as f:
    for i in range(30000):
        f.write("h%d.example.com\tFALSE\t/p%d\tFALSE\t0\tname%d\tv%d\n" % (i % 300, i % 7, i, i))
' "$work/jar30k"
check "a jar of 30000 cookies" 0 "" -sS -b "$work/jar30k" -c "$work/jar30k.out" -o /dev/null \
  "http://127.0.0.1:$http/"
if [ "$(grep -c "	name" "$work/jar30k.out")" = 30000 ]; then
  echo "ok     saves them all"
else
  echo "FAIL   saves them all"
  fail=1
fi

# libcurl counts the cookies of Set-Cookie lines in a file against its limit of 50 for a
# response, and once that is full it takes no more cookies from the files. A domain in such a
# line always matches its subdomains too, also an address.
python3 -I -c '
import sys
with open(sys.argv[1], "w") as f:
    f.write("Set-Cookie: ip=1; domain=127.0.0.1; path=/\n")
    for i in range(54):
        f.write("Set-Cookie: f%d=1; domain=example.com; path=/\n" % i)
    f.write("example.com\tFALSE\t/\tFALSE\t0\tlast\t1\n")
' "$work/jar55"
check "a cookie file with 55 Set-Cookie lines" 0 "" -sS -b "$work/jar55" -c "$work/jar55.out" \
  -o /dev/null "http://127.0.0.1:$http/"
if [ "$(grep -c "	1$" "$work/jar55.out")" = 50 ] && ! grep -q "	last	" "$work/jar55.out"; then
  echo "ok     takes 50 of them, and nothing after"
else
  echo "FAIL   takes 50 of them, and nothing after"
  fail=1
fi
if grep -q "^\.127\.0\.0\.1	TRUE	/	FALSE	0	ip	1$" "$work/jar55.out"; then
  echo "ok     with the domain of an address for its subdomains"
else
  echo "FAIL   with the domain of an address for its subdomains"
  fail=1
fi

# A connect that the system refuses at once: there is no TCP to the broadcast address. Linux
# says that the network is unreachable, and macOS that the family is not supported.
broadcast="Network is unreachable"
if [ "$(uname -s)" = Darwin ]; then
  broadcast="Address family not supported by protocol"
fi
check "-v of a connect that fails at once" 7 "" -sv "http://255.255.255.255:80/"
stderr_has "  says so" "* Immediate connect fail for 255.255.255.255: $broadcast"
stderr_has "  and names the any address" \
  "* connect to 255.255.255.255 port 80 from 0.0.0.0 port 0 failed: $broadcast"

# --interface with an interface binds the socket to that network device, as curl does.
check "--interface of an interface" 0 "127.0.0.1" -sS --interface "if!$loop_if" -o /dev/null \
  -w '%{local_ip}' "http://127.0.0.1:$http/"
check "  and -v" 0 "" -sv --interface "if!$loop_if" -o /dev/null "http://127.0.0.1:$http/"
stderr_has "  says so" "* socket successfully bound to interface '$loop_if'"
stderr_lacks "  and binds no port" "* Local port:"
check "  and a plain name of one" 0 "127.0.0.1" -sS --interface "$loop_if" -o /dev/null \
  -w '%{local_ip}' "http://127.0.0.1:$http/"
check "  and an interface that is not there" 45 "" -sv --interface 'if!no-such-if' \
  "http://127.0.0.1:$http/"
stderr_has "  with curl's line" \
  "* Could not bind to interface 'no-such-if' with errno $no_device"

# -w '%{json}': all of curl's 68 variables, sorted, and curl_version last. json_is NAME FIELDS
# EXPECTED CURL_ARGUMENTS... checks the values of FIELDS, as name=value with spaces between.
json_is() {
  name=$1
  fields=$2
  want=$3
  shift 3
  timeout 20 "$curl" -s -o /dev/null -w '%{json}' "$@" > "$work/json" 2> "$work/stderr"
  got=$(python3 -I -c '
import json, sys
d = json.load(open(sys.argv[1]))
k = list(d)
if len(k) != 69 or k[:-1] != sorted(k[:-1]) or k[-1] != "curl_version":
    print("names:", k)
print(" ".join("%s=%s" % (n, json.dumps(d[n])) for n in sys.argv[2].split()))
' "$work/json" "$fields" 2>&1)
  if [ "$got" != "$want" ]; then
    echo "FAIL $name: '$got' (want '$want')"
    sed 's/^/     stderr: /' "$work/stderr"
    fail=1
  else
    echo "ok   $name"
  fi
}
f='http_code http_version exitcode errormsg scheme method conn_id xfer_id urlnum remote_port'
f="$f url.host url.port url.path url.query url.fragment url.user urle.path content_type"
f="$f redirect_url num_connects proxy_used ssl_verify_result tls_earlydata ftp_entry_path"
# shellcheck disable=SC2086
json_is "%{json} of an HTTPS transfer" "$f" "http_code=404 http_version=\"1.1\" exitcode=0 \
errormsg=null scheme=\"https\" method=\"GET\" conn_id=0 xfer_id=0 urlnum=0 remote_port=$https \
url.host=\"localhost\" url.port=\"$https\" url.path=\"/\" url.query=\"a=1\" url.fragment=\"f\" \
url.user=null urle.path=\"/\" content_type=null redirect_url=null num_connects=1 \
proxy_used=0 ssl_verify_result=0 tls_earlydata=0 ftp_entry_path=null" \
  $ca "https://localhost:$https/?a=1#f"
v='exitcode ssl_verify_result proxy_ssl_verify_result proxy_used'
json_is "  -k: OpenSSL's result of the check" "$v" \
  "exitcode=0 ssl_verify_result=20 proxy_ssl_verify_result=0 proxy_used=0" \
  -k "https://localhost:$https/"
json_is "  a certificate that the check refuses" "$v" \
  "exitcode=60 ssl_verify_result=20 proxy_ssl_verify_result=0 proxy_used=0" \
  "https://localhost:$https/"
# shellcheck disable=SC2086
json_is "  a certificate for another name: curl's own check comes first" "$v" \
  "exitcode=60 ssl_verify_result=1 proxy_ssl_verify_result=0 proxy_used=0" $ca \
  --resolve "other.example:$https:127.0.0.1" "https://other.example:$https/"
# shellcheck disable=SC2086
json_is "  a pinned key that does not match, after the check" "$v" \
  "exitcode=90 ssl_verify_result=0 proxy_ssl_verify_result=0 proxy_used=0" $ca \
  --pinnedpubkey "sha256//AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=" "https://localhost:$https/"
# shellcheck disable=SC2086
json_is "  through an HTTP proxy" "$v remote_port" \
  "exitcode=0 ssl_verify_result=0 proxy_ssl_verify_result=0 proxy_used=1 remote_port=$proxy" \
  $ca -x "127.0.0.1:$proxy" "https://localhost:$https/"
# shellcheck disable=SC2086
json_is "  through an HTTPS proxy with --proxy-insecure" "$v" \
  "exitcode=0 ssl_verify_result=0 proxy_ssl_verify_result=20 proxy_used=1" \
  $ca -x "https://localhost:$tlsproxy" --proxy-insecure "https://localhost:$https/"
json_is "  the user and the password of the URL, as it writes them" \
  'scheme url.user url.password ssl_verify_result' \
  'scheme="http" url.user="u%41" url.password="p" ssl_verify_result=0' \
  "http://u%41:p@127.0.0.1:$http/"
json_is "  a connect that fails" \
  'exitcode http_code http_version method conn_id remote_port local_port local_ip num_connects' \
  "exitcode=7 http_code=0 http_version=\"0\" method=\"GET\" conn_id=0 remote_port=-1 \
local_port=-1 local_ip=\"\" num_connects=0" "http://127.0.0.1:1/"
# shellcheck disable=SC2086
check "%{xfer_id} and %{conn_id} of two transfers on one connection" 0 "0 0 0 1 0
1 1 0 0 0" -s $ca -o /dev/null -o /dev/null \
  -w '%{xfer_id} %{urlnum} %{conn_id} %{num_connects} %{speed_upload}\n' \
  "https://localhost:$https/" "https://localhost:$https/"
check "%{url.port} is the default one, and %{url.path} has no dot segments" 0 "80 80 http /b |0" \
  -s -o /dev/null --connect-to "::127.0.0.1:$http" \
  -w '%{url.port} %{urle.port} %{url.scheme} %{url.path} %{ftp_entry_path}|%{tls_earlydata}\n' \
  "web.example/a/../b"
check "%{filename_effective} when the connect fails" 7 "[y.txt][y.txt][/dev/null][]" -s \
  -w '[%{filename_effective}]' -O "http://127.0.0.1:1/x/y.txt" --next -s -J -O \
  -w '[%{filename_effective}]' "http://127.0.0.1:1/x/y.txt" --next -s -o /dev/null \
  -w '[%{filename_effective}]' "http://127.0.0.1:1/" --next -s -w '[%{filename_effective}]' \
  "http://127.0.0.1:1/"
# shellcheck disable=SC2086
check "%{url_effective} keeps the fragment, and a redirect takes the one of its Location" 0 \
  "http://127.0.0.1:$http/?a=1#f f|https://localhost:$https/ " -s -o /dev/null \
  -w '%{url_effective} %{urle.fragment}|' "http://127.0.0.1:$http/?a=1#f" --next -s -L $ca \
  -o /dev/null -w '%{url_effective} %{urle.fragment}' "http://127.0.0.1:$http/to-https#g"
check "%{url.host} of a URL that does not parse" 3 "|local host|0|-1||" -s \
  -w '%{url.host}|%{url}|%{xfer_id}|%{conn_id}|%{scheme}|%{url_effective}\n' "local host"

# The zone of an IPv6 address, as in [::1%25lo]: the connect has the scope id of the zone, and
# a link-local address with none gets the one of an interface, as in curl 8.23. A server on ::
# answers on ::1 and on the link-local addresses.
if python3 -c 'import socket; socket.socket(socket.AF_INET6).bind(("::1", 0))' 2> /dev/null; then
  rm -f "$work/v6port"
  python3 -I -c '
import http.server, os, socket, sys
class Server(http.server.ThreadingHTTPServer):
    address_family = socket.AF_INET6
class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Length", "2")
        self.end_headers()
        self.wfile.write(b"ok")
    def log_message(self, *args):
        pass
server = Server(("::", 0), Handler)
with open(sys.argv[1] + ".tmp", "w") as f:
    f.write(str(server.server_address[1]))
os.rename(sys.argv[1] + ".tmp", sys.argv[1])
server.serve_forever()
' "$work/v6port" &
  v6server=$!
  tries=0
  while [ ! -s "$work/v6port" ] && [ $tries -lt 300 ]; do
    sleep 0.1
    tries=$((tries + 1))
  done
  v6=$(cat "$work/v6port")
  check "a zone that names an interface" 0 "ok" -sv "http://[::1%25$loop_if]:$v6/"
  stderr_has "  connects with its scope id" "*   Trying [::1]:$v6 scope_id=$loop_index..."
  check "  and a zone that is its number" 0 "ok" -sv "http://[::1%25$loop_index]:$v6/"
  stderr_has "  the same" "*   Trying [::1]:$v6 scope_id=$loop_index..."
  check "  and a zone that names no interface" 0 "ok" -sv "http://[::1%25no-such-if]:$v6/"
  stderr_has "  with none" "*   Trying [::1]:$v6..."
  check "reuse: a zone with the same scope id" 0 "$(two 1 0)" -s -o /dev/null -o /dev/null -w "$nc" \
    "http://[::1%25$loop_if]:$v6/" "http://[::1%25$loop_index]:$v6/"
  check "reuse: none for another zone" 0 "$(two 1 1)" -s -o /dev/null -o /dev/null -w "$nc" \
    "http://[::1%25$loop_if]:$v6/" "http://[::1]:$v6/"
  check "--interface of an interface over IPv6" 0 "::1" -sS --interface "if!$loop_if" -o /dev/null \
    -w '%{local_ip}' "http://[::1]:$v6/"
  # A link-local address of an interface that is up and not the loopback one, from
  # /proc/net/if_inet6 (scope 20 is link), and the number of such interfaces. For an address
  # with no zone, libcurl takes the first of them in the order of getifaddrs(), which the
  # kernel does not keep by index, so the check of that needs just one.
  ll=$(python3 -I -c '
import ipaddress
best = None
names = set()
for line in open("/proc/net/if_inet6"):
    hexaddr, index, _, scope, _, name = line.split()
    if scope != "20" or name == "lo":
        continue
    if not int(open("/sys/class/net/%s/flags" % name).read(), 16) & 1:
        continue
    names.add(name)
    if best is None or int(index, 16) < best[0]:
        text = ":".join(hexaddr[i:i + 4] for i in range(0, 32, 4))
        best = (int(index, 16), ipaddress.ip_address(text), name)
if best:
    print(*best, len(names))
' 2> /dev/null)
  if [ -n "$ll" ]; then
    # shellcheck disable=SC2086
    set -- $ll
    llindex=$1
    lladdr=$2
    llname=$3
    llcount=$4
    check "a link-local address with its zone" 0 "ok" -sv "http://[$lladdr%25$llname]:$v6/"
    stderr_has "  connects with its scope id" "*   Trying [$lladdr]:$v6 scope_id=$llindex..."
    stderr_has "  and names the local end without it" "from $lladdr port"
    if [ "$llcount" = 1 ]; then
      check "  and with no zone" 0 "ok" -sv "http://[$lladdr]:$v6/"
      stderr_has "  gets the one of the interface" \
        "* determined scope_id=$llindex for link-local address from local interface"
    else
      echo "skip   and with no zone: $llcount interfaces have a link-local address"
    fi
    check "  and --interface of the interface" 0 "$lladdr" -sS --interface "if!$llname" \
      -o /dev/null -w '%{local_ip}' "http://[$lladdr%25$llname]:$v6/"
    # On that device, the socket cannot reach 127.0.0.1, which is on lo.
    "$curl" -sS -m 2 --interface "if!$llname" "http://127.0.0.1:$http/" > /dev/null 2>&1
    got=$?
    if [ "$got" = 28 ] || [ "$got" = 7 ]; then
      echo "ok     and with it 127.0.0.1 is out of reach"
    else
      echo "FAIL   and with it 127.0.0.1 is out of reach: exit $got (want 28 or 7)"
      fail=1
    fi
  else
    echo "skip link-local addresses: no interface with one"
  fi
  kill $v6server 2> /dev/null
fi

exit $fail
