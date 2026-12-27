#!/usr/bin/env python3
"""Servers for the TLS tests of securl.

    python3 tests/tls/servers.py CERT_DIR PORT_FILE PROXY_LOG

It starts eleven servers on free ports of 127.0.0.1 and three on Unix-domain sockets, and writes
their ports and the paths of the sockets to PORT_FILE as "https http proxy mute socks mtls
tlsproxy unix-http unix-https unix-socks tls12 haproxy mtlsproxy optmtls hole holes":

- an HTTPS server with the certificate in CERT_DIR. `/` answers "hello over tls", and `/big`
  answers 1 MiB in chunks, so that TLS reads have to wait for more data.
- a plain HTTP server whose `/to-https` redirects to the HTTPS server.
- an HTTP proxy that only does CONNECT. It writes the first line of each request to PROXY_LOG.
  It refuses a tunnel to port 1 with 403.
- a server that accepts connections and never sends a byte, for the time limits of TLS.
- a SOCKS4, SOCKS4a, SOCKS5 and SOCKS5h proxy. It writes what each client asked for to
  PROXY_LOG, such as "SOCKS5 atyp=3 localhost:443 user=". For SOCKS5 it asks for a user name
  and a password when the client offers them, and takes only "user" and "secret". It refuses
  port 1 with the error code of the protocol.
- an HTTPS server that asks for a client certificate signed by client-ca.pem. `/whoami`
  answers with the common name of the certificate.
- the HTTP proxy again, over TLS with the certificate of the HTTPS server: an HTTPS proxy.
- the HTTP server, the HTTPS server and the SOCKS proxy again, on the sockets `unix-http.sock`,
  `unix-https.sock` and `unix-socks.sock` in the folder of PORT_FILE, for `--unix-socket` and
  `socks5h://localhost/PATH`. `/host` answers with the Host header of the request.
- the HTTPS server again, with TLS 1.2 at most, for `--tlsv1.3`. On each HTTPS server,
  `/tls-version` answers with the TLS version of the connection.
- the HTTPS server again, after one line of the PROXY protocol, for `--haproxy-protocol`.
- the HTTPS proxy again, asking for a client certificate as the mtls server does, for
  `--proxy-cert`.
- the mtls server again, where the client certificate is optional: `/whoami` answers
  "hello nobody" when none came.
- for happy eyeballs, a port where a connect to ::1 gets no answer and 127.0.0.1 has the plain
  HTTP server, and a port where neither answers. Both are 0 on a machine with no IPv6.

On both HTTP servers, `/stall` sends 10 of the 100 bytes of its body and then waits, for the
time limits of reads, `/late-head` answers after 1.5 seconds, and `/huge-chunk` sends a chunk size too large for 64 bits. The paths of
`ENDLESS` send a status line, a header, a chunk-size line or a trailer that never ends, and
`/chunk-junk` a chunk with no CRLF after its data. `/endless-1xx` sends `100 Continue` heads
for ever, and `/cookies-50-bad` 50 Set-Cookie headers for another domain and then `ok=1`. The
paths of `ENCODED` send a body with a Content-Encoding for `--compressed`; with Python 3.14 or
later, which has `compression.zstd`, they include zstd bodies, and with the brotli library of the
system (libbrotlienc), brotli bodies. `/sts?VALUE` sends a Strict-Transport-Security header with
the decoded VALUE, for `--hsts`, and `/sts-to?URL` sends one with a redirect to URL. A path under `/flaky/` answers 503 the first time and 200 after
that, for `--retry`. `/ranged` and `/no-ranges` send the text of `ENCODED` with and without
Range requests, for `-C`. A path under `/cd/` names its file in a Content-Disposition, for `-J`.
`/http10` answers with HTTP/1.0, and `/http10-keep` with `Connection: keep-alive` too.
`/digest` asks for Digest credentials, and answers any request that has some. A POST to
`/echo-body` answers with the body of the request. `/alt-svc?VALUE` sends an Alt-Svc header for
each line of the decoded VALUE, for `--alt-svc`, `/alt-svc-to?VALUE` sends them with a redirect
to `/alt-used`, and `/alt-used` answers with the TLS version and the Alt-Used and Host headers.

It runs until it is killed.
"""
import http.server
import os
import resource
import select
import socket
import socketserver
import ssl
import struct
import sys
import threading
import time
import urllib.parse
import zlib

CERT_DIR, PORT_FILE, PROXY_LOG = sys.argv[1], sys.argv[2], sys.argv[3]


# The paths whose response never ends a line, and the bytes before the endless line.
ENDLESS = {
    "/endless-status": b"HTTP/1.1 200 ",
    "/endless-header": b"HTTP/1.1 200 OK\r\nX-Long: ",
    "/endless-chunk-line": b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5;",
    "/endless-trailer": b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n0\r\nX-T: ",
}


def gzip_bytes(data):
    c = zlib.compressobj(9, zlib.DEFLATED, 31)
    return c.compress(data) + c.flush()


_BOMB = []


def gzip_bomb():
    """1 GB of zeros, gzip three times over."""
    if not _BOMB:
        c = zlib.compressobj(9, zlib.DEFLATED, 31)
        zeros = bytes(1 << 20)
        one = b"".join(c.compress(zeros) for _ in range(1000)) + c.flush()
        _BOMB.append(gzip_bytes(gzip_bytes(one)))
    return _BOMB[0]


TEXT = b"".join(b"line %d of a body that compresses well\n" % i for i in range(5000))
_GZ = gzip_bytes(TEXT)
# path: (Content-Encoding, body, chunked)
ENCODED = {
    "/gzip": ("gzip", _GZ, True),
    "/deflate": ("deflate", zlib.compress(TEXT), False),
    "/gzip-cut": ("gzip", _GZ[:len(_GZ) // 2], False),
    "/gzip-bad-crc": ("gzip", _GZ[:-8] + bytes([_GZ[-8] ^ 1]) + _GZ[-7:], False),
    "/compress": ("compress", b"not decodable", False),
    "/six": ("gzip, gzip, gzip, gzip, gzip, gzip", _GZ, False),
}
try:
    from compression import zstd
except ImportError:
    zstd = None
if zstd:
    _ZST = zstd.compress(TEXT, options={zstd.CompressionParameter.compression_level: 19,
                                        zstd.CompressionParameter.checksum_flag: 1})
    # A skippable frame between two frames.
    _SKIP = struct.pack("<II", 0x184D2A53, 5) + b"12345"
    ENCODED.update({
        "/zstd": ("zstd", _ZST, True),
        "/zstd-cut": ("zstd", _ZST[:len(_ZST) // 2], False),
        "/zstd-bad-sum": ("zstd", _ZST[:-1] + bytes([_ZST[-1] ^ 1]), False),
        "/zstd-frames": ("zstd", zstd.compress(TEXT[:1000]) + _SKIP + zstd.compress(TEXT[1000:]),
                         False),
        "/zstd-gzip": ("zstd, gzip", gzip_bytes(_ZST), True),
    })


def brotli_bytes(data):
    """`data` in brotli at quality 11 from libbrotlienc, or None without that library."""
    import ctypes
    try:
        enc = ctypes.CDLL("libbrotlienc.so.1")
    except OSError:
        return None
    enc.BrotliEncoderMaxCompressedSize.restype = ctypes.c_size_t
    enc.BrotliEncoderMaxCompressedSize.argtypes = [ctypes.c_size_t]
    enc.BrotliEncoderCompress.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_size_t,
                                          ctypes.c_char_p, ctypes.POINTER(ctypes.c_size_t),
                                          ctypes.c_char_p]
    size = ctypes.c_size_t(enc.BrotliEncoderMaxCompressedSize(len(data)))
    out = ctypes.create_string_buffer(size.value)
    if not enc.BrotliEncoderCompress(11, 22, 0, len(data), data, ctypes.byref(size), out):
        return None
    return out.raw[:size.value]


_BR = brotli_bytes(TEXT)
if _BR:
    ENCODED.update({
        "/br": ("br", _BR, True),
        "/br-cut": ("br", _BR[:len(_BR) // 2], False),
        "/br-junk": ("br", _BR + b"junk", False),
        "/br-gzip": ("br, gzip", gzip_bytes(_BR), True),
    })


# The paths of /flaky/ that answered 503 once.
FLAKY_SEEN = set()


def dns_answer(query):
    """The DNS answer of /dns-query to `query`: A 127.0.0.1 for each name under .example, and
    AAAA ::1 too for both.example; NXDOMAIN for nx.example; SERVFAIL for servfail.example. The
    name and the type of the question go to PROXY_LOG as "DOH TYPE NAME"."""
    at, labels = 12, []
    while query[at]:
        labels.append(query[at + 1:at + 1 + query[at]].decode())
        at += 1 + query[at]
    name = ".".join(labels)
    qtype = struct.unpack(">H", query[at + 1:at + 3])[0]
    with open(PROXY_LOG, "a") as log:
        log.write("DOH %d %s\n" % (qtype, name))
    rcode, records = 0, []
    if name == "nx.example":
        rcode = 3
    elif name == "servfail.example":
        rcode = 2
    elif name.endswith(".example"):
        if qtype == 1:
            records.append((1, bytes([127, 0, 0, 1])))
        if qtype == 28 and name == "both.example":
            records.append((28, bytes(15) + b"\x01"))
    out = struct.pack(">HHHHHH", 0, 0x8180 | rcode, 1, len(records), 0, 0)
    out += query[12:at + 5]
    for rtype, data in records:
        out += b"\xc0\x0c" + struct.pack(">HHIH", rtype, 1, 60, len(data)) + data
    return out


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def send_body(self, body, content_type="text/plain"):
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        # /echo-body answers with the body of the request; /refuse-body answers 413 before it
        # reads the body, with no Connection: close, and closes the connection, so the body
        # that came resets it. Any other POST gets the 501 of http.server, as before there was
        # a do_POST, which says Connection: close.
        if self.path in ("/refuse-body", "/refuse-body-wait"):
            self.send_response(413)
            self.send_header("Content-Length", "0")
            self.end_headers()
            self.close_connection = True
            # /refuse-body-wait waits a second before the close, so that a slow client sees the
            # answer before the reset.
            if self.path == "/refuse-body-wait":
                self.wfile.flush()
                time.sleep(1)
            return
        if self.path == "/dns-query":
            # DNS over HTTPS, for --doh-url: a POST of application/dns-message.
            query = self.rfile.read(int(self.headers.get("Content-Length", "0")))
            if self.headers.get("Content-Type") != "application/dns-message":
                self.send_error(415)
                return
            self.send_body(dns_answer(query), "application/dns-message")
            return
        if self.path != "/echo-body":
            self.send_error(501, "Unsupported method (%r)" % self.command)
            return
        if self.headers.get("Transfer-Encoding", "").lower() == "chunked":
            body = b""
            while True:
                size = int(self.rfile.readline().split(b";")[0], 16)
                if size == 0:
                    self.rfile.readline()
                    break
                body += self.rfile.read(size)
                self.rfile.readline()
        else:
            body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        self.send_body(body)

    def do_GET(self):
        if getattr(self, "die_next", False):
            # /die-next came before on this connection: close it with no response.
            self.close_connection = True
            return
        if self.path == "/te-gzip":
            # gzip as a transfer coding, in chunks.
            self.send_response(200)
            self.send_header("Transfer-Encoding", "gzip, chunked")
            self.end_headers()
            for i in range(0, len(_GZ), 1000):
                part = _GZ[i:i + 1000]
                self.wfile.write(b"%x\r\n" % len(part) + part + b"\r\n")
            self.wfile.write(b"0\r\n\r\n")
        elif self.path == "/gzip-bomb":
            # 1 GB of zeros in three layers of gzip: 261 bytes, made at the first request.
            body = gzip_bomb()
            self.send_response(200)
            self.send_header("Content-Encoding", "gzip, gzip, gzip")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif self.path in ENCODED:
            encoding, body, chunked = ENCODED[self.path]
            self.send_response(200)
            self.send_header("Content-Encoding", encoding)
            if chunked:
                self.send_header("Transfer-Encoding", "chunked")
                self.end_headers()
                for i in range(0, len(body), 1000):
                    part = body[i:i + 1000]
                    self.wfile.write(b"%x\r\n" % len(part) + part + b"\r\n")
                self.wfile.write(b"0\r\n\r\n")
            else:
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
        elif self.path.startswith("/cd/"):
            # A body with a Content-Disposition file name, for -J.
            self.send_response(200)
            self.send_header("Content-Disposition", 'attachment; filename="named.txt"')
            self.send_header("Content-Length", "6")
            self.end_headers()
            self.wfile.write(b"named\n")
        elif self.path in ("/ranged", "/no-ranges"):
            # TEXT, with Range requests on /ranged and without them on /no-ranges, for -C.
            rng = self.headers.get("Range", "")
            if self.path == "/ranged" and rng.startswith("bytes=") and rng.endswith("-"):
                start = int(rng[6:-1])
                if start >= len(TEXT):
                    self.send_response(416)
                    self.send_header("Content-Range", "bytes */%d" % len(TEXT))
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
                self.send_response(206)
                self.send_header("Content-Range", "bytes %d-%d/%d" % (start, len(TEXT) - 1, len(TEXT)))
                self.send_header("Content-Length", str(len(TEXT) - start))
                self.end_headers()
                self.wfile.write(TEXT[start:])
            else:
                self.send_body(TEXT)
        elif self.path.startswith("/flaky/"):
            # 503 the first time for each path, then 200, for --retry.
            if self.path in FLAKY_SEEN:
                self.send_body(b"fine\n")
            else:
                FLAKY_SEEN.add(self.path)
                self.send_response(503)
                self.send_header("Content-Length", "5")
                self.end_headers()
                self.wfile.write(b"busy\n")
        elif self.path.startswith("/sts-to?"):
            # A redirect to the URL after the "?", with a Strict-Transport-Security header.
            self.send_response(302)
            self.send_header("Strict-Transport-Security", "max-age=1000")
            self.send_header("Location", self.path[8:])
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif self.path.startswith("/sts?"):
            # The query, decoded, is the value of a Strict-Transport-Security header.
            self.send_response(200)
            self.send_header("Strict-Transport-Security", urllib.parse.unquote(self.path[5:]))
            self.send_header("Content-Length", "3")
            self.end_headers()
            self.wfile.write(b"sts")
        elif self.path.startswith("/alt-svc?") or self.path.startswith("/alt-svc-to?"):
            # Each line of the query, decoded, is the value of an Alt-Svc header. /alt-svc-to
            # is a redirect to /alt-used.
            to = self.path.startswith("/alt-svc-to?")
            self.send_response(302 if to else 200)
            for value in urllib.parse.unquote(self.path.split("?", 1)[1]).split("\n"):
                self.send_header("Alt-Svc", value)
            if to:
                self.send_header("Location", "/alt-used")
            self.send_header("Content-Length", "0" if to else "4")
            self.end_headers()
            if not to:
                self.wfile.write(b"alt\n")
        elif self.path == "/alt-used":
            # The TLS version, which tells the HTTPS servers apart, the Alt-Used header and the
            # Host header.
            self.send_body(("%s %s %s\n" % (self.connection.version(),
                            self.headers.get("Alt-Used", "-"),
                            self.headers.get("Host", ""))).encode())
        elif self.path == "/host":
            self.send_body(self.headers.get("Host", "").encode() + b"\n")
        elif self.path == "/":
            self.send_body(b"hello over tls\n")
        elif self.path == "/tls-version":
            self.send_body((self.connection.version() + "\n").encode())
        elif self.path == "/haproxy":
            # The PROXY line of HaproxyServer, with N for its source port, which changes.
            fields = getattr(self.connection, "haproxy_line", b"").decode("latin-1").split(" ")
            if len(fields) == 6:
                fields[4] = "N"
            self.send_body(" ".join(fields).rstrip("\r\n").encode() + b"\n")
        elif self.path == "/whoami":
            cert = self.connection.getpeercert() or {}
            names = [v for rdn in cert.get("subject", ()) for k, v in rdn if k == "commonName"]
            self.send_body(("hello " + (names[0] if names else "nobody") + "\n").encode())
        elif self.path == "/big":
            self.send_response(200)
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            chunk = bytes(range(256)) * 64
            for _ in range(64):
                self.wfile.write(b"%x\r\n" % len(chunk) + chunk + b"\r\n")
            self.wfile.write(b"0\r\n\r\n")
        elif self.path == "/two-chunks":
            # Two chunks and a trailer, in one write, for the dump of --trace.
            self.send_response(200)
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.wfile.write(b"6\r\nhello \r\n7\r\nchunks\n\r\n0\r\nX-Sum: 13\r\n\r\n")
        elif self.path == "/huge-chunk":
            # A chunk size of 2^63, which does not fit in a signed 64-bit number. Read as a
            # wrapped negative length, it would skip to the "0" line and end the body there.
            self.send_response(200)
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.wfile.write(b"8000000000000000\r\nhello\r\n0\r\n\r\n")
        elif self.path in ENDLESS:
            # A response that never ends a line: 4 MiB with no newline, and then the server
            # waits. securl must give up at its limit, not read on and wait.
            try:
                self.wfile.write(ENDLESS[self.path])
                for _ in range(64):
                    self.wfile.write(b"x" * 65536)
                self.wfile.flush()
                time.sleep(30)
            except ConnectionError:
                # securl hung up at its limit, as it should.
                pass
        elif self.path in ("/close-notify", "/close-cut", "/close-reset"):
            # A body that ends when the connection closes: no Content-Length, not chunked. The
            # three paths close in three ways: with the TLS close message (close_notify), with
            # a plain TCP close and no close message, and with a TCP reset.
            self.close_connection = True
            self.wfile.write(b"HTTP/1.1 200 OK\r\nConnection: close\r\n\r\nbody until close\n")
            self.wfile.flush()
            sock = self.connection
            if self.path == "/close-notify" and isinstance(sock, ssl.SSLSocket):
                sock.settimeout(2)
                try:
                    sock.unwrap()
                except (OSError, ssl.SSLError):
                    pass
            elif self.path == "/close-reset":
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
            sock.close()
        elif self.path == "/endless-1xx":
            # 1 MiB of `100 Continue` heads, and then the server waits: securl must stop at
            # its limit for the heads of a request (CVE-2023-38039).
            try:
                for _ in range(40000):
                    self.wfile.write(b"HTTP/1.1 100 Continue\r\n\r\n")
                self.wfile.flush()
                time.sleep(30)
            except ConnectionError:
                pass
        elif self.path == "/cookies-50-bad":
            # 50 cookies that the jar refuses, which do not count in the 50 that libcurl takes
            # from one response, and then one that it takes.
            self.send_response(200)
            for i in range(50):
                self.send_header("Set-Cookie", f"bad{i}=1; domain=elsewhere.example")
            self.send_header("Set-Cookie", "ok=1")
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif self.path == "/chunk-junk":
            # A chunk whose data does not end with CRLF.
            self.send_response(200)
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.wfile.write(b"5\r\nhelloXY0\r\n\r\n")
        elif self.path == "/stall":
            self.send_response(200)
            self.send_header("Content-Length", "100")
            self.end_headers()
            self.wfile.write(b"0123456789")
            self.wfile.flush()
            time.sleep(10)
        elif self.path == "/late-head":
            # The head of the response comes after 1.5 seconds.
            time.sleep(1.5)
            self.send_body(b"late\n")
        elif self.path == "/to-host":
            # A redirect to /host on the same server.
            self.send_response(302)
            self.send_header("Location", "/host")
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif self.path == "/linger":
            # The connection stays open, until it is idle for 0.3 seconds.
            self.send_body(b"linger\n")
            self.connection.settimeout(0.3)
        elif self.path == "/die-next":
            # The connection stays open, but the next request on it gets no response.
            self.send_body(b"die next\n")
            self.die_next = True
        elif self.path == "/secrets":
            # The credentials and the cookies that arrived.
            auth = self.headers.get("Authorization", "")
            cookie = self.headers.get("Cookie", "")
            self.send_body(f"auth={auth} cookie={cookie}\n".encode())
        elif self.path.startswith("/to?"):
            # A redirect to the URL after the "?".
            self.send_response(302)
            self.send_header("Location", self.path[4:])
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif self.path == "/digest":
            # A Digest challenge, and "ok" for any request with credentials.
            if "Authorization" in self.headers:
                self.send_body(b"ok\n")
            else:
                self.send_response(401)
                self.send_header("WWW-Authenticate", 'Digest realm="r", nonce="n1", qop="auth"')
                self.send_header("Content-Length", "0")
                self.end_headers()
        elif self.path in ("/http10", "/http10-keep"):
            # An HTTP/1.0 response, which closes the connection unless it says keep-alive.
            keep = self.path == "/http10-keep"
            head = b"HTTP/1.0 200 OK\r\nContent-Length: 3\r\n"
            if keep:
                head += b"Connection: keep-alive\r\n"
            self.wfile.write(head + b"\r\nok\n")
            self.close_connection = not keep
        elif self.path == "/to-https":
            https_port = self.server.https_port
            self.send_response(302)
            self.send_header("Location", f"https://localhost:{https_port}/")
            self.send_header("Content-Length", "0")
            self.end_headers()
        else:
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()


class Server(http.server.ThreadingHTTPServer):
    daemon_threads = True


class HaproxyServer(Server):
    """HTTPS after one line of the PROXY protocol, which --haproxy-protocol sends before TLS.
    The line is read a byte at a time, so that no byte of TLS goes with it."""

    def __init__(self, address, handler, context):
        super().__init__(address, handler)
        self.context = context

    def get_request(self):
        sock, address = self.socket.accept()
        sock.settimeout(5)
        line = b""
        while not line.endswith(b"\r\n") and len(line) < 108:
            byte = sock.recv(1)
            if not byte:
                break
            line += byte
        sock.settimeout(None)
        tls = self.context.wrap_socket(sock, server_side=True)
        tls.haproxy_line = line
        return tls, address


def drain(sock):
    """Read what the client still sends, until it closes or for 5 seconds, then close."""
    try:
        sock.settimeout(5)
        while sock.recv(65536):
            pass
    except OSError:
        pass
    finally:
        sock.close()


class RefusesWithAlert:
    """A TLS server that refuses a client in the handshake, such as one with no certificate,
    and whose alert must reach the client. A socket closed with bytes that it did not read sends
    a reset, which can come before the alert, and the client then sees only the reset. So after
    a failed handshake the server reads until the client closes."""

    def __init__(self, address, handler, context):
        super().__init__(address, handler)
        self.context = context

    def get_request(self):
        sock, address = self.socket.accept()
        tls = self.context.wrap_socket(sock, server_side=True, do_handshake_on_connect=False)
        try:
            tls.do_handshake()
        except OSError:
            raw = socket.socket(fileno=tls.detach())
            threading.Thread(target=drain, args=(raw,), daemon=True).start()
            raise
        return tls, address


class UnixServer(socketserver.ThreadingUnixStreamServer):
    daemon_threads = True

    def __init__(self, path, handler):
        if os.path.exists(path):
            os.unlink(path)
        super().__init__(path, handler)


def pipe(a, b):
    try:
        while True:
            data = a.recv(65536)
            if not data:
                break
            b.sendall(data)
    except OSError:
        pass
    finally:
        try:
            b.shutdown(socket.SHUT_WR)
        except OSError:
            pass


class ProxyHandler(socketserver.BaseRequestHandler):
    def handle(self):
        data = b""
        while b"\r\n\r\n" not in data:
            more = self.request.recv(4096)
            if not more:
                return
            data += more
        first = data.split(b"\r\n", 1)[0]
        with open(PROXY_LOG, "ab") as log:
            log.write(first + b"\n")
        parts = first.split()
        if len(parts) < 2 or parts[0] != b"CONNECT":
            self.request.sendall(b"HTTP/1.1 405 Only CONNECT\r\nContent-Length: 0\r\n\r\n")
            return
        host, port = parts[1].rsplit(b":", 1)
        if port == b"1":
            self.request.sendall(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 4\r\n\r\nno\r\n")
            return
        if port == b"2":
            # A byte after the reply, in the same write, which is not the server's.
            self.request.sendall(b"HTTP/1.1 200 Connection established\r\n\r\nX")
            return
        upstream = socket.create_connection((host.decode(), int(port)))
        self.request.sendall(b"HTTP/1.1 200 Connection established\r\n\r\n")
        if isinstance(self.request, ssl.SSLSocket):
            # One TLS socket must not be read and written from two threads at once.
            relay(self.request, upstream)
            upstream.close()
            return
        t = threading.Thread(target=pipe, args=(upstream, self.request), daemon=True)
        t.start()
        pipe(self.request, upstream)
        t.join()


def relay(tls, plain):
    """Copy bytes both ways between the TLS socket `tls` and `plain`, until one side ends."""
    while True:
        if tls.pending():
            ready = [tls]
        else:
            ready, _, _ = select.select([tls, plain], [], [], 30)
        if not ready:
            return
        for s in ready:
            try:
                data = s.recv(65536)
            except OSError:
                return
            if not data:
                return
            (plain if s is tls else tls).sendall(data)


def recv_exact(sock, n):
    data = b""
    while len(data) < n:
        more = sock.recv(n - len(data))
        if not more:
            raise ConnectionError("closed")
        data += more
    return data


def recv_until_nul(sock):
    data = b""
    while True:
        b = recv_exact(sock, 1)
        if b == b"\0":
            return data
        data += b


class SocksHandler(socketserver.BaseRequestHandler):
    def log(self, text):
        with open(PROXY_LOG, "a") as log:
            log.write(text + "\n")

    def handle(self):
        try:
            version = recv_exact(self.request, 1)[0]
            if version == 4:
                self.socks4()
            elif version == 5:
                self.socks5()
        except (ConnectionError, OSError):
            pass

    def connect_and_pipe(self, host, port):
        upstream = socket.create_connection((host, port), timeout=5)
        upstream.settimeout(None)
        t = threading.Thread(target=pipe, args=(upstream, self.request), daemon=True)
        t.start()
        pipe(self.request, upstream)
        t.join()

    def socks4(self):
        command, port = struct.unpack("!BH", recv_exact(self.request, 3))
        ip = recv_exact(self.request, 4)
        user = recv_until_nul(self.request).decode()
        if ip[:3] == b"\0\0\0" and ip[3] != 0:
            host = recv_until_nul(self.request).decode()
            self.log(f"SOCKS4a {host}:{port} user={user}")
        else:
            host = socket.inet_ntoa(ip)
            self.log(f"SOCKS4 {host}:{port} user={user}")
        reply = struct.pack("!BBH", 0, 91 if port == 1 else 90, port) + ip
        if port == 2:
            # A byte after the reply, in the same write, which is not the server's.
            self.request.sendall(reply + b"X")
            return
        if port == 1:
            self.request.sendall(reply)
            return
        try:
            upstream_ok = socket.create_connection((host, port), timeout=5)
            upstream_ok.close()
        except OSError:
            self.request.sendall(struct.pack("!BBH", 0, 91, port) + ip)
            return
        self.request.sendall(reply)
        self.connect_and_pipe(host, port)

    def socks5(self):
        count = recv_exact(self.request, 1)[0]
        methods = recv_exact(self.request, count)
        user = ""
        if 2 in methods:
            self.request.sendall(b"\x05\x02")
            recv_exact(self.request, 1)
            user = recv_exact(self.request, recv_exact(self.request, 1)[0]).decode()
            password = recv_exact(self.request, recv_exact(self.request, 1)[0]).decode()
            if (user, password) != ("user", "secret"):
                self.log(f"SOCKS5 rejected user={user}")
                self.request.sendall(b"\x01\x01")
                return
            self.request.sendall(b"\x01\x00")
        else:
            self.request.sendall(b"\x05\x00")
        _ver, _cmd, _rsv, atyp = recv_exact(self.request, 4)
        if atyp == 1:
            host = socket.inet_ntoa(recv_exact(self.request, 4))
        elif atyp == 4:
            host = socket.inet_ntop(socket.AF_INET6, recv_exact(self.request, 16))
        else:
            host = recv_exact(self.request, recv_exact(self.request, 1)[0]).decode()
        port = struct.unpack("!H", recv_exact(self.request, 2))[0]
        self.log(f"SOCKS5 atyp={atyp} {host}:{port} user={user}")
        bound = b"\x01\x7f\x00\x00\x01\x00\x00"
        if port == 2:
            # A byte after the reply, in the same write, which is not the server's.
            self.request.sendall(b"\x05\x00\x00" + bound + b"X")
            return
        if port == 1:
            # 2: connection not allowed by ruleset.
            self.request.sendall(b"\x05\x02\x00" + bound)
            return
        try:
            upstream_ok = socket.create_connection((host, port), timeout=5)
            upstream_ok.close()
        except OSError:
            # 5: connection refused.
            self.request.sendall(b"\x05\x05\x00" + bound)
            return
        self.request.sendall(b"\x05\x00\x00" + bound)
        self.connect_and_pipe(host, port)


class Proxy(socketserver.ThreadingTCPServer):
    daemon_threads = True
    allow_reuse_address = True


class MtlsServer(RefusesWithAlert, Server):
    pass


class MtlsProxy(RefusesWithAlert, Proxy):
    pass


class MuteHandler(socketserver.BaseRequestHandler):
    def handle(self):
        time.sleep(10)


# The sockets of the holes, which must stay open.
HOLES = []


# The most connections that fill the queue of a hole.
HOLE_FILLERS = 300


class NoHole(Exception):
    """The system answers each connect to a listener, however full its queue."""


def hole(family, host, port):
    """A listener at host:port that never answers a connect: its queue of connections is full,
    so the system drops each SYN, and the client waits until it gives up. Gives the port.

    Connections fill the queue until one of them waits for an answer: the second one on Linux,
    whose queue of `listen(0)` holds one, and a later one on macOS. Raises NoHole when none
    waits."""
    sock = socket.socket(family, socket.SOCK_STREAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    sock.bind((host, port))
    sock.listen(0)
    HOLES.append(sock)
    port = sock.getsockname()[1]
    for n in range(HOLE_FILLERS):
        filler = socket.socket(family, socket.SOCK_STREAM)
        filler.setblocking(False)
        try:
            filler.connect((host, port))
        except BlockingIOError:
            pass
        HOLES.append(filler)
        if n >= 1 and not select.select([], [filler], [], 0.1)[1]:
            return port
    raise NoHole()


def hole_ports(https_port):
    """The two ports of happy eyeballs, and the plain HTTP server of the first, or 0, 0 and None
    with no IPv6. A port that 127.0.0.1 already uses is tried again with another one."""
    for _ in range(50):
        try:
            port = hole(socket.AF_INET6, "::1", 0)
        except (OSError, NoHole):
            return 0, 0, None
        try:
            web = Server(("127.0.0.1", port), Handler)
        except OSError:
            continue
        web.https_port = https_port
        break
    else:
        return 0, 0, None
    for _ in range(50):
        try:
            both = hole(socket.AF_INET6, "::1", 0)
        except NoHole:
            return 0, 0, None
        try:
            hole(socket.AF_INET, "127.0.0.1", both)
        except OSError:
            continue
        except NoHole:
            return 0, 0, None
        time.sleep(0.2)
        return port, both, web
    return 0, 0, None


def main():
    # The fillers of the holes are many open files on macOS.
    soft, hard = resource.getrlimit(resource.RLIMIT_NOFILE)
    want = 4096 if hard == resource.RLIM_INFINITY else min(4096, hard)
    if soft != resource.RLIM_INFINITY and soft < want:
        resource.setrlimit(resource.RLIMIT_NOFILE, (want, hard))
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(os.path.join(CERT_DIR, "server.pem"),
                            os.path.join(CERT_DIR, "server.key"))
    https = Server(("127.0.0.1", 0), Handler)
    https.socket = context.wrap_socket(https.socket, server_side=True)
    plain = Server(("127.0.0.1", 0), Handler)
    plain.https_port = https.server_address[1]
    proxy = Proxy(("127.0.0.1", 0), ProxyHandler)
    mute = Proxy(("127.0.0.1", 0), MuteHandler)
    socks = Proxy(("127.0.0.1", 0), SocksHandler)
    mtls_context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    mtls_context.load_cert_chain(os.path.join(CERT_DIR, "server.pem"),
                                 os.path.join(CERT_DIR, "server.key"))
    mtls_context.verify_mode = ssl.CERT_REQUIRED
    mtls_context.load_verify_locations(os.path.join(CERT_DIR, "client-ca.pem"))
    mtls = MtlsServer(("127.0.0.1", 0), Handler, mtls_context)
    # The proxy again, over TLS with the certificate of the HTTPS server: an HTTPS proxy.
    tls_proxy = Proxy(("127.0.0.1", 0), ProxyHandler)
    tls_proxy.socket = context.wrap_socket(tls_proxy.socket, server_side=True)
    folder = os.path.dirname(os.path.abspath(PORT_FILE))
    unix_http = UnixServer(os.path.join(folder, "unix-http.sock"), Handler)
    unix_http.https_port = https.server_address[1]
    unix_https = UnixServer(os.path.join(folder, "unix-https.sock"), Handler)
    unix_https.socket = context.wrap_socket(unix_https.socket, server_side=True)
    unix_socks = UnixServer(os.path.join(folder, "unix-socks.sock"), SocksHandler)
    tls12_context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls12_context.load_cert_chain(os.path.join(CERT_DIR, "server.pem"),
                                  os.path.join(CERT_DIR, "server.key"))
    tls12_context.maximum_version = ssl.TLSVersion.TLSv1_2
    tls12 = Server(("127.0.0.1", 0), Handler)
    tls12.socket = tls12_context.wrap_socket(tls12.socket, server_side=True)
    haproxy = HaproxyServer(("127.0.0.1", 0), Handler, context)
    mtls_proxy = MtlsProxy(("127.0.0.1", 0), ProxyHandler, mtls_context)
    opt_context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    opt_context.load_cert_chain(os.path.join(CERT_DIR, "server.pem"),
                                os.path.join(CERT_DIR, "server.key"))
    opt_context.verify_mode = ssl.CERT_OPTIONAL
    opt_context.load_verify_locations(os.path.join(CERT_DIR, "client-ca.pem"))
    opt_mtls = Server(("127.0.0.1", 0), Handler)
    opt_mtls.socket = opt_context.wrap_socket(opt_mtls.socket, server_side=True)
    hole_port, holes_port, hole_web = hole_ports(https.server_address[1])
    servers = [https, plain, proxy, mute, socks, mtls, tls_proxy, unix_http, unix_https,
               unix_socks, tls12, haproxy, mtls_proxy, opt_mtls]
    if hole_web:
        servers.append(hole_web)
    for server in servers:
        threading.Thread(target=server.serve_forever, daemon=True).start()
    with open(PORT_FILE + ".tmp", "w") as f:
        f.write(f"{https.server_address[1]} {plain.server_address[1]} {proxy.server_address[1]} "
                f"{mute.server_address[1]} {socks.server_address[1]} "
                f"{mtls.server_address[1]} {tls_proxy.server_address[1]} "
                f"{unix_http.server_address} {unix_https.server_address} "
                f"{unix_socks.server_address} {tls12.server_address[1]} "
                f"{haproxy.server_address[1]} {mtls_proxy.server_address[1]} "
                f"{opt_mtls.server_address[1]} {hole_port} {holes_port}\n")
    os.replace(PORT_FILE + ".tmp", PORT_FILE)
    threading.Event().wait()


if __name__ == "__main__":
    main()
