#!/usr/bin/env python3
"""HTTP/3 servers for the HTTP/3 tests of securl, built on aioquic.

    python3 tests/h3/server.py CERT_DIR PORT_FILE

It serves HTTP/3 on a free UDP port of 127.0.0.1, and HTTP/1.1 over TLS on the TCP port of the
same number, whose responses offer HTTP/3 with Alt-Svc. A second UDP port drops each datagram,
as a firewall that blocks QUIC does, and its TCP port serves HTTP/1.1 over TLS too. Three TCP
ports are CONNECT-UDP proxies (RFC 9298) over HTTP/1.1: plain, over TLS, and one that wants the
credentials user:pass. It writes "port silent proxy tls_proxy auth_proxy" to PORT_FILE, and the
head of each request to a proxy to proxy.log next to it. The proxies take these headers of the
request, which `--proxy-header` sends:

  X-Refuse: yes        a 403
  X-Status: 200        a 200 in place of the 101
  X-Padding: yes       a capsule of an unknown type after the 101 and before each datagram, and
                       a datagram of context 1, which the client must skip
  X-Close-After: N     close the tunnel once N bytes of datagrams went to the client

The paths of HTTP/3:

  /               "hello over h3"
  /big            1 MiB in DATA frames of 16 KiB
  /echo           the length and a checksum of the request body
  /early          a 413 before the request body ends
  /peer           the address and port of the client
  /trailers       a body and then trailers
  /trailers-data  DATA after the trailers; /two-trailers, two blocks of trailers;
                  /trailer-status, a pseudo-header in the trailers
  /reset          the stream reset with H3_INTERNAL_ERROR
  /close          the connection closed with H3_EXCESSIVE_LOAD and the reason "busy"
  /redirect       a 302 to /
  /headers        the request headers, one per line, in the body
  /stream         "stream N", the number of the stream, to tell a reused connection
  /goaway         GOAWAY after the response
  /alt-svc?VALUE  an Alt-Svc header with the value VALUE, decoded
  /unknown-frame  a frame of a reserved type before the HEADERS and inside the body
  /bad-frame      a frame of HTTP/2 (WINDOW_UPDATE, type 8) on the request stream
  /data-first     DATA before the HEADERS
  /no-status      a response head without :status
  /status-101     a response with the status 101, which HTTP/3 forbids
  /interim        a 103 with a Link header before the 200
  /cookie         a Set-Cookie header, and the Cookie header of the request in the body
  /head-body      a body even for HEAD, which HTTP/3 forbids

A HEAD request gets the head of the GET, with no body.
"""
import asyncio
import hashlib
import os
import socket
import ssl
import sys
import threading
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from aioquic.asyncio import QuicConnectionProtocol, serve
from aioquic.buffer import encode_uint_var
from aioquic.h3.connection import H3_ALPN, ErrorCode, H3Connection, encode_frame
from aioquic.h3.events import DataReceived, HeadersReceived
from aioquic.quic.configuration import QuicConfiguration
from aioquic.quic.events import ProtocolNegotiated

CERT_DIR, PORT_FILE = sys.argv[1], sys.argv[2]


class Request:
    def __init__(self, headers):
        self.headers = headers
        self.body = b""
        self.answered = False


class H3Server(QuicConnectionProtocol):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.http = None
        self.requests = {}
        # The largest datagram of the connection, and the number above 1400 bytes, for
        # /datagrams.
        self.largest = 0
        self.large = 0

    def datagram_received(self, data, addr):
        self.largest = max(self.largest, len(data))
        self.large += len(data) > 1400
        super().datagram_received(data, addr)

    def quic_event_received(self, event):
        if isinstance(event, ProtocolNegotiated) and event.alpn_protocol in H3_ALPN:
            self.http = H3Connection(self._quic)
        if self.http is None:
            return
        for e in self.http.handle_event(event):
            if isinstance(e, HeadersReceived) and e.stream_id not in self.requests:
                self.requests[e.stream_id] = Request(e.headers)
                path = dict(e.headers).get(b":path", b"/")
                if path == b"/early":
                    self.answer(e.stream_id)
            elif isinstance(e, DataReceived) and e.stream_id in self.requests:
                self.requests[e.stream_id].body += e.data
            else:
                continue
            if e.stream_ended:
                self.answer(e.stream_id)
        self.transmit()

    def respond(self, stream, status, headers, body, end=True):
        head_only = dict(self.requests[stream].headers).get(b":method") == b"HEAD"
        self.http.send_headers(stream, [(b":status", str(status).encode())] + headers,
                               end_stream=head_only and end)
        if not head_only:
            self.http.send_data(stream, body, end)

    def raw(self, stream, data, end=False):
        self._quic.send_stream_data(stream, data, end)

    def answer(self, stream):
        req = self.requests[stream]
        if req.answered:
            return
        req.answered = True
        head = dict(req.headers)
        path = head.get(b":path", b"/").decode()
        if path == "/":
            self.respond(stream, 200, [], b"hello over h3\n")
        elif path == "/big":
            self.http.send_headers(stream, [(b":status", b"200")])
            for i in range(64):
                self.http.send_data(stream, bytes([97 + i % 26]) * 16384, i == 63)
        elif path == "/echo":
            text = "%d %s\n" % (len(req.body), hashlib.sha256(req.body).hexdigest())
            self.respond(stream, 200, [], text.encode())
        elif path == "/early":
            self.respond(stream, 413, [], b"too large\n")
        elif path == "/datagrams":
            text = "largest %d, %s above 1400 bytes\n" % (
                self.largest, "many" if self.large >= 100 else "few")
            self.respond(stream, 200, [], text.encode())
        elif path == "/trailers":
            self.respond(stream, 200, [(b"trailer", b"x-checksum")], b"body\n", end=False)
            self.http.send_headers(stream, [(b"x-checksum", b"abc")], end_stream=True)
        elif path == "/trailers-data":
            # DATA after the trailers, which nghttp3 refuses (RFC 9114, 4.1).
            self.respond(stream, 200, [], b"body\n", end=False)
            self.http.send_headers(stream, [(b"x-checksum", b"abc")])
            self.raw(stream, encode_frame(0, b"after\n"), True)
        elif path == "/two-trailers":
            # The second block goes raw: aioquic sends no HEADERS after the trailers.
            self.respond(stream, 200, [], b"body\n", end=False)
            self.http.send_headers(stream, [(b"x-a", b"1")])
            self.raw(stream, encode_frame(1, literal_block([(b"x-b", b"2")])), True)
        elif path == "/trailer-status":
            self.respond(stream, 200, [], b"body\n", end=False)
            self.http.send_headers(stream, [(b":status", b"500")], end_stream=True)
        elif path == "/peer":
            # The address and port that the client's datagrams come from.
            addr = self._quic._network_paths[0].addr
            self.respond(stream, 200, [], b"%s %d\n" % (addr[0].encode(), addr[1]))
        elif path == "/reset":
            self._quic.reset_stream(stream, ErrorCode.H3_INTERNAL_ERROR)
        elif path == "/close":
            self._quic.close(error_code=ErrorCode.H3_EXCESSIVE_LOAD, reason_phrase="busy")
        elif path == "/redirect":
            self.respond(stream, 302, [(b"location", b"/")], b"")
        elif path == "/headers":
            lines = b"".join(k + b": " + v + b"\n" for k, v in req.headers)
            self.respond(stream, 200, [], lines)
        elif path == "/stream":
            self.respond(stream, 200, [], b"stream %d\n" % stream)
        elif path == "/goaway":
            self.respond(stream, 200, [], b"going away\n")
            self.http.send_goaway()
        elif path.startswith("/alt-svc?"):
            value = urllib.parse.unquote(path[len("/alt-svc?"):]).encode()
            self.respond(stream, 200, [(b"alt-svc", value)], b"alt-svc\n")
        elif path == "/unknown-frame":
            self.raw(stream, encode_frame(0x21 + 0x1f * 3, b"ignored"))
            self.http.send_headers(stream, [(b":status", b"200")])
            self.http.send_data(stream, b"one ", False)
            self.raw(stream, encode_frame(0x21, b""))
            self.http.send_data(stream, b"two\n", True)
        elif path == "/bad-frame":
            self.raw(stream, encode_frame(8, b"\x00\x00\x00\x01"), True)
        elif path == "/data-first":
            self.raw(stream, encode_frame(0, b"early"), True)
        elif path == "/no-status":
            self.http.send_headers(stream, [(b"x-a", b"b")], end_stream=True)
        elif path == "/status-101":
            self.respond(stream, 101, [], b"")
        elif path == "/interim":
            self.http.send_headers(stream, [(b":status", b"103"), (b"link", b"</a.css>")])
            self.respond(stream, 200, [], b"final\n")
        elif path == "/head-body":
            self.http.send_headers(stream, [(b":status", b"200")])
            self.http.send_data(stream, b"a body\n", True)
        elif path == "/cookie":
            cookie = head.get(b"cookie", b"")
            self.respond(stream, 200, [(b"set-cookie", b"h3=yes; Path=/")], cookie + b"\n")
        else:
            self.respond(stream, 404, [], b"not here\n")


class H1Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        body = b"hello over h1\n"
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Alt-Svc", 'h3=":%d"' % self.server.server_port)
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def qpack_int(prefix_bits, first, v):
    """An integer of QPACK with an N-bit prefix, under the high bits `first`."""
    limit = (1 << prefix_bits) - 1
    if v < limit:
        return bytes([first | v])
    out = [first | limit]
    v -= limit
    while v >= 128:
        out.append((v & 127) | 128)
        v >>= 7
    return bytes(out + [v])


def literal_block(fields):
    """A field section of QPACK with literal names and values, and no dynamic table."""
    out = b"\x00\x00"
    for name, value in fields:
        out += qpack_int(3, 0x20, len(name)) + name + qpack_int(7, 0x00, len(value)) + value
    return out


def varint(v):
    """The variable-length integer `v` (RFC 9000) in 1, 2 or 4 bytes."""
    if v < 64:
        return bytes([v])
    if v < 16384:
        return bytes([0x40 | (v >> 8), v & 0xFF])
    return bytes([0x80 | (v >> 24), (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF])


async def read_varint(reader):
    first = (await reader.readexactly(1))[0]
    size = 1 << (first >> 6)
    value = first & 0x3F
    for b in await reader.readexactly(size - 1):
        value = (value << 8) | b
    return value


def datagram_capsule(payload, context=0):
    body = varint(context) + payload
    return varint(0) + varint(len(body)) + body


class Relay(asyncio.DatagramProtocol):
    """The UDP side of a tunnel: each datagram from the server goes to the client as a capsule."""

    def __init__(self, writer, padding, close_after):
        self.writer = writer
        self.padding = padding
        self.close_after = close_after
        self.sent = 0
        self.transport = None

    def connection_made(self, transport):
        self.transport = transport

    def datagram_received(self, data, addr):
        if self.writer.is_closing():
            return
        out = b""
        if self.padding:
            out += varint(0x2B) + varint(5) + b"skip!" + datagram_capsule(b"other", 1)
        out += datagram_capsule(data)
        self.writer.write(out)
        self.sent += len(data)
        # The end of the tunnel is a FIN, and proxy_client still reads and drops what the
        # client sends. A close would answer those bytes with a reset, which a slow client meets
        # as it sends (exit 55) in place of the end (56).
        if self.close_after is not None and self.sent >= self.close_after:
            self.transport.close()
            if self.writer.can_write_eof():
                self.writer.write_eof()
            else:
                self.writer.close()


async def proxy_client(reader, writer, need_auth):
    """One connection to a CONNECT-UDP proxy."""
    relay = None
    try:
        while True:
            head = await reader.readuntil(b"\r\n\r\n")
            with open(os.path.join(os.path.dirname(PORT_FILE), "proxy.log"), "ab") as log:
                log.write(head)
            lines = head.decode("latin-1").split("\r\n")
            method, target, _version = lines[0].split(" ", 2)
            headers = {}
            for line in lines[1:]:
                if ":" in line:
                    name, value = line.split(":", 1)
                    headers[name.strip().lower()] = value.strip()
            if need_auth and headers.get("proxy-authorization") != "Basic dXNlcjpwYXNz":
                writer.write(b"HTTP/1.1 407 Proxy Authentication Required\r\n"
                             b"Proxy-Authenticate: Basic realm=\"masque\"\r\n"
                             b"Content-Length: 0\r\n\r\n")
                await writer.drain()
                continue
            path = urllib.parse.urlsplit(target).path
            parts = path.split("/")
            if (method != "GET" or headers.get("x-refuse") or len(parts) != 7
                    or parts[1:4] != [".well-known", "masque", "udp"]
                    or headers.get("upgrade", "").lower() != "connect-udp"):
                writer.write(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n")
                await writer.drain()
                continue
            host = urllib.parse.unquote(parts[4])
            port = int(parts[5])
            close_after = headers.get("x-close-after")
            loop = asyncio.get_running_loop()
            # The test server listens on 127.0.0.1 alone, and on some hosts, as GitHub's
            # runners, localhost is ::1 first: take an IPv4 address when the name has one.
            found = await loop.getaddrinfo(host, port, type=socket.SOCK_DGRAM)
            found.sort(key=lambda info: info[0] != socket.AF_INET)
            family, address = found[0][0], found[0][4]
            _transport, relay = await loop.create_datagram_endpoint(
                lambda: Relay(writer, bool(headers.get("x-padding")),
                              int(close_after) if close_after else None),
                remote_addr=address[:2], family=family)
            if headers.get("x-status") == "200":
                answer = b"HTTP/1.1 200 OK\r\nCapsule-Protocol: ?1\r\n\r\n"
            else:
                answer = (b"HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\n"
                          b"Upgrade: connect-udp\r\nCapsule-Protocol: ?1\r\n\r\n")
            if headers.get("x-padding"):
                answer += varint(0x2B) + varint(3) + b"pad"
            writer.write(answer)
            await writer.drain()
            break
        while True:
            kind = await read_varint(reader)
            length = await read_varint(reader)
            body = await reader.readexactly(length)
            if kind == 0 and body[:1] == b"\x00" and not relay.transport.is_closing():
                relay.transport.sendto(body[1:])
    except (asyncio.IncompleteReadError, ConnectionError, OSError):
        pass
    finally:
        if relay is not None and relay.transport is not None:
            relay.transport.close()
        writer.close()


async def proxy_server(context=None, need_auth=False):
    server = await asyncio.start_server(
        lambda r, w: proxy_client(r, w, need_auth), "127.0.0.1", 0, ssl=context)
    return server.sockets[0].getsockname()[1]


def tcp_server(port):
    """HTTP/1.1 over TLS on the TCP port `port`, or None when the port is taken."""
    try:
        server = ThreadingHTTPServer(("127.0.0.1", port), H1Handler)
    except OSError:
        return None
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(os.path.join(CERT_DIR, "server.pem"),
                            os.path.join(CERT_DIR, "server.key"))
    context.set_alpn_protocols(["http/1.1"])
    server.socket = context.wrap_socket(server.socket, server_side=True)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


async def main():
    config = QuicConfiguration(is_client=False, alpn_protocols=H3_ALPN)
    config.load_cert_chain(os.path.join(CERT_DIR, "server.pem"),
                           os.path.join(CERT_DIR, "server.key"))
    # A UDP port whose TCP port of the same number is free too.
    while True:
        server = await serve("127.0.0.1", 0, configuration=config, create_protocol=H3Server)
        port = server._transport.get_extra_info("sockname")[1]
        if tcp_server(port) is not None:
            break
        server.close()
    while True:
        silent = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        silent.bind(("127.0.0.1", 0))
        if tcp_server(silent.getsockname()[1]) is not None:
            break
        silent.close()
    proxy = await proxy_server()
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(os.path.join(CERT_DIR, "server.pem"),
                            os.path.join(CERT_DIR, "server.key"))
    tls_proxy = await proxy_server(context)
    auth_proxy = await proxy_server(None, True)
    with open(PORT_FILE + ".tmp", "w") as f:
        f.write("%d %d %d %d %d\n" % (port, silent.getsockname()[1], proxy, tls_proxy, auth_proxy))
    os.replace(PORT_FILE + ".tmp", PORT_FILE)
    await asyncio.Event().wait()


if __name__ == "__main__":
    asyncio.run(main())
