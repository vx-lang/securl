# Getting started

[Install](install.md) says how to build securl and install it. It builds from source, on Linux
on x86-64 or for ARM64.

## Use

securl takes curl's options, so curl's commands work as they are:

```sh
securl https://example.com/
securl -L -o page.html https://example.com/
securl -I --http3-only https://example.com/
securl -Z -O 'https://example.com/files/[1-20].txt'
securl -u alice:secret --digest -d @form.txt https://example.com/api
```

Before `make install`, the program is `build/securl`.

An option that securl does not have stops it with curl's message and exit code 2, so a script
that needs one fails at once rather than doing something else. [Options](options.md) lists the
options that securl has, and the [guide](guide/downloads.md) shows them at work.
