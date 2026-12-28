#!/bin/sh
# The HTTP/3 tests of securl: each case runs build/securl against tests/h3/server.py, an HTTP/3
# server built on aioquic, and checks the exit code and the output. The first run makes a
# Python virtualenv with aioquic in build/h3-venv (it needs pip and PyPI).
#
#   tests/h3/run.sh
#   CURL=/path/to/curl tests/h3/run.sh     # the same checks against a curl with HTTP/3
set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
curl=${CURL:-${SECURL:-$root/build/securl}}
certs=$root/tests/tls/certs
work=$root/build/h3-tests
# securl reads ~/.curlrc as curl does: a home of its own keeps the config file of the user
# out of the checks.
HOME=$work/home
export HOME
unset CURL_HOME XDG_CONFIG_HOME
venv=$root/build/h3-venv
mkdir -p "$work"
if [ ! -x "$venv/bin/python" ] || ! "$venv/bin/python" -c "import aioquic" 2>/dev/null; then
  python3 -m venv "$venv" && "$venv/bin/pip" install -q aioquic || {
    echo "cannot install aioquic"; exit 1; }
fi
: > "$work/ports"
"$venv/bin/python" "$here/server.py" "$certs" "$work/ports" 2> "$work/server.log" &
server=$!
trap 'kill $server 2>/dev/null' EXIT
tries=0
while [ ! -s "$work/ports" ] && [ $tries -lt 100 ]; do
  sleep 0.1
  tries=$((tries + 1))
done
read -r port silent proxy tls_proxy auth_proxy < "$work/ports"
# A UDP port where nothing listens: the system answers with ICMP, which a connected socket sees.
closed=$(python3 -c 'import socket; s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
base="https://localhost:$port"
ip="https://127.0.0.1:$port"
ca="--cacert $certs/ca.pem"
h3="--http3-only"
# With --http3, TCP starts when QUIC has no answer after half the happy eyeballs time, 100 ms.
# 4 s gives a slow machine, such as one under qemu, the time to finish QUIC first. The same
# goes for the next address with --http3-only.
slow="--happy-eyeballs-timeout-ms 4000"

fail=0
# check NAME EXPECTED_EXIT EXPECTED_STDOUT CURL_ARGUMENTS...
check() {
  name=$1
  want_exit=$2
  want_out=$3
  shift 3
  out=$(timeout 60 "$curl" "$@" 2> "$work/stderr")
  got=$?
  if [ "$got" -ne "$want_exit" ] || [ "$out" != "$want_out" ]; then
    echo "FAIL $name: exit $got (want $want_exit), output '$out' (want '$want_out')"
    sed 's/^/     stderr: /' "$work/stderr" | head -30
    fail=1
  else
    echo "ok   $name"
  fi
}
# has NAME TEXT FILE: FILE holds TEXT.
has() {
  if grep -qF -- "$2" "$3"; then
    echo "ok   $1"
  else
    echo "FAIL $1: no '$2' in:"
    sed 's/^/     /' "$3" | head -30
    fail=1
  fi
}
# in_order NAME FILE TEXT...: FILE has lines that hold these texts, in this order.
in_order() {
  name=$1
  file=$2
  shift 2
  at=0
  for text in "$@"; do
    found=$(T="$text" awk -v from="$at" 'NR > from && index($0, ENVIRON["T"]) { print NR; exit }' \
      "$file")
    if [ -z "$found" ]; then
      echo "FAIL $name: no '$text' after line $at of:"
      sed 's/^/     /' "$file" | head -40
      fail=1
      return
    fi
    at=$found
  done
  echo "ok   $name"
}
# lacks NAME TEXT FILE: FILE does not hold TEXT.
# A file that is not there fails, as securl did not write it.
lacks() {
  if [ ! -f "$3" ]; then
    echo "FAIL $1: no file $3"
    fail=1
  elif grep -qF -- "$2" "$3"; then
    echo "FAIL $1: '$2' in:"
    sed 's/^/     /' "$3" | head -30
    fail=1
  else
    echo "ok   $1"
  fi
}

check "GET over HTTP/3" 0 "hello over h3
3 200" -sS $ca $h3 -w '%{http_version} %{http_code}' "$ip/"
check "  with -v" 0 "hello over h3" -sSv $ca $h3 "$base/"
has "  IPv6 first, where nothing listens" "QUIC: connection to ::1 port $port refused" \
  "$work/stderr"
has "  as curl says" "QUIC connect to ::1 port $port failed: Could not connect to server" \
  "$work/stderr"
has "  then IPv4" "Trying 127.0.0.1:$port..." "$work/stderr"
has "  the trust anchors" "* SSL Trust Anchors:" "$work/stderr"
has "  the handshake" "* SSL connection using TLSv1.3 / " "$work/stderr"
has "  the certificate" "subjectAltName: \"localhost\" matches cert's \"localhost\"" \
  "$work/stderr"
lacks "  no ALPN line" "ALPN" "$work/stderr"
has "  the connection" "* Established connection to localhost (127.0.0.1 port $port) from 127.0.0.1 port " \
  "$work/stderr"
has "  the stream" "* [HTTP/3] [0] OPENED stream for $base/" "$work/stderr"
has "  its fields" "* [HTTP/3] [0] [:authority: localhost:$port]" "$work/stderr"
has "  the request" "> GET / HTTP/3" "$work/stderr"
has "  the response" "< HTTP/3 200 " "$work/stderr"
has "  the reuse" "* Connection #0 to host localhost:$port left intact" "$work/stderr"
check "1 MiB" 0 "1048576" -sS $ca $h3 -o "$work/big" -w '%{size_download}' "$ip/big"
head -c 3000000 /dev/urandom > "$work/upload"
sum=$(sha256sum "$work/upload" | cut -d' ' -f1)
check "3 MB upload" 0 "3000000 $sum" -sS $ca $h3 -T "$work/upload" "$ip/echo"
# OpenSSL 4.1 sends datagrams of 1200 bytes. With third_party/openssl-patches, it probes the path
# after the handshake, and loopback carries 1452 bytes, the most that it tries.
check "  in datagrams of 1452 bytes" 0 "largest 1452, many above 1400 bytes" -sS $ca $h3 \
  -T "$work/upload" -o /dev/null "$ip/echo" --next -sS $ca $h3 "$ip/datagrams"
check "POST body" 0 "7 $(printf 'a=1&b=2' | sha256sum | cut -d' ' -f1)" -sS $ca $h3 \
  -d 'a=1&b=2' "$ip/echo"
check "HEAD" 0 "200" -sS $ca $h3 -I -o /dev/null -w '%{http_code}' "$ip/"
check "  with a body after all" 56 "" -sS $ca $h3 -I -o /dev/null "$ip/head-body"
has "  which nghttp3 refuses" "ngtcp2_conn_writev_stream returned error: ERR_CALLBACK_FAILURE" \
  "$work/stderr"
"$curl" -sS $ca $h3 -i "$ip/trailers" > "$work/trailers" 2>&1
has "trailers with -i" "x-checksum: abc" "$work/trailers"
has "  after the body" "body" "$work/trailers"
"$curl" -sS $ca $h3 -i "$ip/interim" 2>&1 | tr -d '\r' > "$work/interim"
printf 'HTTP/3 103 \nlink: </a.css>\n\nHTTP/3 200 \n\nfinal\n' > "$work/interim-want"
if cmp -s "$work/interim" "$work/interim-want"; then
  echo "ok   a 103 before the response"
else
  echo "FAIL a 103 before the response:"; sed 's/^/     /' "$work/interim"; fail=1
fi
check "frames of reserved types" 0 "one two" -sS $ca $h3 "$ip/unknown-frame"
check "redirect with -L" 0 "hello over h3
1" -sSL $ca $h3 -w '%{num_redirects}' "$ip/redirect"
"$curl" -sS $ca $h3 -H "X-Foo: bar" -A "tester/1" "$base/headers" > "$work/headers" 2>&1
has "request fields: :authority" ":authority: localhost:$port" "$work/headers"
has "  :path" ":path: /headers" "$work/headers"
has "  lower-case custom header" "x-foo: bar" "$work/headers"
has "  user-agent" "user-agent: tester/1" "$work/headers"
if grep -qi "^host:" "$work/headers"; then
  echo "FAIL   no Host header"; fail=1
else
  echo "ok     no Host header"
fi
: > "$work/jar"
check "cookies" 0 "
h3=yes" -sS $ca $h3 -b "$work/jar" -c "$work/jar" "$ip/cookie" "$ip/cookie"

# Errors of the server.
check "a stream reset" 95 "" -sS $ca $h3 "$ip/reset"
has "  with curl's message" "HTTP/3 stream 0 reset by server (error 0x102 INTERNAL_ERROR)" \
  "$work/stderr"
check "a connection closed" 56 "" -sS $ca $h3 "$ip/close"
has "  with curl's message" "ngtcp2_conn_writev_stream returned error: ERR_DRAINING" \
  "$work/stderr"
for path in bad-frame data-first no-status status-101; do
  check "/$path" 56 "" -sS $ca $h3 "$ip/$path"
  has "  with curl's message" "ngtcp2_conn_writev_stream returned error: ERR_CALLBACK_FAILURE" \
    "$work/stderr"
done
# --local-port and --interface bind the UDP socket of QUIC, as they bind a socket of TCP (#71).
free=$(python3 -c 'import socket; s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
check "--local-port binds the socket of QUIC" 0 "127.0.0.1 $free" -sS $ca $h3 \
  --local-port "$free" "$ip/peer"
if [ "$(uname -s)" = Linux ]; then
  # shellcheck disable=SC2086
  "$curl" -sS $ca $h3 --interface 127.0.0.2 -o "$work/peer" "$ip/peer" 2> "$work/stderr"
  has "  and --interface with an address" "127.0.0.2 " "$work/peer"
fi
# After the trailers only the end of the stream may come, and the trailers follow the rules of
# the head (#60).
for path in trailers-data two-trailers trailer-status; do
  check "/$path" 56 "" -sS $ca $h3 -o /dev/null "$ip/$path"
done

# Connection reuse: each request opens the next stream of the connection.
n='%{num_connects}\n'
check "two requests on one connection" 0 "stream 0
1
stream 4
0" -sS $ca $h3 -w "$n" "$ip/stream" "$ip/stream"
check "two uploads on one connection" 0 "3000000 $sum
3000000 $sum" -sS $ca $h3 -T "$work/upload" "$ip/echo" -T "$work/upload" "$ip/echo"
check "GOAWAY ends the reuse" 0 "going away
1
stream 0
1" -sS $ca $h3 -w "$n" "$ip/goaway" "$ip/stream"
check "a reset stream keeps the connection" 0 "1
stream 4
0" -sS $ca $h3 -w "$n" "$ip/reset" "$ip/stream"
check "--http1.1 takes no HTTP/3 connection" 0 "stream 0
hello over h1" -sS $ca $h3 "$ip/stream" --next $ca --http1.1 "$ip/"

# Connects that fail.
check "nothing at the port" 7 "" -sSv $ca $h3 "https://127.0.0.1:$closed/"
has "  refused" "QUIC: connection to 127.0.0.1 port $closed refused" "$work/stderr"
has "  as curl says" "Failed to connect to 127.0.0.1:$closed after " "$work/stderr"
check "no answer, with --connect-timeout" 28 "" -sS $ca $h3 --connect-timeout 2 \
  "https://127.0.0.1:$silent/"
has "  times out" "Connection timed out after 2" "$work/stderr"
check "a certificate that does not verify" 60 "" -sS --cacert "$certs/client-ca.pem" $h3 "$ip/"
has "  as curl says" "Failed to connect to 127.0.0.1:$port after " "$work/stderr"
has "  with the text of the code" "SSL peer certificate or SSH remote key was not OK" \
  "$work/stderr"
check "-k" 0 "hello over h3" -sSk $h3 "$ip/"
# As over TCP and in curl: a file that holds no CRL fails, and --cert-status needs an OCSP
# response that says the certificate is good, which this server does not staple.
check "--crlfile with a file that holds no CRL" 82 "" -sS $ca $h3 --crlfile "$certs/ca.pem" "$ip/"
check "--cert-status with no OCSP response" 91 "" -sS $ca $h3 --cert-status "$ip/"
check "--http3-only with http://" 3 "" -sS $h3 "http://127.0.0.1:$port/"
has "  as curl says" "HTTP/3 requested for non-HTTPS URL" "$work/stderr"
check "--http3-only with --unix-socket" 96 "" -sS $h3 --unix-socket "$work/none" "$base/"
has "  as curl says" "HTTP/3 cannot be used over UNIX domain sockets" "$work/stderr"
check "--http3-only through SOCKS" 3 "" -sS $h3 -x socks5://127.0.0.1:1 "$base/"
has "  as curl says" "HTTP/3 is not supported over a SOCKS proxy" "$work/stderr"
# HTTP/3 through an HTTP proxy: QUIC in a CONNECT-UDP tunnel (RFC 9298), which curl asks for
# with a GET over HTTP/1.1 that upgrades the connection. The proxies of server.py write the head
# of each request to proxy.log.
px="-x http://127.0.0.1:$proxy"
: > "$work/proxy.log"
check "--http3-only through an HTTP proxy" 0 "hello over h3
3 101 1" -sS $ca $h3 $px -w '%{http_version} %{http_connect} %{num_connects}' "$base/"
tr -d '\r' < "$work/proxy.log" > "$work/proxy-head"
in_order "  a GET that upgrades to CONNECT-UDP" "$work/proxy-head" \
  "GET http://127.0.0.1:$proxy/.well-known/masque/udp/localhost/$port/ HTTP/1.1" \
  "Host: 127.0.0.1:$proxy" "Proxy-Connection: Keep-Alive" "Connection: Upgrade" \
  "Upgrade: connect-udp" "Capsule-Protocol: ?1" "User-Agent: curl/"
check "  with -v" 0 "hello over h3" -sSv $ca $h3 $px "$base/"
in_order "  as curl says" "$work/stderr" "* CONNECT-UDP: no ALPN negotiated" \
  "* Establishing HTTP proxy UDP tunnel to localhost:$port" \
  "* CONNECT-UDP tunnel established, response 101" "* SSL connection using TLSv1.3 / " \
  "* Established connection to 127.0.0.1 (127.0.0.1 port $proxy) from 127.0.0.1 port " \
  "< HTTP/3 200 "
check "  1 MiB" 0 "1048576" -sS $ca $h3 $px -o "$work/big" -w '%{size_download}' "$ip/big"
check "  3 MB upload" 0 "3000000 $sum" -sS $ca $h3 $px -T "$work/upload" "$ip/echo"
check "  two requests on one tunnel" 0 "stream 0
1
stream 4
0" -sS $ca $h3 $px -w "$n" "$ip/stream" "$ip/stream"
check "  an HTTPS proxy" 0 "hello over h3" -sS $ca $h3 -x "https://localhost:$tls_proxy" \
  --proxy-cacert "$certs/ca.pem" "$base/"
check "  capsules of other types, and of another context" 0 "hello over h3" -sS $ca $h3 $px \
  --proxy-header "X-Padding: yes" "$base/"
check "  a 200 in place of the 101" 0 "hello over h3" -sS $ca $h3 $px \
  --proxy-header "X-Status: 200" "$base/"
check "  a proxy that wants credentials" 0 "hello over h3" -sS $ca $h3 \
  -x "http://127.0.0.1:$auth_proxy" -U user:pass "$base/"
# curl's CVE-2026-125701 sent the credentials of the proxy to the origin over HTTP/3. The file
# of an earlier run goes first, so that a securl that writes none fails.
rm -f "$work/origin-headers"
timeout 60 "$curl" -sS $ca $h3 -x "http://127.0.0.1:$auth_proxy" -U user:pass \
  -o "$work/origin-headers" "$base/headers" 2> "$work/stderr"
has "  and the origin gets the request" ":path: /headers" "$work/origin-headers"
lacks "  but not the credentials" "authorization" "$work/origin-headers"
check "  and gets none" 7 "" -sS $ca $h3 -x "http://127.0.0.1:$auth_proxy" "$base/"
has "  as curl says" "CONNECT-UDP tunnel failed, response 407" "$work/stderr"
check "  a proxy that refuses" 7 "" -sS $ca $h3 $px --proxy-header "X-Refuse: yes" "$base/"
has "  as curl says" "CONNECT-UDP tunnel failed, response 403" "$work/stderr"
# The proxy ends the connection with a FIN, and reads what securl still sends (server.py).
check "  a proxy that closes the tunnel" 56 "" -sS $ca $h3 $px \
  --proxy-header "X-Close-After: 100000" -o /dev/null "$ip/big"
check "  no answer, with --connect-timeout" 28 "" -sS $ca $h3 $px --connect-timeout 2 \
  "https://127.0.0.1:$silent/"
has "  times out" "Connection timed out after 2" "$work/stderr"
: > "$work/proxy.log"
check "  an IPv6 address" 28 "" -sS $ca $h3 $px --connect-timeout 1 "https://[::1]:$port/"
has "  with %3A for its colons" "/.well-known/masque/udp/%3A%3A1/$port/ HTTP/1.1" "$work/proxy.log"
check "  nothing at the proxy" 7 "" -sS $ca $h3 -x http://127.0.0.1:$closed "$base/"
printf 'h1 localhost %s h3 localhost %s "20991231 00:00:00" 0 0\n' "$silent" "$port" \
  > "$work/alt-proxy"
check "  after Alt-Svc" 0 "hello over h3
3" -sS $ca --http3 --alt-svc "$work/alt-proxy" $px -w '%{http_version}' \
  "https://localhost:$silent/"
# --http3: QUIC first, and TCP when QUIC does not answer within half the happy eyeballs time.
check "--http3" 0 "hello over h3
3" -sS $ca --http3 $slow -w '%{http_version}' "$ip/"
check "--http3 where QUIC gets no answer" 0 "hello over h1
1.1" -sS $ca --http3 -w '%{http_version}' "https://127.0.0.1:$silent/"
check "--http3 where QUIC is refused" 0 "hello over h1
1.1" -sSv $ca --http3 -w '%{http_version}' "https://localhost:$silent/"
has "  QUIC first" "QUIC: connection to ::1 port $silent refused" "$work/stderr"
has "  then TLS over TCP" "ALPN: curl offers h2,http/1.1" "$work/stderr"
check "--http3 where nothing listens" 7 "" -sS $ca --http3 "https://127.0.0.1:$closed/"
# --alt-svc: an Alt-Svc header for h3 moves the next request of the origin to HTTP/3.
alt=$work/altsvc
rm -f "$alt"
check "Alt-Svc over HTTP/1.1" 0 "hello over h1
1.1" -sS $ca --alt-svc "$alt" -w '%{http_version}' "$base/"
has "  the cache has the entry for h3" "h1 localhost $port h3 localhost $port " "$alt"
check "  which moves the next run to HTTP/3" 0 "hello over h3
3" -sS $ca --alt-svc "$alt" $slow -w '%{http_version}' "$base/"
printf 'h1 localhost 1 h3 localhost %s "20991231 00:00:00" 0 0\n' "$port" > "$alt"
"$curl" -sSv $ca --alt-svc "$alt" "https://localhost:1/headers" > "$work/alt-out" 2> "$work/alt-err"
has "an entry for HTTP/3 sends the request there" "alt-used: localhost:$port" "$work/alt-out"
has "  for the origin" ":authority: localhost:1" "$work/alt-out"
has "  as curl says" "Alt-svc connecting from [h1]localhost:1 to [h3]localhost:$port" \
  "$work/alt-err"
# --ip-tos and --vlan-priority: as curl, on each UDP socket before its connect, IPV6_TCLASS for
# ::1, where nothing listens, and IP_TOS for 127.0.0.1.
if command -v strace > /dev/null 2>&1; then
  timeout 60 strace -f -qq -e trace=setsockopt -o "$work/strace" "$curl" -s $ca $h3 --ip-tos EF \
    --vlan-priority 3 "$base/" > /dev/null 2>&1
  got=$(sed -n 's/.*setsockopt([0-9]*, SOL_[A-Z0-9]*, \([A-Z0-9_]*\), \[\([0-9]*\)\].*/\1=\2/p' \
    "$work/strace" | grep -E '^(IP_TOS|IPV6_TCLASS|SO_PRIORITY)=' | tr '\n' ' ' | sed 's/ $//')
  if [ "$got" = "IPV6_TCLASS=184 SO_PRIORITY=3 IP_TOS=184 SO_PRIORITY=3" ]; then
    echo "ok   --ip-tos and --vlan-priority on each UDP socket"
  else
    echo "FAIL --ip-tos and --vlan-priority on each UDP socket: '$got'"
    fail=1
  fi
else
  echo "skip --ip-tos and --vlan-priority on each UDP socket: no strace"
fi
# Without CAP_NET_ADMIN, Linux refuses a priority above 6, and curl warns for each socket, after
# its try and before the trust anchors. macOS has no priority, and there curl sets none.
if [ "$(uname -s)" = Darwin ]; then
  check "--vlan-priority 7 on macOS" 0 "hello over h3" -v --no-progress-meter $ca $h3 $slow \
    --vlan-priority 7 "$base/"
  lacks "  sets nothing, with no warning" "Warning" "$work/stderr"
elif [ "$(id -u)" -ne 0 ]; then
  check "--vlan-priority 7 without CAP_NET_ADMIN" 0 "hello over h3" -v --no-progress-meter $ca \
    $h3 $slow --vlan-priority 7 "$base/"
  in_order "  warns for each socket" "$work/stderr" "Trying [::1]:$port..." \
    "Warning: VLAN priority 7 failed with errno 1: Operation not permitted" "CAfile:" \
    "QUIC: connection to ::1 port $port refused" "Trying 127.0.0.1:$port..." \
    "Warning: VLAN priority 7 failed with errno 1: Operation not permitted" \
    "Established connection to localhost (127.0.0.1 port $port)"
fi
rm -f "$work/libcurl.c"
"$curl" -sS $h3 --libcurl "$work/libcurl.c" $ca "$ip/" > /dev/null 2>&1
has "--libcurl" "CURLOPT_HTTP_VERSION, (long)CURL_HTTP_VERSION_3ONLY);" "$work/libcurl.c"
"$curl" -V > "$work/version"
has "-V lists HTTP3" " HTTP3 " "$work/version"
exit $fail
