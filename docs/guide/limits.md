# Timeouts, retries and limits

This page says how long securl waits, when it tries again, and how to limit speed and size.

## Time limits

| Option | Limit | Exit code |
|---|---|---|
| `-m SECONDS`, `--max-time` | the whole transfer, redirects too | 28 |
| `--connect-timeout SECONDS` | each connect, with its TLS handshake: 300 seconds by default | 28 |
| `-Y BYTES -y SECONDS` | slower than `-Y` bytes a second for `-y` seconds (30 by default) | 28 |
| `--expect100-timeout SECONDS` | the wait for `100 Continue`: 1 second by default | none |

Seconds may have decimals, such as `-m 2.5`.

```sh
securl -m 10 --connect-timeout 3 https://example.com/
```

A request body larger than 1 MiB goes with `Expect: 100-continue`, as in curl. securl waits for
`--expect100-timeout`, and then sends the body anyway.

## Retries

`--retry N` tries a transfer again, up to N times, when it fails in a way that may pass:

- a time limit, or a name that did not resolve;
- an HTTP status of 408, 429, 500, 502, 503, 504, 522 or 524;
- a refused connection, with `--retry-connrefused`;
- any error, with `--retry-all-errors`.

securl waits 1 second before the first retry, and twice as long before each next one, up to 10
minutes. `--retry-delay` sets a fixed wait, and a `Retry-After` header from the server wins over
both. `--retry-max-time` stops the retries after that many seconds in all.

```sh
securl --retry 5 --retry-max-time 60 -o file.tar.gz https://example.com/file.tar.gz
```

Each retry says so on standard error, unless `-s`:

```
Warning: Problem : connection refused. Retrying in 1 second. 1 retry left.
```

## Speed

`--limit-rate` caps the speed of a transfer, in bytes a second, with `K`, `M` or `G` for KiB,
MiB or GiB. `--rate` caps how many transfers start, such as `2/s` or `10/m`, and makes `-Z`
run them one after another.

```sh
securl --limit-rate 512K -O https://example.com/big.iso
securl --rate 2/s 'https://example.com/page?n=[1-20]' -o 'page_#1.html'
```

## Size

`--max-filesize BYTES` fails a transfer whose body is larger, with exit code 63. A
`Content-Length` that is too large fails at once; else securl stops at the limit. With
`--compressed`, it counts the decoded bytes too.

## What a server may send

securl also limits what a server can make it hold, with or without these options: the size of
header lines, the number of headers, cookies, redirects, layers of compression, and the
windows of the decoders. [Threat model](../threat-model.md) lists them.

[Options](../options.md) lists every option.
