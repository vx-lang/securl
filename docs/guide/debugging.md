# Seeing what happens

This page says how to see the headers, the connection and the bytes of a transfer.

## Headers

| Option | Shows |
|---|---|
| `-i`, `--include` | the response head, before the body |
| `-I`, `--head` | the response head only: securl sends `HEAD` |
| `-D FILE`, `--dump-header` | the response head, written to a file, or `-` for standard output |

```sh
securl -s -D - -o /dev/null https://example.com/
```

## `-v`

`-v` (`--verbose`) shows on standard error what curl shows: the lookup, each connect, the TLS
handshake, the request (`>`), the response head (`<`), and notes (`*`). For a local server,
with a few header lines left out:

```
*   Trying 127.0.0.1:8080...
* Established connection to 127.0.0.1 (127.0.0.1 port 8080) from 127.0.0.1 port 58724
> GET / HTTP/1.1
> Host: 127.0.0.1:8080
> Accept: */*
>
* Request completely sent off
< HTTP/1.1 200 OK
< Content-Type: text/plain
< Content-Length: 15
<
{ [15 bytes data]
* Connection #0 to host 127.0.0.1:8080 left intact
```

- `--trace-time` puts the local time before each line, and `--trace-ids` the ids of the
  transfer and the connection, such as `[0-0]`.
- `--trace-config` adds curl's lines of the named parts, such as `tcp`, `ssl`, `http/2`,
  `socks` or `all`. `-vv` and more `v`s add them too. securl has no `MULTI`, `TIMER`, `DNS` or
  `HAPPY-EYEBALLS` lines.

## Every byte

`--trace FILE` writes everything that goes in and out, in hex and text, and `--trace-ascii FILE`
in text only. `-` is standard output. With a trace, `-v` adds nothing.

```sh
securl -s --trace-ascii - -o /dev/null http://example.com/
```

Over HTTPS, the trace has the TLS records (`Send SSL data`), and the request and the response
as they are before encryption, as curl's does.

## As C code

`--libcurl FILE` writes a C program that makes the same transfer with libcurl, as curl does.

```sh
securl -s --libcurl transfer.c -o /dev/null https://example.com/
```

## Progress and errors

securl shows curl's progress meter on standard error when the output goes to a file or a pipe,
and `-#` shows a bar instead. `-s` turns both off, with the error messages; `-S` brings the
messages back. `--no-progress-meter` turns off only the meter. `--stderr FILE` sends all of
standard error to a file.

On a terminal, `-i` prints the names of headers in bold, unless `--no-styled-output`.

## After the transfer

`-w` prints what securl knows after each transfer. `-w '%{json}'` prints all of it as one JSON
object. [Scripting](scripting.md) has the variables.

[Options](../options.md) lists every option.
