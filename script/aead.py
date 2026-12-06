#!/usr/bin/env python3
"""RFC 8439 CLI for manual dv/vectors/suite vectors, separate from script/run_sim.py's dv/vectors/dma_suite."""

from __future__ import annotations

import pathlib
import sys

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305

from genvec import write_case

DEFAULT_CASE = {
    "key": "0001020304050607080910111213141516171819202122232425262728293031",
    "nonce": "000102030405060708091011",
    "aad": "0001020304050607",
    "plaintext": "Hello World!",
}
SUITE_DIR = pathlib.Path(__file__).resolve().parent.parent / "dv" / "vectors" / "suite"


def parse_hex(raw: str, expected_len: int | None = None, label: str = "input") -> bytes:
    data = bytes.fromhex("".join(raw.split()).removeprefix("0x").removeprefix("0X"))
    if expected_len is not None and len(data) != expected_len:
        raise ValueError(f"{label}: expected {expected_len} bytes, got {len(data)}")
    return data


def parse_text_or_hex(raw: str) -> bytes:
    if raw == "-":
        return b""
    return parse_hex(raw[4:], label="hex") if raw.startswith("hex:") else raw.encode("utf-8")


def ask(prompt: str, default: str = "") -> str:
    val = input(f"{prompt} [{default}]: " if default else f"{prompt}: ").strip()
    return val or default


def main() -> int:
    print("ChaCha20-Poly1305 AEAD (RFC 8439)")
    m = ask("Mode 1) encrypt  2) decrypt", "1")
    mode = "encrypt" if m in ("1", "encrypt") else "decrypt"
    key = parse_hex(ask("Key (32B hex)", DEFAULT_CASE["key"]), 32, "key")
    nonce = parse_hex(ask("Nonce (12B hex)", DEFAULT_CASE["nonce"]), 12, "nonce")
    aad = parse_text_or_hex(ask("AAD (UTF-8, 'hex:...' or '-'=empty)", DEFAULT_CASE["aad"]))

    if mode == "encrypt":
        pt = parse_text_or_hex(ask("Plaintext (UTF-8, 'hex:...' or '-'=empty)", DEFAULT_CASE["plaintext"]))
        ct, tag = write_case(SUITE_DIR, "encrypt", key, nonce, aad, pt)
        print(f"CT  ({len(ct)} B): {ct.hex() or '<empty>'}")
        print(f"Tag (16 B): {tag.hex()}")
        print(f"Vectors   : {SUITE_DIR / 'cli_case_enc'}")
        return 0

    ct = parse_hex(ask("Ciphertext (hex, or CT||Tag)", ""), label="ct")
    t = ask("Tag (16B hex, Enter if appended)", "")
    combined = ct + parse_hex(t, 16, "tag") if t else ct
    try:
        pt = ChaCha20Poly1305(key).decrypt(nonce, combined, aad)
    except InvalidTag:
        print("Status    : INVALID_TAG")
        return 1
    write_case(SUITE_DIR, "decrypt", key, nonce, aad, pt)
    print("Status    : AUTH_OK")
    print(f"PT  ({len(pt)} B): {pt.hex() or '<empty>'}")
    print(f"PT (UTF-8): {pt.decode('utf-8', errors='replace')}")
    print(f"Vectors   : {SUITE_DIR / 'cli_case_dec'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
