# Compression and codecs

A Zarr v3 codec chain has three stages: optional array→array codecs
(`transpose`), exactly one array→bytes serializer (`bytes`, or `vlen-*` for
variable-length types — inserted automatically), and any number of
bytes→bytes codecs (compressors and checksums).

Pass codec objects to `zarr.create`; order within a stage is preserved:

```matlab
store = zarr.stores.MemoryStore();
z = zarr.create(store, [100 100], "double", ChunkShape=[50 50], Path="a", ...
    Codecs={zarr.codecs.ZstdCodec(5), zarr.codecs.Crc32cCodec()});
z(:, :) = randn(100);
assert(isequal(size(z(:, :)), [100 100]))
```

## Available codecs

| Codec | Constructor | Notes |
|---|---|---|
| zstd | `zarr.codecs.ZstdCodec(level, checksum)` | levels −131072…22, default 0; zarr-python's default compressor |
| blosc | `zarr.codecs.BloscCodec(cname=…, clevel=…, shuffle=…)` | cname: `lz4`, `lz4hc`, `blosclz`, `zstd`, `zlib`; shuffle: `noshuffle`/`shuffle`/`bitshuffle`; typesize auto-filled from the dtype |
| gzip | `zarr.codecs.GzipCodec(level)` | levels 0–9, default 5; pure Java, no MEX needed |
| crc32c | `zarr.codecs.Crc32cCodec()` | 4-byte checksum, verified on read |
| transpose | `zarr.codecs.TransposeCodec(order)` | 0-based dimension permutation |
| bytes | `zarr.codecs.BytesCodec(endian)` | serializer; `"little"` (default) or `"big"` |
| numcodecs.pcodec | `zarr.codecs.PcodecCodec(level, EqualPagesUpTo=n)` | serializer for integer and float data; levels 0–12, default 8; see [pcodec](#pcodec) |

```matlab
zb = zarr.create(store, [64 64], "single", ChunkShape=[32 32], Path="b", ...
    Codecs={zarr.codecs.BloscCodec(cname="lz4", clevel=9, shuffle="shuffle")});
p = single(peaks(64));
zb(:, :) = p;
assert(isequal(zb(:, :), p))
```

## pcodec

[pcodec](https://github.com/pcodec/pcodec) (pco) is a lossless compressor
built for numeric data. It often compresses integer and floating-point
arrays much better than zstd or blosc, especially smooth signals and
integer data with a small range. It is a serializer, so it takes the place
of the `bytes` codec. Compressors such as zstd may still follow it.

```matlab
zp = zarr.create(store, [10000 4], "int16", ChunkShape=[5000 4], Path="p", ...
    Codecs={zarr.codecs.PcodecCodec(8)});
zp(:, :) = int16(round(1000 * sin((1:10000)' / 50) * [1 2 3 4]));
assert(isequal(zp(1:3, 1), int16(round(1000 * sin((1:3)' / 50)))))
```

The codec matches `PCodec` in numcodecs, so zarr-python reads and writes
the same arrays (`zarr.codecs.numcodecs.PCodec`, which needs the `pcodec`
Python package). It supports int8–int64, uint8–uint64, float16, float32,
and float64.

zarr-matlab reads pcodec chunks written with any settings. Writing supports
the `level` and `equal_pages_up_to` settings. Writing to an array that uses
any other `mode_spec` or `delta_spec` than `"auto"` raises
`zarr:CodecError`, because pcodec's C interface does not expose those
settings yet.

## MEX codecs

`zstd`, `blosc`, and `pcodec` (and a fast `crc32c`) are implemented as
small MEX binaries. Toolbox installs include them prebuilt for Linux, Windows, and
Apple Silicon; source installs build them once:

```text
>> run tools/build_mex.m     % needs a C compiler + libzstd / libblosc
```

The pcodec MEX also needs the static `cpcodec` library from pcodec's
`pco_c` crate, which Rust's `cargo` builds:

```text
git clone --branch v1.1.0 https://github.com/pcodec/pcodec
cd pcodec && cargo build --release -p cpcodec
```

Copy `target/release/libcpcodec.a` (`cpcodec.lib` on Windows) into a
`lib/` folder and `pco_c/include/*.h` into an `include/` folder under one
prefix, and set the `ZARR_MATLAB_PCODEC` environment variable to that
prefix before running `build_mex`. Without it, `build_mex` skips pcodec
with a warning and builds the other codecs.

Everything else — including gzip — works without them; opening data that
needs a missing MEX raises `zarr:MissingMex` naming the codec. Note that
**zarr-python's default compressor is zstd**, so most Python-written v3 data
needs the MEX.

## Column-major storage (`Order="F"`)

Zarr chunks are C-order (row-major) by default; MATLAB memory is
column-major, so encoding/decoding involves a permute. Passing `Order="F"`
inserts a spec-standard transpose codec so chunks are stored column-major —
copy-free for MATLAB, still perfectly readable by zarr-python:

```matlab
zf = zarr.create(store, [40 60], "double", ChunkShape=[20 30], ...
    Path="forder", Order="F");
zf(:, :) = rand(40, 60);
assert(isequal(size(zf(1:10, 1:10)), [10 10]))
```

## Performance

Measured on an M1 Mac (R2024b), 200 MB float64, 500×500 chunks
(`tools/bench.m`):

| config | write MB/s | read MB/s | stored MB |
|---|---|---|---|
| raw (bytes only) | 329 | 1237 | 200.0 |
| gzip-1 (Java) | 40 | 112 | 179.0 |
| zstd-3 (MEX) | 302 | 593 | 183.5 |
| blosc zstd-3 shuffle (MEX) | 315 | 889 | 151.4 |
| zstd-3 sharded | 395 | 557 | 183.5 |

Recommendation: **blosc(zstd) with shuffle** for numeric data — best
compression *and* fastest decompression. Reserve gzip for environments where
the MEX binaries cannot be used.
