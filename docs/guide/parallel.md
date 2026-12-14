# Many transfers at once

This page says how securl runs many transfers at the same time with `-Z`.

## `-Z`

Without `-Z`, securl runs the URLs of the command line one after another. With `-Z`
(`--parallel`), it runs up to 50 of them at once. `--parallel-max` changes the 50, up to 65535,
and `--parallel-max-host` sets how many may go to one host and port at once.

```sh
securl -Z -O https://example.com/a.tar.gz -O https://example.com/b.tar.gz
securl -Z --parallel-max 10 -o 'page_#1.html' 'https://example.com/page?n=[1-100]'
```

A glob such as `[1-100]` or `{a,b,c}` makes one transfer of each URL, and `#1` in `-o` takes the
part of the URL that the first glob matched.

## Sharing

The transfers of a run share the cookies, HSTS, the TLS sessions and the idle connections. Over
HTTP/2 they share connections too, as curl does: each transfer gets a stream of its own on a
connection to its host. A transfer waits for the connection that another one is opening, unless
`--parallel-immediate`, which opens a connection for each transfer that finds none ready.

A proxy, HTTP/3, an upload of a file with `-T`, `--limit-rate`, `--speed-limit` and a trace keep
a transfer on a connection of its own.

## One after another after all

These make the transfers of `-Z` run one after another: `--libcurl`, `--rate`, an upload from
standard input (`-T -`), a trace to a file, `--doh-url`, and `--parallel-max 1`.

## Output and exit code

securl draws one progress meter for all the transfers on standard error, unless `-s` or
`--no-progress-meter`. The exit code is that of the last transfer that failed, or 0. With
`--fail-early`, the first transfer that fails stops the others, and its exit code is the run's.

## Threads

The transfers run as tasks on 4 threads of Vx's shared runtime. For 1000 small requests, 50 at
a time, securl takes half to 0.6 of curl's time, for 1.6 to 1.7 times its CPU
([Testing and benchmarks](../testing.md)).
`VX_TASK_WORKERS=1` runs them on one thread, with about curl's CPU and time.

```sh
VX_TASK_WORKERS=1 securl -Z 'https://example.com/page?n=[1-100]' -o /dev/null
```

[Options](../options.md) lists every option.
