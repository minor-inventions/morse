"""Mark Rust's unwind personality as a weak definition in an arm64 Mach-O object.

The app also links text_processing_rs. Darwin compact unwind can encode three
personalities (ObjC, C++ and Rust). A private second Rust copy exceeds that limit.
The app can use the other Rust definition, while standalone Swift tools need ours.
"""
from pathlib import Path
import struct

obj = Path("scoped.o")
data = bytearray(obj.read_bytes())
if struct.unpack_from("<4I", data) != (0xfeedfacf, 0x100000c, 0, 1):
    raise SystemExit("Expected an arm64 MH_OBJECT")
offset = 32
for _ in range(struct.unpack_from("<I", data, 16)[0]):
    kind, size = struct.unpack_from("<II", data, offset)
    if kind == 2:  # LC_SYMTAB
        symbols, count, strings, _ = struct.unpack_from("<4I", data, offset + 8)
        for i in range(count):
            entry = symbols + 16 * i  # nlist_64
            name, flags, section, desc = struct.unpack_from("<IBBH", data, entry)
            if flags & 0xe0:  # N_STAB debug entry
                continue
            if data.startswith(b"_rust_eh_personality\x00", strings + name):
                if flags != 0x0f or not section:  # N_SECT | N_EXT
                    raise SystemExit("Unexpected Rust unwind symbol")
                struct.pack_into("<H", data, entry + 6, desc | 0x80)  # N_WEAK_DEF
                obj.write_bytes(data)
                raise SystemExit(0)
    offset += size
raise SystemExit("Missing Rust unwind symbol")
