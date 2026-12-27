# Releasing

How a release of securl is made. Take the steps in order. A step that finds a bug stops the
release until the fix is in.

## Version numbers

From 1.0.0, a version is MAJOR.MINOR.PATCH:

- **PATCH** (1.0.1): fixes only.
- **MINOR** (1.1.0): new options or features. A script that worked goes on working.
- **MAJOR** (2.0.0): a change that a script could notice, such as an option removed, an exit
  code changed, or other output from `-w`, `-o` or `-D`.

A change that makes securl do what curl does is a fix, not a break. The text of `-v`, `-h` and
of error messages follows curl, and may change in any release.

## 1. Bring in what changed outside

Each of these comes from somewhere else and goes out of date.

- **curl's advisories.** Download `https://curl.se/docs/vuln.json` and run
  `tools/advisories.py vuln.json`. It names each advisory that the table lacks. Add a row for
  each, with evidence: a curl test, a check of the local suites, or a run next to curl. Then
  read the rows that say "not in securl". When securl has gained that feature since, check
  the advisory again. Copy the new counts into `docs/advisories.md`, and change the totals
  where the README and the other pages give them.
- **The Public Suffix List.** Take `public_suffix_list.dat` at the newest commit of
  [publicsuffix/list](https://github.com/publicsuffix/list) and run
  `tools/gen-psl.py public_suffix_list.dat COMMIT DATE > src/securl/psl_list.vx`.
- **OpenSSL.** When the 4.1 series has a newer patch release, check it out in
  `third_party/openssl`, run `make openssl`, and read its notes for anything that a client
  can reach. `make openssl` applies the patches of `third_party/openssl-patches`: remove a
  patch that the release has, and port one that no longer applies.
- **Vx.** Keep the pinned commit unless a newer one fixes a bug that securl hits, or a Vx
  release has everything that securl needs. A new pin means a new profile (`make profile`)
  and `make bench`.

curl's own commit (`CURL_COMMIT` in CI) is not moved for a release. Moving it is work of its
own.

## 2. Set the version

Set it in `securl_version()` in `src/securl/http.vx`. In `CHANGELOG.md`, rename
`## Unreleased` to `## X.Y.Z (YYYY-MM-DD)`, with a few lines on top that say what the release
is about. `make docs` puts both into the man page; commit what it changes, as CI checks it.

## 3. Check

Build as for the release, with the profile (`make`). When the build warns that functions
changed after the profile was made, make a new one with `make profile NGINX=...` and build
again. `make test` needs curl's sources at `CURL_COMMIT`, as [Testing](testing.md) says.

```sh
make audit unit test test-supported test-tls test-h2 test-h3
make fuzz FUZZ_TIME=120
```

Each suite must pass in full. Write the counts into the Status table of `README.md`, and the
fuzz inputs into `docs/testing.md`. Run `make bench` when the release changes speed, and
update its table in `docs/testing.md`.

## 4. Release

1. Commit as "securl X.Y.Z", push to `main`, and wait until CI passes on that commit: build,
   checks and Pages.
2. Tag it and push the tag:

   ```sh
   git tag -a vX.Y.Z -m "securl X.Y.Z" COMMIT
   git push origin vX.Y.Z
   ```

3. Write the notes: a line on what the release is about, then short points on security,
   features, fixes, tests, how to build, and what is not done. Links go to the tag
   (`blob/vX.Y.Z/...`), not to `main`. Then
   `gh release create vX.Y.Z --title "securl X.Y.Z" --notes-file notes.md`.
4. Add the macOS package that CI made for that commit, from the run of `macos.yml`:
   `gh run download RUN -n securl-macos-arm64`, then
   `gh release upload vX.Y.Z securl-macos-arm64.tar.gz`. Linux gets no binary: vxc builds for
   the CPU that it runs on.
5. The next change to `CHANGELOG.md` starts a new `## Unreleased` section above the release.
