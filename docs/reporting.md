# Reporting a flaw

Report a security flaw in securl privately, on GitHub: on the
[securl repository](https://github.com/vx-lang/securl), open **Security**, then **Report a
vulnerability**. Please do not open a public issue for it.

Give the command, the output of `securl -V`, what securl did and what it should have done, and,
when you can, a server, a file or an input that shows it.

## What is a security flaw

A way for a server, a proxy, an attacker on the network, or a file that securl reads to make
securl:

- send credentials, tokens or cookies to a place they were not given for;
- take a certificate that it should refuse, or skip a check that an option asks for;
- reuse a connection or a TLS session made with other settings;
- read or write memory that it should not, or run code;
- write a file outside the place that the user named;
- stop with a message (a failed check of Vx), or use memory or time without a bound.

The [threat model](threat-model.md) says what securl defends against, and its known gaps.

## Not securl's

A flaw in OpenSSL goes to the [OpenSSL project](https://openssl-library.org/policies/general/security-policy/),
and one in the Vx compiler or its standard library to [Vx](https://github.com/vx-lang/Vx). If
you are not sure, report it to securl.
