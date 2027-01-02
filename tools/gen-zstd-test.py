#!/usr/bin/env python3
"""Write tests/unit/zstd_decode.vx: zstd frames made by libzstd, through Python 3.14's
compression.zstd, with the length and the FNV-1a hash of what each decodes to, and frames that
must fail. The test feeds each frame whole, a byte at a time, and in pieces of 7 bytes, with and
without a helper task.

    python3 tools/gen-zstd-test.py > tests/unit/zstd_decode.vx
"""
import random
import struct
from compression import zstd

random.seed(4120)
WORDS = [b"the", b"quick", b"brown", b"fox", b"jumps", b"over", b"lazy", b"dog", b"zstd", b"\n",
         b"HTTP/1.1", b"200", b"OK", b"Content-Encoding"]


def text(n):
    out = bytearray()
    while len(out) < n:
        out += random.choice(WORDS) + b" "
    return bytes(out[:n])


def frame(data, level, checksum=True, window_log=0):
    options = {zstd.CompressionParameter.compression_level: level,
               zstd.CompressionParameter.checksum_flag: int(checksum)}
    if window_log:
        options[zstd.CompressionParameter.window_log] = window_log
    return zstd.compress(data, options=options)


def streamed(data):
    # No content size in the header: the frame of a compressor that did not know it.
    c = zstd.ZstdCompressor(level=3)
    return c.compress(data) + c.flush()


def fnv(data):
    h = 14695981039346656037
    for b in data:
        h = ((h ^ b) * 1099511628211) % (1 << 64)
    return h


def with_dict_id(f):
    """The frame `f` with a 1-byte dictionary ID of 7 in its header."""
    desc = f[4]
    assert desc & 3 == 0
    at = 5 if desc & 0x20 else 6
    return f[:4] + bytes([desc | 1]) + f[5:at] + b"\x07" + f[at:]


T = text(3000)
R = random.randbytes(1500)
# Nine times its window of 1 KB, so that the history goes round its ring, and matches reach back
# past where it starts again; with a raw block.
W = text(6000) + random.randbytes(1200) + text(2000)
SKIP = struct.pack("<II", 0x184D2A53, 3) + b"abc"
GOOD = [
    ("one byte", b"a", frame(b"a", 3)),
    ("text, level 1", T, frame(T, 1)),
    ("text, level 19", T, frame(T, 19)),
    ("text, a fast level", T, frame(T, -5)),
    ("text, no checksum", T, frame(T, 9, checksum=False)),
    ("text, no content size", T, streamed(T)),
    ("zeros", bytes(2000), frame(bytes(2000), 3)),
    ("random bytes", R, frame(R, 3)),
    ("two frames and a skippable frame", T[:100] + T[100:900],
     frame(T[:100], 3) + SKIP + frame(T[100:900], 19)),
    ("an empty frame", b"", frame(b"", 3)),
    ("text and random bytes, a window of 1 KB", W, frame(W, 19, window_log=10)),
]
TEXT_FRAME = frame(T, 19)
BAD = [
    ("a bad checksum", TEXT_FRAME[:-1] + bytes([TEXT_FRAME[-1] ^ 1])),
    ("an unknown magic number", b"\x28\xb5\x2f\xfe" + TEXT_FRAME[4:]),
    ("a frame after junk", TEXT_FRAME + b"junk"),
    ("a frame that names a dictionary", with_dict_id(frame(b"hello", 3))),
    ("a flipped byte in a block", TEXT_FRAME[:40] + bytes([TEXT_FRAME[40] ^ 0x55]) + TEXT_FRAME[41:]),
]
CUT = [
    ("a frame cut in its block", TEXT_FRAME[:len(TEXT_FRAME) // 2]),
    ("a frame without its checksum", TEXT_FRAME[:-4]),
]

print('''// Checks securl::zstd against frames that libzstd made, fed whole, a byte at a time, and in
// pieces of 7 bytes, with and without a helper task. Made by tools/gen-zstd-test.py.
import core::num;
import core::option;
import core::result;
import std::sync::channel;
import std::sync::mutex;
import std::vec;
import sys::text;
import securl::bytes;
import securl::zstd;

fn hex_value(c : u8) -> i32 {
  if c >= 97u8 {
    return (c as i32) - 87;
  }
  return (c as i32) - 48;
}

/// The bytes of the hex text `s`.
fn unhex(s : *const i8) -> Vec<u8> {
  let t = lit(s);
  let mut out = Vec<u8>::new();
  let mut i = 0;
  while i + 1 < t.len() {
    out.push((hex_value(t.get(i)) * 16 + hex_value(t.get(i + 1))) as u8);
    i = i + 2;
  }
  return out;
}

fn fnv(data : &Vec<u8>) -> u64 {
  let mut h : u64 = 14695981039346656037u64;
  for b in data.iter() {
    h = (h ^ (*b as u64)) * 1099511628211u64;
  }
  return h;
}

// What a decoding gave: 0 for a body that ended after a frame, 1 for an error, 2 for a body that
// ended inside a frame.
struct Decoded {
  status : i32,
  out : Vec<u8>,
}

/// Decode `data` in pieces of `piece` bytes, with a helper task (`zstd_helper`) when `helped`.
fn decode(data : &Vec<u8>, piece : i32, helped : bool) -> Decoded {
  let mut z = new_zstd();
  let mut d = Decoded {
    status : 0,
    out : Vec<u8>::new()
  };
  if helped {
    let (to, jobs) = channel<ZJob>(ZSTD_JOBS);
    let (done, back) = channel<ZJob>(ZSTD_JOBS);
    let given = Mutex<Option<Receiver<ZJob>>>::new(Option<Receiver<ZJob>>::Some(jobs));
    tasks {
      spawn {
        zstd_helper(&given, done)
      };
      z.attach(to, back);
      d = feed_all(&mut z, data, piece);
      // The output that the helper still has.
      match z.detach() {
        Result<Vec<u8>, i32>::Ok(bytes) => {
          append(&mut d.out, &bytes);
        },
        Result<Vec<u8>, i32>::Err(_e) => {
          d.status = 1;
        }
      }
    };
  } else {
    d = feed_all(&mut z, data, piece);
  }
  if d.status == 0 && !z.complete() {
    d.status = 2;
  }
  return d;
}

/// Feed `data` to `z` in pieces of `piece` bytes, and a piece of no bytes while `has_more` says
/// that more output waits. With a helper, the output of the last block may wait with it.
fn feed_all(z : &mut Zstd, data : &Vec<u8>, piece : i32) -> Decoded {
  let mut out = Vec<u8>::new();
  let none = Vec<u8>::with_capacity(0);
  let mut at = 0;
  while at < data.len() {
    let mut end = at + piece;
    if end > data.len() {
      end = data.len();
    }
    let mut got = z.feed(&range_of(data, at, end));
    loop {
      match got {
        Result<Vec<u8>, i32>::Ok(bytes) => {
          append(&mut out, &bytes);
        },
        Result<Vec<u8>, i32>::Err(_e) => {
          return Decoded {
            status : 1,
            out : out
          };
        }
      }
      if !z.has_more() {
        break;
      }
      got = z.feed(&none);
    }
    at = end;
  }
  return Decoded {
    status : 0,
    out : out
  };
}

fn decodes_to(frame : *const i8, length : i32, hash : u64) -> bool {
  let data = unhex(frame);
  let sizes = [1000000, 1, 7];
  let mut k = 0;
  while k < 6 {
    let d = decode(&data, sizes[k % 3], k >= 3);
    if d.status != 0 || d.out.len() != length || fnv(&d.out) != hash {
      return false;
    }
    k = k + 1;
  }
  return true;
}

fn ends_with(frame : *const i8, status : i32) -> bool {
  let data = unhex(frame);
  let sizes = [1000000, 1, 7];
  let mut k = 0;
  while k < 6 {
    if decode(&data, sizes[k % 3], k >= 3).status != status {
      return false;
    }
    k = k + 1;
  }
  return true;
}

/// A frame of 16 RLE blocks of 128 KB, 2 MB from 72 bytes: `feed` gives it in parts of about
/// 1 MB, and `has_more` says that more waits, which a `feed` of no bytes gives (#62).
fn check_output_limit() -> void {
  let mut frame = unhex("28b52ffd0038");
  let mut i = 0;
  while i < 16 {
    let mut h = (131072 * 8) + 2;
    if i == 15 {
      h = h + 1;
    }
    frame.push((h & 255) as u8);
    frame.push(((h >> 8) & 255) as u8);
    frame.push(((h >> 16) & 255) as u8);
    frame.push(97u8);
    i = i + 1;
  }
  let mut z = new_zstd();
  let mut total = 0;
  let mut parts = 0;
  let mut piece = frame;
  loop {
    match z.feed(&piece) {
      Result<Vec<u8>, i32>::Ok(out) => {
        assert(out.len() <= 1048576 + 131072, "a part of at most about 1 MB");
        total = total + out.len();
      },
      Result<Vec<u8>, i32>::Err(_e) => {
        panic("the frame of RLE blocks did not decode");
      }
    }
    parts = parts + 1;
    piece = Vec<u8>::new();
    if !z.has_more() {
      break;
    }
  }
  assert(total == 2097152, "all of the 2 MB");
  assert(parts >= 2, "in more than one part");
  assert(z.complete(), "the frame ended");
}

fn main() -> i32 {''')
for name, raw, comp in GOOD:
    print(f'  assert(decodes_to("{comp.hex()}",\n    {len(raw)}, {fnv(raw)}u64), "{name}");')
for name, comp in BAD:
    print(f'  assert(ends_with("{comp.hex()}", 1), "{name} fails");')
for name, comp in CUT:
    print(f'  assert(ends_with("{comp.hex()}", 2), "{name} is incomplete");')
print('''  check_output_limit();
  return 0;
}''')
