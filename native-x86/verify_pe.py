"""Check an actual output file is a 32-bit Windows DLL, not a mislabeled binary."""
import struct, sys, hashlib
from pathlib import Path
p = Path(sys.argv[1])
b = p.read_bytes()
assert b[:2] == b"MZ", "Missing DOS header"
pe = struct.unpack_from("<I", b, 0x3c)[0]
assert b[pe:pe+4] == b"PE\0\0", "Missing PE header"
machine = struct.unpack_from("<H", b, pe+4)[0]
characteristics = struct.unpack_from("<H", b, pe+22)[0]
magic = struct.unpack_from("<H", b, pe+24)[0]
assert machine == 0x14c and magic == 0x10b and characteristics & 0x2000
print(f"{p.name}: PE32 i386 DLL, {len(b)} bytes, SHA256 {hashlib.sha256(b).hexdigest()}")
