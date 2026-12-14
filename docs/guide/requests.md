# Requests and uploads

How to shape a request: its method, headers, body, form, query and upload.

## Method and headers

```sh
securl -X DELETE https://example.com/items/7
securl -H "X-Token: abc" -H "Accept:" -H "X-Empty;" https://example.com/
securl -A "my-tool/1.0" -e https://example.org/ https://example.com/
```

- `-X` sets the method. It changes only the word of the request, not what securl does with it.
- `-H "Name: value"` adds a header, or replaces one that securl sends, such as `User-Agent`.
- `-H "Name:"` removes a header that securl would send. `-H "Name;"` sends one with no value.
- `-A` sets `User-Agent`, and `-e` sets `Referer`.

## Data: `-d`

```sh
securl -d name=alice -d "note=hi there" https://example.com/form
securl -d @form.txt https://example.com/form
securl --data-binary @photo.jpg https://example.com/upload
securl --data-urlencode "q=a b&c" https://example.com/search
```

`-d` sends a POST with `Content-Type: application/x-www-form-urlencoded`, and several `-d` join
with `&`. Each kind treats its value a little differently:

| Option | `@file` | Newlines of a file | Encodes |
|---|---|---|---|
| `-d`, `--data-ascii` | reads the file | removed | nothing |
| `--data-binary` | reads the file | kept | nothing |
| `--data-raw` | sends `@` as it is | | nothing |
| `--data-urlencode` | reads the file | kept | the value: `q=a+b%26c` |

`--data-urlencode` encodes what comes after the first `=`, so `q=a b&c` goes as `q=a+b%26c`.
`@-` reads standard input.

## JSON

```sh
securl --json '{"name":"alice"}' https://example.com/api/users
```

`--json` sends a POST with `Content-Type: application/json` and `Accept: application/json`.
`--json @file` reads the file.

## Forms: `-F`

```sh
securl -F name=alice -F "photo=@photo.jpg;type=image/jpeg" https://example.com/profile
securl --form-string "note=@not-a-file" https://example.com/profile
```

`-F` sends `multipart/form-data`, as a browser's form does. `@file` sends a file, `<file` its
text as a field, and `;type=` and `;filename=` set the part's type and name. `--form-string`
takes the value as it is, with no `@` or `<`.

## Query strings

```sh
securl -G -d q=securl -d page=2 https://example.com/search
securl --url-query "q=a b" --url-query lang=en https://example.com/search
```

`-G` puts the data of `-d` in the URL, and sends a GET: `/search?q=securl&page=2`.
`--url-query` adds to the query of the URL, encoded as `--data-urlencode` does, also for a POST.

## Uploads: `-T`

```sh
securl -T notes.txt https://example.com/files/
securl -T notes.txt https://example.com/files/saved.txt
cat log.txt | securl -T - https://example.com/files/log.txt
securl -T "{a,b}.txt" https://example.com/files/
```

`-T` sends a PUT with the file. A URL that ends in `/` gets the file's name. `-T -` reads
standard input and sends it in chunks, since its size is not known. securl reads the file as it
sends it, so a large one takes little memory. `-X POST` turns the PUT into a POST.

## Large bodies: `Expect: 100-continue`

Over HTTP/1.1, a POST or PUT whose body is larger than 1 MB, or of unknown size, first asks
the server with `Expect: 100-continue`. securl waits up to a second for the answer, then sends
the body anyway. `--expect100-timeout 3` waits 3 seconds, and `-H "Expect:"` does not ask.

## The target of the request

```sh
securl --request-target "*" -X OPTIONS https://example.com/
securl --path-as-is "https://example.com/a/../b"
```

`--request-target` sends another target than the path of the URL. securl removes `/../` and
`/./` from a path, as curl does, unless `--path-as-is`.

## Compressed responses

```sh
securl --compressed https://example.com/
```

`--compressed` asks for `deflate, gzip, br, zstd`, and decodes the body. All four decoders are
written in Vx. Without it, securl shows the body as the server sent it.

[Options](../options.md) lists every option.
