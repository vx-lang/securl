#!/usr/bin/env python3
"""Time securl against curl on the same transfers from a local nginx.

    CURL=/path/to/curl NGINX=/path/to/nginx tests/bench/run.py

Each case runs both programs RUNS times (5), in turns, after one run that is not counted, and
gives the median of the wall time and of the CPU time (user and system), and the largest
resident memory. nginx serves the files from build/bench over HTTP, HTTPS (HTTP/1.1 and
HTTP/2) and HTTP/3; the compressed cases are over HTTP, so that they time the decoder. The
reference curl should be a release build: a build with no CMAKE_BUILD_TYPE has no -O.

It needs nginx with HTTP/3 (1.25 or newer) and DAV, and gzip, zstd and brotli to make the
compressed files. SECURL, CURL, NGINX, BROTLI and RUNS name the programs and the number of
runs. CASES=text runs only the cases whose name has that text, such as CASES=upload.

With --once, it runs each case once with securl alone, for the profile of `make profile`.
"""
import os
import random
import socket
import statistics
import signal
import subprocess
import sys
import threading
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
WORK = os.path.join(ROOT, "build", "bench")
WWW = os.path.join(WORK, "www")
CA = os.path.join(ROOT, "tests", "tls", "certs", "ca.pem")
MB = 1024 * 1024


def make_files():
    """The files that nginx serves, made once: random bytes, and text with its encodings."""
    os.makedirs(WWW, exist_ok=True)
    small = os.path.join(WWW, "1k")
    if not os.path.exists(small):
        with open(small, "wb") as f:
            f.write(os.urandom(1024))
    big = os.path.join(WWW, "100m")
    if not os.path.exists(big) or os.path.getsize(big) != 100 * MB:
        with open(big, "wb") as f:
            for _ in range(100):
                f.write(os.urandom(MB))
    text = os.path.join(WWW, "text")
    if not os.path.exists(text) or os.path.getsize(text) < 100 * MB:
        # Lines of a web server's log: text that compresses about as well as JSON or HTML.
        r = random.Random(7)
        paths = ["/api/v1/items/", "/static/js/app.", "/images/photo-", "/search?q=", "/user/"]
        agents = ["curl/8.23.0", "Mozilla/5.0 (X11; Linux x86_64)", "python-requests/2.32"]
        with open(text, "w") as f:
            size = 0
            while size < 100 * MB:
                line = '2026-12-%02dT%02d:%02d:%02dZ 10.0.%d.%d "GET %s%d HTTP/1.1" %d %d "%s"\n' % (
                    r.randint(1, 28), r.randint(0, 23), r.randint(0, 59), r.randint(0, 59),
                    r.randint(0, 255), r.randint(0, 255), r.choice(paths), r.randint(0, 99999),
                    r.choice([200, 200, 200, 304, 404]), r.randint(100, 90000), r.choice(agents))
                f.write(line)
                size += len(line)
    brotli = os.environ.get("BROTLI", "brotli")
    for name, cmd in (("text.gz", ["gzip", "-6", "-c"]), ("text.zst", ["zstd", "-q", "-3", "-c"]),
                      ("text.br", [brotli, "-q", "5", "-c"])):
        out = os.path.join(WWW, name)
        if not os.path.exists(out) or os.path.getmtime(out) < os.path.getmtime(text):
            # A compressor that fails, or is missing, leaves no file that a later run takes.
            with open(out + ".tmp", "wb") as f:
                subprocess.run(cmd + [text], stdout=f, check=True)
            os.replace(out + ".tmp", out)


def free_port():
    """A port free for both TCP and UDP, for HTTPS and HTTP/3 on the same number."""
    while True:
        t = socket.socket()
        t.bind(("127.0.0.1", 0))
        port = t.getsockname()[1]
        u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            u.bind(("127.0.0.1", port))
            return port
        except OSError:
            continue
        finally:
            t.close()
            u.close()


def start_nginx(plain, tls):
    certs = os.path.join(ROOT, "tests", "tls", "certs")
    encodings = "".join(
        "    location /%s/ { alias %s/; default_type application/octet-stream;"
        " add_header Content-Encoding %s; }\n" % (name, WWW, name)
        for name in ("gzip", "br", "zstd"))
    conf = os.path.join(WORK, "nginx.conf")
    os.makedirs(os.path.join(WORK, "put"), exist_ok=True)
    with open(conf, "w") as f:
        f.write("""worker_processes 2;
pid %(w)s/nginx.pid;
error_log %(w)s/error.log;
events { worker_connections 4096; }
http {
  access_log off;
  keepalive_requests 100000;
  sendfile on;
  client_body_temp_path %(w)s/tmp-body; proxy_temp_path %(w)s/tmp-proxy;
  fastcgi_temp_path %(w)s/tmp-fcgi; uwsgi_temp_path %(w)s/tmp-uwsgi; scgi_temp_path %(w)s/tmp-scgi;
  server {
    listen 127.0.0.1:%(plain)d;
    root %(www)s;
%(enc)s  }
  server {
    listen 127.0.0.1:%(tls)d ssl; listen 127.0.0.1:%(tls)d quic reuseport;
    http2 on; http3 on;
    ssl_certificate %(c)s/server.pem; ssl_certificate_key %(c)s/server.key;
    root %(www)s;
    location /put/ { alias %(w)s/put/; dav_methods PUT; client_max_body_size 0; }
  }
}
""" % {"w": WORK, "www": WWW, "plain": plain, "tls": tls, "c": certs, "enc": encodings})
    nginx = os.environ.get("NGINX", "nginx")
    # nginx takes a variable NGINX as sockets to inherit, and then does not go to the background.
    env = {k: v for k, v in os.environ.items() if k != "NGINX"}
    subprocess.run([nginx, "-e", os.path.join(WORK, "error.log"), "-p", WORK, "-c", conf],
                   check=True, env=env, timeout=30)
    for _ in range(100):
        try:
            socket.create_connection(("127.0.0.1", tls), timeout=1).close()
            return
        except OSError:
            time.sleep(0.05)
    sys.exit("nginx did not start: see %s/error.log" % WORK)


def stop_nginx():
    try:
        with open(os.path.join(WORK, "nginx.pid")) as f:
            os.kill(int(f.read()), 15)
    except (OSError, ValueError):
        pass


def run_once(program, args):
    """Wall seconds, CPU seconds and peak resident KB of one run, or None when it fails or
    takes more than LIMIT seconds (120)."""
    err = os.path.join(WORK, "stderr")
    with open(err, "wb") as e:
        start = time.perf_counter()
        p = subprocess.Popen([program, "-sS"] + args, stdout=subprocess.DEVNULL, stderr=e)
        timer = threading.Timer(float(os.environ.get("LIMIT", "120")), p.kill)
        timer.start()
        _, status, usage = os.wait4(p.pid, 0)
        timer.cancel()
        wall = time.perf_counter() - start
    p.returncode = os.waitstatus_to_exitcode(status)
    if p.returncode == -signal.SIGKILL:
        print("  %s took too long" % os.path.basename(program))
        return None
    if p.returncode != 0:
        with open(err) as e:
            print("  %s failed with exit %d: %s" % (os.path.basename(program), p.returncode,
                                                    e.read().strip()[:200]))
        return None
    return wall, usage.ru_utime + usage.ru_stime, usage.ru_maxrss


def has_http3(program):
    out = subprocess.run([program, "-V"], capture_output=True, text=True).stdout
    return " HTTP3" in out


def ms(seconds):
    return "%.0f ms" % (seconds * 1000) if seconds >= 0.01 else "%.1f ms" % (seconds * 1000)


def main():
    securl = os.environ.get("SECURL", os.path.join(ROOT, "build", "securl"))
    curl = os.environ.get("CURL", "curl")
    runs = int(os.environ.get("RUNS", "5"))
    make_files()
    plain, tls = free_port(), free_port()
    http = "http://127.0.0.1:%d" % plain
    https = "https://localhost:%d" % tls
    ca = ["--cacert", CA]
    small = "%s/1k?[1-1000]" % https
    big = os.path.join(WWW, "100m")
    cases = [
        ("1 request, HTTP", [http + "/1k", "-o", "/dev/null"]),
        ("1 request, HTTPS", ca + [https + "/1k", "-o", "/dev/null"]),
        ("100 MB, HTTP/1.1", ca + ["--http1.1", https + "/100m", "-o", "/dev/null"]),
        ("100 MB, HTTP/2", ca + ["--http2", https + "/100m", "-o", "/dev/null"]),
        ("100 MB, HTTP/3", ca + ["--http3-only", https + "/100m", "-o", "/dev/null"]),
        ("100 MB, HTTP with no TLS", [http + "/100m", "-o", "/dev/null"]),
        ("100 MB upload, HTTP/1.1", ca + ["--http1.1", "-T", big, https + "/put/1"]),
        ("100 MB upload, HTTP/2", ca + ["--http2", "-T", big, https + "/put/2"]),
        ("100 MB upload, HTTP/3", ca + ["--http3-only", "-T", big, https + "/put/3"]),
        ("100 MB of text, gzip", ["--compressed", http + "/gzip/text.gz", "-o", "/dev/null"]),
        ("100 MB of text, brotli", ["--compressed", http + "/br/text.br", "-o", "/dev/null"]),
        ("100 MB of text, zstd", ["--compressed", http + "/zstd/text.zst", "-o", "/dev/null"]),
        ("1000 requests, HTTP/1.1", ca + ["--http1.1", small, "--out-null"]),
        ("1000 requests, HTTP/2", ca + ["--http2", small, "--out-null"]),
        ("1000 requests, HTTP/3", ca + ["--http3-only", small, "--out-null"]),
        ("1000 requests, 50 at a time, HTTP with no TLS",
         ["-Z", "--parallel-max", "50", "%s/1k?[1-1000]" % http, "--out-null"]),
        ("1000 requests, 50 at a time, HTTP/1.1",
         ca + ["--http1.1", "-Z", "--parallel-max", "50", small, "--out-null"]),
        ("1000 requests, 50 at a time, HTTP/2",
         ca + ["--http2", "-Z", "--parallel-max", "50", small, "--out-null"]),
    ]
    only = os.environ.get("CASES", "")
    cases = [c for c in cases if only.lower() in c[0].lower()]
    if "--once" in sys.argv[1:]:
        start_nginx(plain, tls)
        try:
            for name, args in cases:
                if not run_once(securl, args):
                    sys.exit("%s failed" % name)
        finally:
            stop_nginx()
        return
    curl_h3 = has_http3(curl)
    print("securl: %s" % subprocess.run([securl, "-V"], capture_output=True,
                                       text=True).stdout.splitlines()[0])
    print("curl:   %s" % subprocess.run([curl, "-V"], capture_output=True,
                                       text=True).stdout.splitlines()[0])
    print("load:   %.2f at the start, %d runs of each case\n" % (os.getloadavg()[0], runs))
    print("| Case | securl | curl | securl / curl | CPU securl | CPU curl "
          "| memory securl | memory curl |")
    print("|---|---|---|---|---|---|---|---|")
    # A bench stopped with SIGTERM stops its nginx too.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    start_nginx(plain, tls)
    try:
        for name, args in cases:
            programs = [securl, curl] if curl_h3 or "HTTP/3" not in name else [securl]
            results = {p: [] for p in programs}
            for p in programs:
                run_once(p, args)
            for _ in range(runs):
                for p in programs:
                    r = run_once(p, args)
                    if r:
                        results[p].append(r)
            cells = []
            for p in (securl, curl):
                rs = results.get(p, [])
                cells.append((statistics.median(r[0] for r in rs),
                              statistics.median(r[1] for r in rs),
                              max(r[2] for r in rs)) if len(rs) == runs else None)
            s, c = cells

            def show(cell, i, unit):
                if cell is None:
                    return "--"
                return ms(cell[i]) if unit == "ms" else "%.0f MB" % (cell[i] / 1024)
            ratio = "%.2f" % (s[0] / c[0]) if s and c else "--"
            print("| %s | %s | %s | %s | %s | %s | %s | %s |" % (
                name, show(s, 0, "ms"), show(c, 0, "ms"), ratio, show(s, 1, "ms"),
                show(c, 1, "ms"), show(s, 2, "MB"), show(c, 2, "MB")), flush=True)
    finally:
        stop_nginx()
    print("\nload: %.2f at the end; binaries: securl %.1f MB, curl %.1f MB" % (
        os.getloadavg()[0], os.path.getsize(securl) / MB,
        os.path.getsize(subprocess.run(["sh", "-c", 'command -v "$0"', curl],
                                       capture_output=True, text=True).stdout.strip()) / MB))


if __name__ == "__main__":
    main()
