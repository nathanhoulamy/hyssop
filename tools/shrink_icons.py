#!/usr/bin/env python3
"""Writes PNG files, and those in an icon of macOS, again in fewer bytes with the same pixels: python3 -I tools/shrink_icons.py FILE...
For what macOS writes, with 8 bits for each of red, green, blue and alpha. Our icons have large areas of one colour or of a calm
gradient, which deflate finds best in the plain bytes, or in the differences of the rows; macOS writes them about twice as large."""
import struct
import sys
import zlib

PNG = b"\x89PNG\r\n\x1a\n"


def parts_of(data):
    at = 8
    while at < len(data):
        length = struct.unpack(">I", data[at : at + 4])[0]
        yield data[at + 4 : at + 8], data[at + 8 : at + 8 + length]
        at += 12 + length


def predicted(kind, left, above, before):
    if kind != 4:
        return (0, left, above, (left + above) // 2)[kind]
    near = left + above - before
    by = abs(near - left), abs(near - above), abs(near - before)
    return left if by[0] <= by[1] and by[0] <= by[2] else above if by[1] <= by[2] else before


def rows_of(data, stride):
    """The pixels of each row, without the filter that it was written with."""
    above = bytes(stride)
    for start in range(0, len(data), stride + 1):
        kind, row = data[start], bytearray(data[start + 1 : start + 1 + stride])
        if kind:
            for x in range(stride):
                row[x] = row[x] + predicted(kind, row[x - 4] if x > 3 else 0, above[x], above[x - 4] if x > 3 else 0) & 255
        above = bytes(row)
        yield above


def packed(data):
    tries = (zlib.compressobj(9, zlib.DEFLATED, 15, 9, way) for way in (zlib.Z_DEFAULT_STRATEGY, zlib.Z_FILTERED))
    return min((t.compress(data) + t.flush() for t in tries), key=len)


def shrunk(old):
    parts = list(parts_of(old))
    width, height, depth, colour, *_, interlaced = struct.unpack(">IIBBBBB", parts[0][1])
    if (depth, colour, interlaced) != (8, 6, 0):
        return old
    rows = list(rows_of(zlib.decompress(b"".join(body for name, body in parts if name == b"IDAT")), width * 4))
    plain = b"".join(b"\0" + row for row in rows)
    steps = b"".join(b"\2" + bytes(a - b & 255 for a, b in zip(row, above)) for row, above in zip(rows, [bytes(width * 4), *rows]))
    pixels = min(packed(plain), packed(steps), key=len)
    new = PNG
    # the colour space stays; what else macOS adds says nothing
    for name, body in [parts[0], *(p for p in parts if p[0] in (b"sRGB", b"iCCP", b"gAMA", b"cHRM", b"pHYs")), (b"IDAT", pixels), (b"IEND", b"")]:
        new += struct.pack(">I", len(body)) + name + body + struct.pack(">I", zlib.crc32(name + body))
    return min(old, new, key=len)


def shrunk_icon(old):
    """An icon has a name of four letters, its length with these eight bytes, and then pictures that are written in the same way."""
    new, at = b"", 8
    while at < len(old):
        name, length = struct.unpack(">4sI", old[at : at + 8])
        body = old[at + 8 : at + length]
        # a list of the others with their lengths, which is not needed
        if name != b"TOC ":
            body = shrunk(body) if body.startswith(PNG) else body
            new += struct.pack(">4sI", name, len(body) + 8) + body
        at += length
    return struct.pack(">4sI", b"icns", len(new) + 8) + new


for path in sys.argv[1:]:
    with open(path, "rb") as file:
        old = file.read()
    new = shrunk_icon(old) if old.startswith(b"icns") else shrunk(old)
    if len(new) < len(old):
        with open(path, "wb") as file:
            file.write(new)
