# Redirects and authentication

How securl follows redirects, logs in, and keeps credentials to the hosts that they are for.

## Following redirects

```sh
securl -L https://example.com/old-page
securl -L --max-redirs 5 https://example.com/old-page
```

Without `-L`, securl shows the redirect and stops; `-w '%{redirect_url}'` prints where it
points. `-L` follows up to 50 redirects, and `--max-redirs` sets another limit (`-1` for no
limit). More fail with exit code 47.

## The method after a redirect

- A POST becomes a GET after a 301 or a 302, unless `--post301` or `--post302`.
- After a 303, the next request is a GET, unless it was a POST and `--post303` is given.
- 307 and 308 keep the method and the body.
- With `-L`, the method of `-X` stays on every request. With `--follow`, it goes as a POST does,
  as a browser would.

## Where credentials go

On a redirect to another scheme, host or port, securl drops:

- the user and password of `-u`, and the token of `--oauth2-bearer`;
- the cookies of `-b NAME=VALUE`;
- the `Authorization` and `Cookie` headers of `-H`.

`--location-trusted` sends them to every host, so use it only when you trust each one. The user
and password in a URL (`https://user:pass@host/`) go only to that host, even with it. See
[TLS](../tls.md#redirects) for the other checks.

## User and password

```sh
securl -u alice:secret https://example.com/private
securl --digest -u alice:secret https://example.com/private
securl --anyauth -u alice:secret https://example.com/private
```

`-u` sends Basic authentication by default. `--digest` uses Digest, and `--anyauth` asks the
server first and picks what it offers. `--basic` goes back to Basic. securl has no NTLM,
Negotiate or Kerberos.

With `-u alice`, securl asks for the password on the terminal, with the echo off, as curl does.
With no terminal, it reads one line of standard input. `-u alice:` sends an empty password.

## Tokens and signatures

```sh
securl --oauth2-bearer "mF_9.B5f-4.1JqM" https://example.com/api
securl --aws-sigv4 "aws:amz:us-east-1:s3" -u "$KEY_ID:$SECRET" https://example.com/bucket/file
```

`--oauth2-bearer` sends `Authorization: Bearer TOKEN`. `--aws-sigv4` signs the request as AWS
Signature Version 4 does, with the key of `-u`.

## `.netrc`

```sh
securl -n https://example.com/private
securl --netrc-file ~/work.netrc https://example.com/private
securl --netrc-optional -u bob:pw https://example.com/private
```

```
machine example.com
login alice
password secret
```

`-n` reads the file of `$NETRC`, or else `~/.netrc`, and takes the entry of the host. It fails
with exit code 26 when there is no file; `--netrc-optional` goes on without one.
`--netrc-file` names another file, which must exist. `-u` wins over the file. securl looks the
entry up again for each host of a redirect, and sends it only to that host.

## No credentials in URLs

```sh
securl --disallow-username-in-url https://alice:secret@example.com/
```

This fails with exit code 67, for scripts that must not take a password from a URL.

[Options](../options.md) lists every option.
