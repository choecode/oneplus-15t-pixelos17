#!/usr/bin/env python3
import bz2
import hashlib
import lzma
import os
import struct
import sys
import zipfile
import zstandard

ZIP_PATH = sys.argv[1] if len(sys.argv) > 1 else "./out_fairlady/PixelOS_fairlady-17.2-20261220-1556.zip"
OUT_DIR = sys.argv[2] if len(sys.argv) > 2 else "./out_fairlady/unpacked"
TARGETS = {
    "system",
    "system_ext",
    "vendor",
    "product",
    "odm",
    "vendor_dlkm",
    "system_dlkm",
    "vbmeta_system",
    "vbmeta_vendor",
    "pvmfw",
}


def read_varint(buf, pos):
    val = 0
    shift = 0
    while True:
        b = buf[pos]
        pos += 1
        val |= (b & 0x7F) << shift
        if not (b & 0x80):
            return val, pos
        shift += 7


def iter_fields(buf):
    pos = 0
    n = len(buf)
    while pos < n:
        tag, pos = read_varint(buf, pos)
        field_num = tag >> 3
        wire_type = tag & 7
        if wire_type == 0:
            val, pos = read_varint(buf, pos)
            yield field_num, val
        elif wire_type == 1:
            yield field_num, buf[pos : pos + 8]
            pos += 8
        elif wire_type == 2:
            length, pos = read_varint(buf, pos)
            yield field_num, buf[pos : pos + length]
            pos += length
        elif wire_type == 5:
            yield field_num, buf[pos : pos + 4]
            pos += 4
        else:
            raise ValueError(f"Unsupported wire type {wire_type}")


def parse_extent(buf):
    start_block = 0
    num_blocks = 0
    for f, v in iter_fields(buf):
        if f == 1:
            start_block = v
        elif f == 2:
            num_blocks = v
    return start_block, num_blocks


def parse_op(buf):
    op_type = 0
    data_offset = 0
    data_length = 0
    dst_extents = []
    for f, v in iter_fields(buf):
        if f == 1:
            op_type = v
        elif f == 2:
            data_offset = v
        elif f == 3:
            data_length = v
        elif f == 6:
            dst_extents.append(parse_extent(v))
    return op_type, data_offset, data_length, dst_extents


def parse_part_info(buf):
    size = 0
    sha = b""
    for f, v in iter_fields(buf):
        if f == 1:
            size = v
        elif f == 2:
            sha = v
    return size, sha


def parse_partition(buf):
    name = ""
    info = (0, b"")
    ops = []
    for f, v in iter_fields(buf):
        if f == 1:
            name = v.decode("utf-8")
        elif f == 7:
            info = parse_part_info(v)
        elif f == 8:
            ops.append(parse_op(v))
    return name, info, ops


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    with zipfile.ZipFile(ZIP_PATH, "r") as zf:
        zinfo = zf.getinfo("payload.bin")
        assert zinfo.compress_type == zipfile.ZIP_STORED, "payload.bin must be STORED"
        # Calculate exact byte offset of payload.bin inside the zip file for O(1) random access!
        with open(ZIP_PATH, "rb") as raw_f:
            raw_f.seek(zinfo.header_offset)
            lh = raw_f.read(30)
            _, _, _, _, _, _, _, _, _, fname_len, extra_len = struct.unpack("<IHHHHHIIIHH", lh)
            payload_start = zinfo.header_offset + 30 + fname_len + extra_len

            raw_f.seek(payload_start)
            magic = raw_f.read(4)
            assert magic == b"CrAU", f"Bad magic: {magic}"
            version, manifest_size, meta_sig_size = struct.unpack(">QQI", raw_f.read(20))
            assert version == 2, f"Unsupported payload version {version}"
            manifest_bytes = raw_f.read(manifest_size)
            data_base = payload_start + 24 + manifest_size + meta_sig_size

            block_size = 4096
            partitions = []
            for f, v in iter_fields(manifest_bytes):
                if f == 3:
                    block_size = v
                elif f == 13:
                    partitions.append(parse_partition(v))

            print(f"Manifest parsed: {len(partitions)} partitions, block_size={block_size}")
            dctx = zstandard.ZstdDecompressor()
            found = set()

            for name, (size, expected_sha), ops in partitions:
                if name not in TARGETS:
                    continue
                found.add(name)
                out_path = os.path.join(OUT_DIR, f"{name}.img")
                print(f"Extracting {name:16s} ({size / (1024*1024):7.2f} MiB, {len(ops):4d} ops)...", flush=True)
                with open(out_path, "wb") as out_f:
                    out_f.truncate(size)
                    for op_type, data_offset, data_length, dst_extents in ops:
                        if op_type == 6:  # ZERO
                            continue
                        raw_f.seek(data_base + data_offset)
                        chunk = raw_f.read(data_length)
                        if op_type == 0:  # REPLACE
                            dec = chunk
                        elif op_type == 1:  # REPLACE_BZ
                            dec = bz2.decompress(chunk)
                        elif op_type == 8:  # REPLACE_XZ
                            dec = lzma.decompress(chunk)
                        elif op_type == 14:  # ZSTD
                            dec = dctx.decompress(chunk)
                        else:
                            raise ValueError(f"Unsupported op_type={op_type} in {name}")

                        off = 0
                        for start_blk, num_blks in dst_extents:
                            nbytes = num_blks * block_size
                            out_f.seek(start_blk * block_size)
                            out_f.write(dec[off : off + nbytes])
                            off += nbytes
                    out_f.truncate(size)

                # Verify SHA256 against manifest
                h = hashlib.sha256()
                with open(out_path, "rb") as chk_f:
                    while True:
                        b = chk_f.read(4 * 1024 * 1024)
                        if not b:
                            break
                        h.update(b)
                actual_sha = h.digest()
                if actual_sha != expected_sha:
                    raise RuntimeError(
                        f"SHA256 MISMATCH for {name}: got {actual_sha.hex()}, expected {expected_sha.hex()}"
                    )
                print(f"  -> {name}.img SHA256 OK ({actual_sha.hex()[:16]}...)", flush=True)

            missing = TARGETS - found
            if missing:
                raise RuntimeError(f"Missing target partitions in payload.bin: {missing}")
            print("ALL_10_PARTITIONS_EXTRACTED_AND_VERIFIED_OK")


if __name__ == "__main__":
    main()
