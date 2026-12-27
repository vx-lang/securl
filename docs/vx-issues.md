# Vx issues found while writing securl

Fixed in Vx:

- [#3998](https://github.com/vx-lang/Vx/issues/3998): the check of an `else if` chain doubled with each link.
- [#3999](https://github.com/vx-lang/Vx/issues/3999), [#4092](https://github.com/vx-lang/Vx/issues/4092): the audit and `--no-trusted-code` counted the wrong code.
- [#4000](https://github.com/vx-lang/Vx/issues/4000): standard output lost its last line at the end of the program.
- [#4001](https://github.com/vx-lang/Vx/issues/4001): the flat code generator declined `?` on some results.
- [#4002](https://github.com/vx-lang/Vx/issues/4002), [#4003](https://github.com/vx-lang/Vx/issues/4003), [#4004](https://github.com/vx-lang/Vx/issues/4004), [#4010](https://github.com/vx-lang/Vx/issues/4010): checks that refused correct code, and no `as_mut` for an `Option`.
- [#4005](https://github.com/vx-lang/Vx/issues/4005): no safe way to the terminal, the command line or the environment.
- [#4118](https://github.com/vx-lang/Vx/issues/4118), [#4142](https://github.com/vx-lang/Vx/issues/4142): a value moved out and freed twice.
- [#4120](https://github.com/vx-lang/Vx/issues/4120), [#4131](https://github.com/vx-lang/Vx/issues/4131), [#4181](https://github.com/vx-lang/Vx/issues/4181): `std::net` had no name lookup, no Unix-domain socket, and no `TcpStream::fd`.
- [#4132](https://github.com/vx-lang/Vx/issues/4132): `std::fs` could not remove a file or tell its kind.
- [#4172](https://github.com/vx-lang/Vx/issues/4172): code generation panicked on `match f()?`.
- [#4244](https://github.com/vx-lang/Vx/issues/4244): `std::fs` could not read or set the time of a file, or make a folder.
- [#4252](https://github.com/vx-lang/Vx/issues/4252): `std::net` had no local address of a connection and no bind before a connect.
- [PR #3613](https://github.com/vx-lang/Vx/pull/3613): `std::fs` had no create that fails when the file is there, for `--no-clobber`.
- [#4284](https://github.com/vx-lang/Vx/issues/4284): a name seen only through another import clashed with a module's own, so `core::ptr::find_byte` clashed with securl's `find_byte`.
- [#4423](https://github.com/vx-lang/Vx/issues/4423): `std::net` gave no local address of a connect that failed, for curl's `-v` line `connect to A port P from B port Q failed`.
- [#4450](https://github.com/vx-lang/Vx/issues/4450): `std::net` could not bind a socket to a network device before the connect, for `--interface`.
- [#4470](https://github.com/vx-lang/Vx/issues/4470): a value freed twice when a loop moved a field of it in one turn and all of it in another.
- [#4489](https://github.com/vx-lang/Vx/issues/4489): a call to a closure that captures a variable got a false error for a reference to a variable of an inner block.
- [#4998](https://github.com/vx-lang/Vx/issues/4998): a program could not choose the shared task runtime.
- [#5004](https://github.com/vx-lang/Vx/issues/5004): a wake made a system call even with no thread waiting.
- [#5010](https://github.com/vx-lang/Vx/issues/5010): each drop got stack slots of its own, so `one_hop` took 30 KB of stack.
- [#5014](https://github.com/vx-lang/Vx/issues/5014): `Vec::push` was no longer inlined, so zstd decoded 7% slower.
- [#4777](https://github.com/vx-lang/Vx/issues/4777): each unlock of a `std::sync::Mutex` woke every waiting thread, so `-Z` spent most of its time on the locks that its transfers share.
- [#5079](https://github.com/vx-lang/Vx/issues/5079): on the shared runtime, each file call of a task went to a helper thread, so a download to a file took 4 times as long.
- [#4826](https://github.com/vx-lang/Vx/issues/4826): `lib/libvx_solver.so` of a Linux toolchain named the `libvx_std_core.so` of the build folder by its full path, so vxc on another machine failed with E8006.
- [#5101](https://github.com/vx-lang/Vx/issues/5101): the shared runtime had one queue of tasks, so a task that waited went on on another worker 3 times in 4, and `-Z` took 9 to 28% more CPU.
- [#4429](https://github.com/vx-lang/Vx/issues/4429): vxc had no profile-guided optimization. `make` now builds with `pgo/securl.profdata`.
- [#3842](https://github.com/vx-lang/Vx/issues/3842): a `panic` was about 9 calls in its caller, so LLVM did not inline small functions of `std` such as `vec_bytes`. Since #5019, `-Z` takes 6 to 7% less CPU without the profile, and as much as before with it: the profile had them inlined already.
- [#5508](https://github.com/vx-lang/Vx/issues/5508): on RISC-V, vxc did not sign-extend the 32-bit arguments of a C function, so HTTP/3 through a proxy crashed.
- [#5509](https://github.com/vx-lang/Vx/issues/5509): the runtime of Vx did not build for RISC-V with the LTO of its release profile.
- [#5569](https://github.com/vx-lang/Vx/issues/5569): vxc panicked on `base64()` of `src/securl/encode.vx`, where a branch changes a place twice.
- [#5587](https://github.com/vx-lang/Vx/issues/5587): Vx built `lib/libvx_solver.so` for all of the instructions of the CPU that built it, so CI kept a Vx for each model of CPU.

Open:

- [#532](https://github.com/vx-lang/Vx/issues/532): string literals have no type of their own, so `tools/check-no-pointers.sh` keeps raw pointers out of the safe code.
- [#4119](https://github.com/vx-lang/Vx/issues/4119): a command-line word must be UTF-8.
- [#4345](https://github.com/vx-lang/Vx/issues/4345), fixed in Vx 1f204a5: a channel end moved into a task in a loop could be the end of a later pass.
- [#4633](https://github.com/vx-lang/Vx/issues/4633): the heap block of a task is too small for a struct with padding, so the tasks of `-Z` take only references: each worker makes its own mailbox, the task of the shared connections takes its receiver from a `Mutex`, and `make task-blocks` checks each block.
- [#4634](https://github.com/vx-lang/Vx/issues/4634): `std::net` sets no socket option before the connect, so `--ip-tos` and `--vlan-priority` come after it, and there is no `--tcp-fastopen` or `--mptcp`.
- [#4814](https://github.com/vx-lang/Vx/issues/4814), fixed in Vx e9839e6: vxc does not free the value of `&f()?`, an argument that unwraps a `Result`, inside an `if`, and can drop it before the call reads it. So `tools/check-vx-leaks.sh` refuses the form. Vx v0.0.8 waits for its fix.
- [#5486](https://github.com/vx-lang/Vx/issues/5486): in `f()?.g()`, vxc can drop the value of `f()?` before `g` reads it, so `tools/check-vx-leaks.sh` refuses a method or a field of `f()?`.
- [#4827](https://github.com/vx-lang/Vx/issues/4827): on vxc's AST path, which a large program falls back to, a `match` binding named like an earlier `let mut` fails the MLIR check, so `run_jobs` of `src/cli/tool.vx` reads the last idle worker without a `match`.
- [#4913](https://github.com/vx-lang/Vx/issues/4913): flat codegen inlines less, and the decoders run 2 to 15% slower on it. securl builds on the AST path only because flat codegen declines `read_seq_table` in `src/securl/zstd.vx`, so the build log must still say "using the AST path".
- [#4914](https://github.com/vx-lang/Vx/issues/4914): each wait of a `std::net::TcpStream` goes through the vx-io thread, two switches of thread, so a read polls the socket itself first. A connect to localhost still takes 0.35 ms, where curl takes 0.08.
- [#4954](https://github.com/vx-lang/Vx/issues/4954): a wake wakes every thread of its wait bucket, and channels that tasks make in their own threads share one bucket, so `run_jobs` of `src/cli/tool.vx` makes the mailboxes of all the workers.
- [#5056](https://github.com/vx-lang/Vx/issues/5056): a thread of the threads runtime whose task ended spins for up to 1 ms. Since #5057 it spins only when a CPU is free, but it still spins at the end of a run.
- [#5087](https://github.com/vx-lang/Vx/issues/5087), fixed in Vx 6e68af6: a socket closed while another thread polls it stays open until the poll returns, so after a time limit or `--fail-early` with `-Z`, the server may not see securl close it. Vx v0.0.8 waits for its fix.
- [#5151](https://github.com/vx-lang/Vx/issues/5151): what vxc inlines under `--profile-use`. Since #5019 the profile makes zstd's loop of sequences faster, but `codes_fast` of gzip takes 3% longer with it (215 ms in the place of 208), with no single hot spot.
- [#5574](https://github.com/vx-lang/Vx/issues/5574): only `std::net` can make a `ConnectFailure`, so `src/securl/conn.vx` has its own `ConnectFailed` for a connect that fails before its socket.
- [#5201](https://github.com/vx-lang/Vx/issues/5201): since #5019, LLVM packs two lanes of XXH64, the checksum of zstd, into one vector multiply (`vpmullq`, 15 cycles where `imul` takes 3), so zstd takes 9% longer (128 ms in the place of 118 without the profile). Since 7e30199, a check after each lane keeps each lane in a block of its own, which stops it: the checksum of 100 MB takes 8 ms in the place of 14.
- `Vec` has no safe copy of a range, so `src/sys/copy.vx` copies with `extend_from_raw`.
- vxc compiles for all of the instructions of the machine, such as AVX-512, which valgrind cannot run, unless a `--host` file names an older `isa:`, such as `x86-64-v3`.
- The level of a field opens it to its file, its package or all, not to one other file, so `tools/check-secrets.sh` keeps password reads in `auth.vx`.
- `std::io` cannot tell whether standard output is a terminal, so `src/sys/console.vx` calls `isatty` of the C library.
- Vx has no constant for the CPU that a program is built for, so `src/sys/console.vx` asks `uname` for the name that `-V` shows.
- A raw pointer casts only to the same type or from a number, so `src/sys/tls.vx` keeps the address of its TLS trace as a number, from OpenSSL's allocator.
