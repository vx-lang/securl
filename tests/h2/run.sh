#!/bin/sh
# The HTTP/2 tests of securl: each case runs build/securl against tests/h2/server.py, an
# HTTP/2 server built on the h2 package, and checks the exit code and the output. The first run
# makes a Python virtualenv with h2 in build/h2-venv (it needs pip and PyPI).
#
#   tests/h2/run.sh
#   CURL=/usr/bin/curl tests/h2/run.sh     # the same checks against another curl
set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
curl=${CURL:-${SECURL:-$root/build/securl}}
certs=$root/tests/tls/certs
work=$root/build/h2-tests
# securl reads ~/.curlrc as curl does: a home of its own keeps the config file of the user
# out of the checks.
HOME=$work/home
export HOME
unset CURL_HOME XDG_CONFIG_HOME
venv=$root/build/h2-venv
mkdir -p "$work"
if [ ! -x "$venv/bin/python" ] || ! "$venv/bin/python" -c "import h2" 2>/dev/null; then
  python3 -m venv "$venv" && "$venv/bin/pip" install -q h2 || { echo "cannot install h2"; exit 1; }
fi
: > "$work/ports"
"$venv/bin/python" "$here/server.py" "$certs" "$work/ports" &
server=$!
trap 'kill $server 2>/dev/null' EXIT
tries=0
while [ ! -s "$work/ports" ] && [ $tries -lt 50 ]; do
  sleep 0.1
  tries=$((tries + 1))
done
read -r tls plain < "$work/ports"
base="https://localhost:$tls"
ca="--cacert $certs/ca.pem"

fail=0
# check NAME EXPECTED_EXIT EXPECTED_STDOUT CURL_ARGUMENTS...
check() {
  name=$1
  want_exit=$2
  want_out=$3
  shift 3
  out=$(timeout 30 "$curl" "$@" 2> "$work/stderr")
  got=$?
  if [ "$got" -ne "$want_exit" ] || [ "$out" != "$want_out" ]; then
    echo "FAIL $name: exit $got (want $want_exit), output '$out' (want '$want_out')"
    sed 's/^/     stderr: /' "$work/stderr"
    fail=1
  else
    echo "ok   $name"
  fi
}
# own NAME TEXT FILE: as `has`, for a message of securl's own. curl takes these texts from
# nghttp2, such as "nghttp2 recv error -902", so the check runs only for securl.
own() {
  if [ -n "${CURL:-}" ]; then
    echo "skip $1: securl's own message"
  else
    has "$@"
  fi
}
# has NAME TEXT FILE: FILE holds TEXT.
has() {
  if grep -qF -- "$2" "$3"; then
    echo "ok   $1"
  else
    echo "FAIL $1: no '$2' in:"
    sed 's/^/     /' "$3" | head -20
    fail=1
  fi
}

check "GET over TLS with ALPN h2" 0 "hello over h2
2 200" -sS $ca -w '%{http_version} %{http_code}' "$base/"
check "GET with prior knowledge" 0 "hello over h2
2" -sS --http2-prior-knowledge -w '%{http_version}' "http://127.0.0.1:$plain/"
check "1 MiB with WINDOW_UPDATE" 0 "1048576" -sS $ca -o "$work/big" -w '%{size_download}' "$base/big"
head -c 3000000 /dev/urandom > "$work/upload"
sum=$(sha256sum "$work/upload" | cut -c1-16)
check "3 MB upload with flow control" 0 "3000000 $sum" -sS $ca -T "$work/upload" "$base/echo"
check "POST body" 0 "7 $(printf 'a=1&b=2' | sha256sum | cut -c1-16)" -sS $ca -d 'a=1&b=2' "$base/echo"
check "  with --trace-ascii" 0 "7 $(printf 'a=1&b=2' | sha256sum | cut -c1-16)" -sS $ca \
  --trace-ascii "$work/trace" -d 'a=1&b=2' "$base/echo"
has "  dumps the request" "0000: POST /echo HTTP/2" "$work/trace"
has "  and its body" "=> Send data, 7 bytes (0x7)" "$work/trace"
has "  and the response" "0000: HTTP/2 200 " "$work/trace"
has "  and its body" "<= Recv data, 19 bytes (0x13)" "$work/trace"
check "--trace-config http/2,setup,ssl" 0 "hello over h2" -sS $ca -v \
  --trace-config http/2,setup,ssl "$base/"
has "  ALPN chose h2" "[SSL] query ALPN: returning 'h2'" "$work/stderr"
has "  the setup takes it" "[SETUP] using HTTP/2 (via ALPN)" "$work/stderr"
has "  the session starts" "[HTTP/2] [0] created h2 session" "$work/stderr"
has "  with SETTINGS" "[HTTP/2] [0] -> FRAME[SETTINGS, len=" "$work/stderr"
has "  the request goes" "[HTTP/2] [1] -> FRAME[HEADERS, len=" "$work/stderr"
has "  the SETTINGS of the server come" "[HTTP/2] [0] <- FRAME[SETTINGS, len=" "$work/stderr"
has "  with their values" "[HTTP/2] [0] MAX_CONCURRENT_STREAMS: " "$work/stderr"
has "  and get their ACK" "[HTTP/2] [0] -> FRAME[SETTINGS, ack=1]" "$work/stderr"
has "  the status comes" "[HTTP/2] [1] status: HTTP/2 200" "$work/stderr"
has "  and the headers" "[HTTP/2] [1] header: content-type: text/plain" "$work/stderr"
has "  and the body" "[HTTP/2] [1] <- FRAME[DATA, len=" "$work/stderr"
has "  and the stream closes" "[HTTP/2] [1] CLOSED" "$work/stderr"
check "--trace-config setup with prior knowledge" 0 "hello over h2" -sS -v --trace-config setup \
  --http2-prior-knowledge "http://127.0.0.1:$plain/"
has "  the same" "[SETUP] using HTTP/2 (over clean TCP)" "$work/stderr"
check "an answer before the upload ends" 0 "too much
413" -sS $ca -T "$work/upload" -w '%{http_code}' "$base/early"
check "padding" 0 "padded data" -sS $ca "$base/padded"
check "100-byte DATA frames" 0 "5000" -sS $ca -o /dev/null -w '%{size_download}' "$base/small-frames"
check "PING before the response" 0 "after a ping" -sS $ca "$base/ping"
check "GOAWAY after the response" 0 "then goaway" -sS $ca "$base/goaway"
check "RST_STREAM" 92 "" -sS $ca "$base/reset"
has "  with curl's message" "HTTP/2 stream 1 reset by server (error 0x2 INTERNAL_ERROR)" \
  "$work/stderr"
# nghttp2 takes 8 CONTINUATION frames, and ignores each field of no name in them, which libcurl
# reports.
check "CONTINUATION frames with no end" 56 "" -sS $ca "$base/endless-continuation"
has "  stop at nghttp2's limit" \
  "Ignoring received invalid HTTP header field: frame type: 1, stream: 1, name: [], value: []" \
  "$work/stderr"
# The rules of nghttp2 for the fields of a response (RFC 9113, 8.2 and 8.3), as curl applies them.
check "a field name in upper case" 16 "" -sS $ca "$base/upper-name"
has "  fails the stream" \
  "Invalid HTTP header field was received: frame type: 1, stream: 1, name: [X-Upper], value: [1]" \
  "$work/stderr"
check "a field value with LF is dropped" 0 "|fine" -sS $ca -o /dev/null \
  -w '%header{x-bad}|%header{x-ok}' "$base/lf-value"
check "a pseudo-header in the trailers" 16 "body" -sS $ca "$base/pseudo-trailer"
check "trailers in 9 CONTINUATION frames" 16 "body" -sS $ca "$base/trailer-continuations"
has "  stop at nghttp2's limit" "nghttp2 recv error -905" "$work/stderr"
# An index of one byte names a field of 4000 bytes in the table: the partial block stops at the
# limit of the list, 1 MiB, and not after 600 MB.
(
  ulimit -v 2000000
  check "a header block that names a large field again and again" 56 "" -sS $ca \
    "$base/hpack-bomb"
  exit $fail
) || fail=1
check "WINDOW_UPDATE of 0 on the connection" 16 "" -sS $ca "$base/window-zero-conn"
has "  is a connection error" "nghttp2 shuts down connection with error 1: PROTOCOL_ERROR" \
  "$work/stderr"
check "WINDOW_UPDATE of 0 on the stream" 92 "" -sS $ca "$base/window-zero-stream"
has "  is an invalid frame" \
  "received invalid frame: FRAME[WINDOW_UPDATE, incr=0], error -505: Protocol error" \
  "$work/stderr"
check "connection window above 2^31 - 1" 16 "" -sS $ca "$base/window-overflow-conn"
has "  is a connection error" "nghttp2 shuts down connection with error 3: FLOW_CONTROL_ERROR" \
  "$work/stderr"
check "stream window above 2^31 - 1" 92 "" -sS $ca "$base/window-overflow-stream"
has "  is an invalid frame" \
  "received invalid frame: FRAME[WINDOW_UPDATE, incr=2147483647], error -524: Flow control error" \
  "$work/stderr"
# nghttp2's limits on what a server sends: 32 entries in a SETTINGS frame; 1000 answers to PING
# and SETTINGS that wait to be sent; and 10000 frames that do no work at once, its glitches.
check "SETTINGS of 32 entries" 0 "32 settings" -sS $ca "$base/settings-32"
check "SETTINGS of 33 entries" 16 "" -sS $ca "$base/settings-33"
has "  are too many" "nghttp2 shuts down connection with error 11: ENHANCE_YOUR_CALM" \
  "$work/stderr"
# A read over TLS takes one record, 963 PINGs at most, and the answers go before the next one.
check "900 PINGs in one write" 0 "900 pings" -sS $ca "$base/pings?900"
check "  without TLS" 0 "900 pings" -sS --http2-prior-knowledge \
  "http://127.0.0.1:$plain/pings?900"
check "20000 PINGs in one write, without TLS" 56 "" -sS --http2-prior-knowledge \
  "http://127.0.0.1:$plain/pings?20000"
has "  flood" \
  "nghttp2 recv error -904: Flooding was detected in this HTTP/2 session, and it must be closed" \
  "$work/stderr"
check "9000 frames that do no work" 0 "below the limit" -sS $ca "$base/glitches-below"
for kind in priority unknown empty-data; do
  check "12000 frames that do no work: $kind" 16 "" -sS $ca "$base/glitches-$kind"
  has "  are too many" "nghttp2 shuts down connection with error 11: ENHANCE_YOUR_CALM" \
    "$work/stderr"
done
check "redirect with -L" 0 "hello over h2
1" -sSL $ca -w '%{num_redirects}' "$base/redirect"
"$curl" -sS $ca -i "$base/trailers" > "$work/trailers" 2>&1
has "trailers with -i" "x-checksum: abc123" "$work/trailers"
has "  after the body" "body before trailers" "$work/trailers"
"$curl" -sSv $ca -o /dev/null "$base/trailers" 2> "$work/trailers-v"
has "  and in -v" "< x-checksum: abc123" "$work/trailers-v"
"$curl" -sS $ca -I "$base/long-headers" > "$work/long" 2>&1
has "a head in CONTINUATION frames" "x-long-119: $(printf 'v%.0s' $(seq 200))" "$work/long"
has "  and the status line of curl" "HTTP/2 200 " "$work/long"
# The server sends a body after the head anyway, which nghttp2 refuses for a HEAD.
"$curl" -sSv $ca -I -o /dev/null "$base/long-headers" 2> "$work/long-v"
has "  and DATA after it" "received invalid frame: FRAME[DATA, len=18, eos=0, padlen=0]" \
  "$work/long-v"
"$curl" -sS $ca -H "X-Foo: bar" -A "tester/1" "$base/headers" > "$work/headers" 2>&1
has "request fields: :authority" ":authority: localhost:$tls" "$work/headers"
has "  :path" ":path: /headers" "$work/headers"
has "  lower-case custom header" "x-foo: bar" "$work/headers"
has "  user-agent" "user-agent: tester/1" "$work/headers"
if grep -qi "^host:" "$work/headers"; then
  echo "FAIL   no Host header in HTTP/2"; fail=1
else
  echo "ok     no Host header in HTTP/2"
fi
: > "$work/jar"
check "cookies over HTTP/2" 0 "cookie: none
cookie: h2=yes" -sS $ca -b "$work/jar" -c "$work/jar" "$base/cookie" "$base/cookie"

# Connection reuse: each request opens the next stream of the connection.
n='%{num_connects}\n'
check "two requests on one connection" 0 "stream 1
1
stream 3
0" -sS $ca -w "$n" "$base/stream" "$base/stream"
"$curl" -sSv $ca -o /dev/null -o /dev/null "$base/stream" "$base/stream" 2> "$work/reuse"
has "  with curl's line" "Reusing existing https: connection with host localhost" "$work/reuse"
check "  and with prior knowledge" 0 "stream 1
1
stream 3
0" -sS --http2-prior-knowledge -w "$n" "http://127.0.0.1:$plain/stream" "http://127.0.0.1:$plain/stream"
check "the window of the connection over 2 MiB" 0 "1048576 1
1048576 0
stream 5
9 0" -sS $ca -w '%{size_download} %{num_connects}\n' -o /dev/null "$base/big" -o /dev/null "$base/big" "$base/stream"
check "two uploads on one connection" 0 "3000000 $sum
3000000 $sum" -sS $ca -T "$work/upload" "$base/echo" -T "$work/upload" "$base/echo"
check "GOAWAY ends the reuse" 0 "then goaway
1
stream 1
1" -sS $ca -w "$n" "$base/goaway" "$base/stream"
check "a refused stream goes again on a new connection" 0 "stream 1
stream 1" -sS $ca "$base/refuse" "$base/refuse"
# The server then sends its SETTINGS to an HTTP/1.1 request, which curl takes for HTTP/0.9.
check "--http1.1 takes no HTTP/2 connection" 1 "stream 1" -sS $ca "$base/stream" --next $ca --http1.1 "$base/stream"
# --doh-url over HTTP/2: both questions of a lookup go on one connection, AAAA first.
check "--doh-url over HTTP/2" 0 "hello over h2" -sS $ca --doh-url "$base/dns-query" \
  --http2-prior-knowledge "http://h2doh.example:$plain/"
check "  asks on one connection" 0 "1 28 h2doh.example
3 1 h2doh.example" -sS $ca "$base/dns-log"
# --alt-svc: an Alt-Svc header of an HTTP/2 response is for the origin over h2, and an entry for
# HTTP/2 sends the requests for an origin with no server (port 1) to this server, with ALPN h2
# alone.
alt=$work/altsvc
rm -f "$alt"
check "--alt-svc takes an Alt-Svc header over HTTP/2" 0 "alt over h2" -sS $ca --alt-svc "$alt" \
  "$base/alt-svc?h1%3D%22%3A1%22"
has "  for the origin over h2" "h2 localhost $tls h1 localhost 1 " "$alt"
printf 'h1 localhost 1 h2 localhost %s "20991231 00:00:00" 0 0\n' "$tls" > "$alt"
"$curl" -sSv $ca --alt-svc "$alt" "https://localhost:1/headers" > "$work/alt-out" 2> "$work/alt-err"
has "an entry for HTTP/2 sends the request there" "alt-used: localhost:$tls" "$work/alt-out"
has "  for the origin" ":authority: localhost:1" "$work/alt-out"
has "  with ALPN h2 alone" "ALPN: curl offers h2" "$work/alt-err"
check "  and the next transfer on that connection" 0 "stream 1
stream 3" -sS $ca --alt-svc "$alt" "https://localhost:1/stream" "https://localhost:1/stream"

# zcheck NAME EXPECTED_EXIT EXPECTED_STDOUT CURL_ARGUMENTS...: `check` with the lines of the
# output sorted, as the transfers of -Z write in any order.
zcheck() {
  name=$1
  want_exit=$2
  want_out=$3
  shift 3
  timeout 30 "$curl" "$@" > "$work/zout" 2> "$work/stderr"
  got=$?
  out=$(sort "$work/zout")
  if [ "$got" -ne "$want_exit" ] || [ "$out" != "$want_out" ]; then
    echo "FAIL $name: exit $got (want $want_exit), output '$out' (want '$want_out')"
    sed 's/^/     stderr: /' "$work/stderr"
    fail=1
  else
    echo "ok   $name"
  fi
}
# -Z: the transfers share one connection, each on a stream of its own, as curl multiplexes
# them. The others wait for the connection that the first one opens.
zcheck "-Z: three transfers on one connection" 0 "0
0
1
stream 1
stream 3
stream 5" -sS $ca -Z -w '%{num_connects}\n' "$base/stream" "$base/stream" "$base/stream"
zcheck "  with --parallel-immediate, each opens its own" 0 "1
1
1
stream 1
stream 1
stream 1" -sS $ca -Z --parallel-immediate -w '%{num_connects}\n' "$base/stream" "$base/stream" \
  "$base/stream"
# 9000 frames that do no work on a connection of -Z, which the other transfer shares. Either
# may open the connection.
zcheck "  frames that do no work, below the limit" 0 "0
1
below the limit" -sS $ca -Z -w '%{num_connects}\n' -o - "$base/glitches-below" -o /dev/null \
  "$base/stream"
zcheck "  POST bodies" 0 "7 $(printf 'a=1&b=2' | sha256sum | cut -c1-16)
7 $(printf 'a=1&b=2' | sha256sum | cut -c1-16)" -sS $ca -Z -d 'a=1&b=2' "$base/echo" "$base/echo"
zcheck "  GOAWAY sends the others to a new connection" 0 "200
200
200" -sS $ca -Z -w '%{http_code}\n' -o /dev/null "$base/goaway" -o /dev/null "$base/stream" \
  -o /dev/null "$base/stream"
zcheck "  a reset stream fails alone" 92 "200
200" -sS $ca -Z -w '%{http_code}\n' -o /dev/null "$base/reset" -o /dev/null "$base/stream"
exit $fail
