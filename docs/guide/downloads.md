# Downloads and files

How securl saves what it downloads: file names, folders, resumes, limits and globs. Without
an option, the body goes to standard output.

## Naming the file

```sh
securl -o page.html https://example.com/          # a name of your own
securl -O https://example.com/files/report.pdf    # the last part of the URL: report.pdf
securl --remote-name-all https://example.com/a.txt https://example.com/b.txt
```

`-O` takes the name from the URL. A URL that ends in `/` gives the name `curl_response`, as in
curl. `--remote-name-all` acts as `-O` for every URL.

## The name that the server gives

```sh
securl -OJ https://example.com/download?id=7
```

With `-J`, `-O` takes the file name from the server's `Content-Disposition` header. securl keeps
only the last part of that name, so `../evil.txt` and `/tmp/x` become `evil.txt` and `x` in the
current folder. `-J` does not write over a file that is there: the transfer fails with exit
code 23.

## Folders

```sh
securl --output-dir downloads --create-dirs -O https://example.com/files/report.pdf
securl --create-dirs -o 2026/12/report.pdf https://example.com/files/report.pdf
```

`--output-dir` puts the files of `-o` and `-O` in a folder. `--create-dirs` makes the folders
that are missing.

## Files that are there

- By default, securl writes over a file that is there (`--clobber`).
- `--no-clobber` adds a number to the name instead: `report-1.pdf`, then `report-2.pdf`.
- `--skip-existing` skips the transfer when the file is there, and leaves it as it is.
- `--remove-on-error` removes the file when the transfer fails, so no half file stays.

## The time of the file

```sh
securl -R -O https://example.com/files/report.pdf
```

`-R` gives the file the time of the server's `Last-Modified` header.

## Resuming

```sh
securl -C - -o big.iso https://example.com/big.iso
securl -C 1000 -o rest.bin https://example.com/big.iso
```

`-C -` looks at the size of the file and asks the server for the rest. `-C 1000` skips the
first 1000 bytes. A server that does not send that range fails the transfer with exit code 33,
as in curl.

## Limits

```sh
securl --max-filesize 10M -O https://example.com/big.iso
securl --out-null https://example.com/big.iso
```

`--max-filesize` fails with exit code 63 when the body is larger, before it writes anything when
the server gives the size. `--out-null` throws the body away, for a test of speed.

## Globs

```sh
securl -o "page_#1.html" "https://example.com/{home,about}.html"
securl -o "img#1.png" "https://example.com/img[1-20].png"
securl -g "https://example.com/search?q={x}"
```

`{a,b}` and `[1-20]` make one transfer for each value, and `#1` in `-o` is the value of the
first glob. `[1-20:5]` steps by 5, and `[a-z]` takes letters. `-g` turns globs off, for URLs
with `{}` or `[]` in them. `-Z` runs the transfers at once ([Parallel transfers](parallel.md)).

[Options](../options.md) lists every option.
