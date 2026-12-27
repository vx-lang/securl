# Patches to OpenSSL

The Makefile builds OpenSSL from a copy of `third_party/openssl` with these patches, in the
order of their names. The submodule stays as OpenSSL released it. Each patch is a commit for
OpenSSL, made with `git format-patch`, and goes away when an OpenSSL release has it.

- `0001-quic-path-mtu-discovery.patch`: QUIC finds the largest datagram the path carries (path
  MTU discovery, RFC 8899), up to 1452 bytes. OpenSSL 4.1 sends each datagram at 1200 bytes,
  which made uploads over HTTP/3 slower than curl's
  ([openssl/openssl#33398](https://github.com/openssl/openssl/issues/33398)).

To change a patch: apply it to a clone of OpenSSL at the tag of the submodule, change the
commit, and write the patch again with `git format-patch -1 --stdout HEAD`.
