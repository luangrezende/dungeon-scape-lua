"""Pack game.lua into the TIC-80 cartridge and the browser build.

    python tools/build.py

- game.tic:   the CODE chunk is replaced with game.lua; sprites, map,
              sound and palette chunks are kept as they are.
- index.html: the embedded `cartridge` array is replaced with the new
              cartridge (zlib-compressed, as the TIC-80 0.60 web export expects).
"""
import re
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CODE_CHUNK = 5
MAX_CODE = 0xFFFF


def read_chunks(data):
    chunks, i = [], 0
    while i + 4 <= len(data):
        kind, bank = data[i] & 0x1F, data[i] >> 5
        size = data[i + 1] | (data[i + 2] << 8)
        chunks.append((kind, bank, data[i + 4 : i + 4 + size]))
        i += 4 + size
    return chunks


def write_chunks(chunks):
    out = bytearray()
    for kind, bank, body in chunks:
        out += bytes([(bank << 5) | kind, len(body) & 0xFF, len(body) >> 8, 0]) + body
    return bytes(out)


def main():
    code = (ROOT / "game.lua").read_text(encoding="utf-8").encode("ascii")
    if len(code) > MAX_CODE:
        sys.exit(f"game.lua is {len(code)} bytes; the cartridge limit is {MAX_CODE}")

    cart_path = ROOT / "game.tic"
    chunks = read_chunks(cart_path.read_bytes())
    if not any(k == CODE_CHUNK and b == 0 for k, b, _ in chunks):
        sys.exit("game.tic has no code chunk")
    chunks = [(k, b, code if (k, b) == (CODE_CHUNK, 0) else body) for k, b, body in chunks]
    cart = write_chunks(chunks)
    cart_path.write_bytes(cart)

    html_path = ROOT / "index.html"
    html = html_path.read_text(encoding="utf-8")
    array = ",".join(str(b) for b in zlib.compress(cart, 9))
    html, n = re.subn(r"cartridge\s*=\s*\[[0-9,\s]*\]", f"cartridge = [{array}]", html, count=1)
    if n != 1:
        sys.exit("could not find the cartridge array in index.html")
    html_path.write_text(html, encoding="utf-8", newline="\n")

    print(f"game.tic: {len(cart)} bytes (code {len(code)}), index.html updated")


if __name__ == "__main__":
    main()
