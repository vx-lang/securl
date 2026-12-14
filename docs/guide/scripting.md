# Scripts

How to use securl from a script: config files, several requests in one run, variables, what it
prints when a transfer ends, and its exit codes.

## Config files: `-K`

```sh
securl -K api.conf
```

```
# Options for the API, one on each line.
header = "Accept: application/json"
user-agent = "my-script/1.0"
silent
url = "https://example.com/api/status"
```

A line holds one option, with or without its dashes, and its value after a space, `=` or `:`.
A value with spaces goes in quotes. `#` starts a comment. `-K -` reads standard input.

Before the command line, securl reads the config file of the user, as curl does: the first of
`$CURL_HOME/.curlrc`, `$XDG_CONFIG_HOME/curlrc`, `~/.curlrc` and `~/.config/curlrc` that
exists. `-v` says which one. A script that must not depend on it gives `-q` as its first
option.

## Several requests: `--next`

```sh
securl -d user=alice https://example.com/login --next https://example.com/account
```

`--next` starts a new set of options for the URLs after it. All the requests of the run share
its connections, its HSTS list, and its cookie engine when one is on.

## Variables

```sh
securl --variable %TOKEN --expand-header "Authorization: Bearer {{TOKEN}}" https://example.com/api
securl --variable host=example.com --expand-url "https://{{host}}/"
securl --variable "q=a b&c" --expand-url "https://example.com/search?q={{q:url}}"
securl --variable token@token.txt --expand-header "X-Token: {{token:trim}}" https://example.com/
```

`--variable` sets a variable: `NAME=TEXT`, `NAME@FILE` (the file's text), or `%NAME` (from the
environment; it fails with exit code 2 when it is not set, unless `%NAME=default`).
`--expand-` before any option puts the variables in its value, as `{{NAME}}`. The functions
`trim`, `url`, `json`, `b64` and `64dec` change the value: `{{NAME:url}}` encodes it for a URL.

## What to print at the end: `-w`

```sh
securl -s -o /dev/null -w "%{http_code} in %{time_total}s\n" https://example.com/
securl -s -o /dev/null -w "%header{content-type}\n" https://example.com/
securl -s -o /dev/null -w "%{json}" https://example.com/
```

`-w` prints a text after each transfer, with curl's variables:

| Variable | Is |
|---|---|
| `%{http_code}` | the status of the last response, such as `200` |
| `%{url_effective}` | the last URL, after redirects |
| `%{redirect_url}` | where a redirect points, without `-L` |
| `%{size_download}` | the bytes of the body |
| `%{time_total}`, `%{time_connect}`, `%{time_starttransfer}` | times, in seconds |
| `%{remote_ip}` | the address of the server |
| `%{http_version}` | the HTTP version, such as `2` |
| `%{exitcode}`, `%{errormsg}` | the exit code and message of the transfer |
| `%header{NAME}` | a header of the response |
| `%{json}`, `%{header_json}` | all the variables, or all the headers, as JSON |

`%{onerror}` prints the rest only when the transfer failed, and `%{stderr}` sends the rest to
standard error. `-w @file` reads the text from a file, and `-w @-` from standard input. securl
has no `%{certs}` or `%{num_certs}`.

## Failing on HTTP errors

```sh
securl -fsS https://example.com/api/status
securl --fail-with-body https://example.com/api/status
```

By default, a 404 or a 500 is a transfer that worked: securl prints the body and exits with 0.
`-f` fails with exit code 22 on a status of 400 or more, and prints no body.
`--fail-with-body` fails the same way, but prints the body.

With several URLs, securl runs them all, and exits with the code of the last one.
`--fail-early` stops at the first one that fails.

## Quiet output

`-s` turns off the progress meter and the error messages. `-S` turns the error messages back
on, so `-sS` prints only the errors. `-fsS` is the usual choice for scripts.

## Exit codes

securl exits with curl's codes. The common ones:

| Code | Means |
|---|---|
| 0 | it worked |
| 2 | a wrong option or command line |
| 3 | the URL is malformed |
| 6 | the host name did not resolve |
| 7 | the connection failed |
| 18 | the body ended early |
| 22 | an HTTP error, with `-f` |
| 23 | a file could not be written |
| 26 | a file could not be read |
| 28 | a time limit ran out |
| 35 | the TLS handshake failed |
| 47 | too many redirects |
| 60 | the server's certificate did not check out |
| 63 | the body was larger than `--max-filesize` |
| 67 | the login was refused |

[Options](../options.md) lists every option.
