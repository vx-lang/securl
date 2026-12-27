#!/usr/bin/env python3
"""HTTP/2 servers for the HTTP/2 tests of securl, built on the h2 package (python-hyper).

    python3 tests/h2/server.py CERT_DIR PORT_FILE

It serves HTTP/2 over TLS (ALPN h2) and HTTP/2 over plain TCP (prior knowledge) on free ports
of 127.0.0.1, and writes them to PORT_FILE as "tls plain". The paths:

  /               "hello over h2"
  /big            1 MiB in many DATA frames, so that securl must send WINDOW_UPDATE
  /echo           the length and a checksum of the request body, read with flow control
  /early          a 413 before reading the request body
  /trailers       a body and then trailers
  /padded         a DATA frame with padding
  /long-headers   a header block larger than a frame, so it needs CONTINUATION
  /reset          RST_STREAM with the error INTERNAL_ERROR
  /redirect       a 302 to /
  /cookie         a Set-Cookie header, and the Cookie header of the request in the body
  /headers        the request headers, one per line, in the body
  /small-frames   SETTINGS_MAX_FRAME_SIZE stays 16384, and the body comes in 100-byte frames
  /ping           a PING before the response
  /goaway         GOAWAY, with this stream as the last one, after the response
  /stream         "stream N", the number of the stream, to tell a reused connection
  /refuse         RST_STREAM with REFUSED_STREAM on each stream but the first of a connection,
                  else as /stream
  /dns-query      DNS over HTTPS: a POST of a DNS query answers A 127.0.0.1 for a name under
                  .example. Each question is kept as "STREAM TYPE NAME".
  /dns-log        the questions that /dns-query kept, one per line, which it then forgets
  /alt-svc?VALUE  an Alt-Svc header with the value VALUE, decoded
  /endless-continuation  a header block whose CONTINUATION frames never end: 4 MiB of them,
                  and then the server waits
  /window-zero-conn, /window-zero-stream, /window-overflow-conn, /window-overflow-stream
                  a WINDOW_UPDATE that RFC 9113 forbids (an increment of 0, or a window above
                  2^31 - 1) on the connection or on the stream, and then the response
  /settings-N     a SETTINGS frame of N entries, and then the response
  /pings?N        N PING frames in one write, and then the response
  /glitches-below, /glitches-priority, /glitches-unknown, /glitches-empty-data
                  frames that do no work (GLITCHES), and then the response
"""
import hashlib
import struct
import os
import socket
import ssl
import sys
import urllib.parse
import threading
import time

import h2.config
import h2.connection
import h2.events
import h2.settings

CERT_DIR, PORT_FILE = sys.argv[1], sys.argv[2]


def raw_frame(kind, flags, stream, payload):
    """A frame as bytes, sent past the state machine of h2."""
    return (len(payload).to_bytes(3, "big") + bytes([kind, flags])
            + stream.to_bytes(4, "big") + payload)


# The bad WINDOW_UPDATE frames: (on the stream, increment).
BAD_WINDOWS = {
    "/window-zero-conn": (False, 0),
    "/window-zero-stream": (True, 0),
    "/window-overflow-conn": (False, 2**31 - 1),
    "/window-overflow-stream": (True, 2**31 - 1),
}


# The frames that nghttp2 counts as glitches, of which it takes 10000 at once:
# (PRIORITY, unknown type, empty DATA).
GLITCHES = {
    "/glitches-below": (3000, 3000, 3000),
    "/glitches-priority": (12000, 0, 0),
    "/glitches-unknown": (0, 12000, 0),
    "/glitches-empty-data": (0, 0, 12000),
}


def literal(name, value):
    """An HPACK field without indexing and with a new name, past the checks of h2."""
    return b"\x00" + hpack_int(len(name), 7) + name + hpack_int(len(value), 7) + value


def hpack_int(n, prefix, flags=0):
    """The integer `n` of HPACK with an N-bit prefix, under the high bits `flags`."""
    top = (1 << prefix) - 1
    if n < top:
        return bytes([flags | n])
    out = [flags | top]
    n -= top
    while n >= 128:
        out.append(n % 128 + 128)
        n //= 128
    return bytes(out + [n])


def raw_response(path, stream):
    """The frames of the raw responses of RAW, which h2 would refuse to send."""
    head = raw_frame(1, 4, stream, b"\x88")
    body = raw_frame(0, 0, stream, b"body\n")
    if path == "/upper-name":
        return raw_frame(1, 5, stream, b"\x88" + literal(b"X-Upper", b"1"))
    if path == "/lf-value":
        fields = literal(b"x-bad", b"a\nInjected: yes") + literal(b"x-ok", b"fine")
        return raw_frame(1, 4, stream, b"\x88" + fields) + raw_frame(0, 1, stream, b"body\n")
    if path == "/pseudo-trailer":
        return head + body + raw_frame(1, 5, stream, literal(b":status", b"500"))
    if path == "/trailer-continuations":
        # Trailers in a HEADERS frame and 9 CONTINUATION frames: nghttp2 takes 8.
        frames = head + body + raw_frame(1, 1, stream, literal(b"t", b"0"))
        for i in range(9):
            flags = 4 if i == 8 else 0
            frames += raw_frame(9, flags, stream, literal(b"t%d" % i, b"1"))
        return frames
    if path == "/hpack-bomb":
        # A field of 4000 bytes into the table, then index 62 again and again in 9
        # CONTINUATION frames: 150 KB that would decode to 600 MB of fields.
        entry = b"\x88\x40" + hpack_int(1, 7) + b"x" + hpack_int(4000, 7) + b"a" * 4000
        frames = raw_frame(1, 0, stream, entry)
        for i in range(9):
            frames += raw_frame(9, 4 if i == 8 else 0, stream, b"\xbe" * 16384)
        return frames
    raise KeyError(path)


# The responses that break the rules of HTTP/2 for fields, which securl must refuse or drop.
RAW = ("/upper-name", "/lf-value", "/pseudo-trailer", "/trailer-continuations", "/hpack-bomb")


def respond(conn, sock, stream, status, headers, body, end=True):
    conn.send_headers(stream, [(":status", str(status))] + headers)
    send_body(conn, sock, stream, body, end)


def send_body(conn, sock, stream, body, end=True, frame=16384):
    sock.sendall(conn.data_to_send())
    sent = 0
    while sent < len(body):
        window = conn.local_flow_control_window(stream)
        if window <= 0:
            wait_for_window(conn, sock)
            continue
        size = min(window, frame, len(body) - sent)
        conn.send_data(stream, body[sent:sent + size])
        sent += size
        sock.sendall(conn.data_to_send())
    if end:
        conn.end_stream(stream)
    sock.sendall(conn.data_to_send())


def wait_for_window(conn, sock):
    data = sock.recv(65536)
    if not data:
        raise ConnectionError("closed")
    # The other events, such as a request that came meanwhile, wait for the loop of `handle`.
    conn.pending.extend(conn.receive_data(data))
    sock.sendall(conn.data_to_send())


def handle(sock):
    config = h2.config.H2Configuration(client_side=False, header_encoding="utf-8")
    conn = h2.connection.H2Connection(config=config)
    conn.pending = []
    conn.initiate_connection()
    sock.sendall(conn.data_to_send())
    bodies = {}
    heads = {}
    try:
        while True:
            data = sock.recv(65536)
            if not data:
                return
            events = list(conn.receive_data(data))
            while events or conn.pending:
                events.extend(conn.pending)
                conn.pending.clear()
                event = events.pop(0)
                if isinstance(event, h2.events.RequestReceived):
                    heads[event.stream_id] = dict(event.headers)
                    heads[event.stream_id]["_list"] = event.headers
                    bodies[event.stream_id] = b""
                    path = heads[event.stream_id][":path"]
                    if path == "/early":
                        respond(conn, sock, event.stream_id, 413, [("content-length", "9")],
                                b"too much\n")
                    if event.stream_ended:
                        serve(conn, sock, event.stream_id, heads[event.stream_id], b"")
                elif isinstance(event, h2.events.DataReceived):
                    bodies[event.stream_id] = bodies.get(event.stream_id, b"") + event.data
                    conn.acknowledge_received_data(event.flow_controlled_length, event.stream_id)
                    if event.stream_ended:
                        serve(conn, sock, event.stream_id, heads[event.stream_id],
                              bodies[event.stream_id])
                elif isinstance(event, h2.events.StreamEnded):
                    pass
                elif isinstance(event, h2.events.ConnectionTerminated):
                    return
            sock.sendall(conn.data_to_send())
    except (ConnectionError, OSError, h2.exceptions.ProtocolError, h2.exceptions.StreamClosedError):
        return
    finally:
        sock.close()


DNS_LOG = []


def dns_answer(stream, query):
    at, labels = 12, []
    while query[at]:
        labels.append(query[at + 1:at + 1 + query[at]].decode())
        at += 1 + query[at]
    name = ".".join(labels)
    qtype = struct.unpack(">H", query[at + 1:at + 3])[0]
    DNS_LOG.append("%d %d %s" % (stream, qtype, name))
    records = []
    if name.endswith(".example") and qtype == 1:
        records.append(b"\xc0\x0c" + struct.pack(">HHIH", 1, 1, 60, 4) + bytes([127, 0, 0, 1]))
    out = struct.pack(">HHHHHH", 0, 0x8180, 1, len(records), 0, 0) + query[12:at + 5]
    return out + b"".join(records)


def serve(conn, sock, stream, head, body):
    path = head[":path"]
    if path == "/dns-query":
        respond(conn, sock, stream, 200, [("content-type", "application/dns-message")],
                dns_answer(stream, body))
    elif path == "/dns-log":
        text = "".join(line + "\n" for line in DNS_LOG)
        DNS_LOG.clear()
        respond(conn, sock, stream, 200, [], text.encode())
    elif path == "/":
        respond(conn, sock, stream, 200, [("content-type", "text/plain")], b"hello over h2\n")
    elif path == "/big":
        chunk = bytes(range(256)) * 64
        respond(conn, sock, stream, 200, [("content-length", str(1 << 20))], chunk * 64)
    elif path == "/echo":
        text = "%d %s\n" % (len(body), hashlib.sha256(body).hexdigest()[:16])
        respond(conn, sock, stream, 200, [], text.encode())
    elif path == "/early":
        pass
    elif path == "/trailers":
        conn.send_headers(stream, [(":status", "200")])
        send_body(conn, sock, stream, b"body before trailers\n", end=False)
        conn.send_headers(stream, [("x-checksum", "abc123"), ("x-done", "yes")], end_stream=True)
    elif path == "/padded":
        conn.send_headers(stream, [(":status", "200"), ("x-padded", "yes")])
        sock.sendall(conn.data_to_send())
        conn.send_data(stream, b"padded data\n", pad_length=20, end_stream=True)
    elif path == "/long-headers":
        headers = [(":status", "200")] + [("x-long-%d" % i, "v" * 200) for i in range(120)]
        conn.send_headers(stream, headers)
        send_body(conn, sock, stream, b"after a long head\n")
    elif path == "/reset":
        conn.send_headers(stream, [(":status", "200")])
        conn.reset_stream(stream, error_code=2)
    elif path == "/redirect":
        respond(conn, sock, stream, 302, [("location", "/"), ("content-length", "0")], b"")
    elif path == "/cookie":
        cookie = head.get("cookie", "none")
        respond(conn, sock, stream, 200, [("set-cookie", "h2=yes; path=/")],
                ("cookie: %s\n" % cookie).encode())
    elif path.startswith("/alt-svc?"):
        respond(conn, sock, stream, 200,
                [("alt-svc", urllib.parse.unquote(path.split("?", 1)[1]))], b"alt over h2\n")
    elif path == "/headers":
        text = "".join("%s: %s\n" % (k, v) for k, v in head["_list"])
        respond(conn, sock, stream, 200, [], text.encode())
    elif path == "/small-frames":
        conn.send_headers(stream, [(":status", "200")])
        send_body(conn, sock, stream, b"x" * 5000, frame=100)
    elif path == "/ping":
        conn.ping(b"12345678")
        respond(conn, sock, stream, 200, [], b"after a ping\n")
    elif path == "/endless-continuation":
        # Raw frames, past the state machine of h2: HEADERS with ":status: 200" (index 8 of
        # the static table) and no END_HEADERS, then CONTINUATION frames with no END_HEADERS.
        sock.sendall(conn.data_to_send())
        sock.sendall(raw_frame(1, 0, stream, b"\x88"))
        try:
            for _ in range(256):
                sock.sendall(raw_frame(9, 0, stream, b"\x00" * 16384))
            time.sleep(30)
        except OSError:
            # securl hung up at its limit, as it should.
            pass
        return
    elif path.startswith("/settings-"):
        # A SETTINGS frame of N entries of ids that no one uses, then the response.
        n = int(path[len("/settings-"):])
        entries = b"".join((0x100 + i).to_bytes(2, "big") + b"\x00\x00\x00\x00" for i in range(n))
        sock.sendall(conn.data_to_send())
        sock.sendall(raw_frame(4, 0, 0, entries))
        respond(conn, sock, stream, 200, [], b"%d settings\n" % n)
    elif path.startswith("/pings?"):
        # N PING frames in one write, then the response.
        n = int(path[len("/pings?"):])
        sock.sendall(conn.data_to_send())
        try:
            sock.sendall(b"".join(raw_frame(6, 0, 0, b"%08d" % i) for i in range(n)))
        except OSError:
            # securl hung up at its limit, as it should.
            return
        respond(conn, sock, stream, 200, [], b"%d pings\n" % n)
    elif path in GLITCHES:
        # Raw frames that do no work: PRIORITY on the stream, frames of an unknown type, and
        # empty DATA frames after the HEADERS of the response, N of each kind, and then the
        # rest of the response. h2 does not know of the response, so the connection stays.
        priority, unknown, empty = GLITCHES[path]
        sock.sendall(conn.data_to_send())
        frames = [raw_frame(1, 4, stream, b"\x88")]
        frames += [raw_frame(2, 0, stream, b"\x00\x00\x00\x00\x10")] * priority
        frames += [raw_frame(0x20, 0, 0, b"")] * unknown
        frames += [raw_frame(0, 0, stream, b"")] * empty
        frames.append(raw_frame(0, 1, stream, b"below the limit\n"))
        try:
            sock.sendall(b"".join(frames))
        except OSError:
            # securl hung up at its limit, as it should.
            return
    elif path in RAW:
        sock.sendall(conn.data_to_send())
        try:
            sock.sendall(raw_response(path, stream))
            time.sleep(1)
        except OSError:
            # securl hung up, as it should.
            pass
        return
    elif path in BAD_WINDOWS:
        on_stream, increment = BAD_WINDOWS[path]
        sock.sendall(conn.data_to_send())
        sock.sendall(raw_frame(8, 0, stream if on_stream else 0, increment.to_bytes(4, "big")))
        respond(conn, sock, stream, 200, [], b"the client took a bad WINDOW_UPDATE\n")
    elif path == "/goaway":
        respond(conn, sock, stream, 200, [], b"then goaway\n")
        conn.close_connection(last_stream_id=stream)
        sock.sendall(conn.data_to_send())
        # h2 takes no frame after its GOAWAY. Wait for the client to close, so that no reset
        # loses the response.
        while sock.recv(65536):
            pass
        return
    elif path == "/refuse" and stream > 1:
        conn.reset_stream(stream, error_code=7)
    elif path in ("/stream", "/refuse"):
        respond(conn, sock, stream, 200, [], b"stream %d\n" % stream)
    else:
        respond(conn, sock, stream, 404, [("content-length", "0")], b"")
    sock.sendall(conn.data_to_send())


def listen(wrap):
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("127.0.0.1", 0))
    s.listen(16)

    def loop():
        while True:
            c, _ = s.accept()
            try:
                c = wrap(c)
            except (ssl.SSLError, OSError):
                c.close()
                continue
            threading.Thread(target=handle, args=(c,), daemon=True).start()
    threading.Thread(target=loop, daemon=True).start()
    return s.getsockname()[1]


def main():
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(os.path.join(CERT_DIR, "server.pem"), os.path.join(CERT_DIR, "server.key"))
    context.set_alpn_protocols(["h2"])
    tls_port = listen(lambda c: context.wrap_socket(c, server_side=True))
    plain_port = listen(lambda c: c)
    with open(PORT_FILE + ".tmp", "w") as f:
        f.write("%d %d\n" % (tls_port, plain_port))
    os.replace(PORT_FILE + ".tmp", PORT_FILE)
    threading.Event().wait()


if __name__ == "__main__":
    main()
