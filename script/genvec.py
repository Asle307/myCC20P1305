#!/usr/bin/env python3
"""Write manual dv/vectors/suite vectors, separate from script/run_sim.py's dv/vectors/dma_suite."""

from __future__ import annotations

import pathlib

from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305


def _pack(data: bytes, flag: int) -> tuple[list[str], list[str]]:
    if not data:
        return ["00000000"], [f"{(1 << 9) | (flag << 8):08x}"]
    words, ctrls = [], []
    for i in range(0, len(data), 4):
        chunk = data[i : i + 4]
        last = 1 if i + 4 >= len(data) else 0
        words.append((chunk + b"\x00" * (4 - len(chunk)))[::-1].hex())
        ctrls.append(f"{(last << 9) | (flag << 8) | len(chunk):08x}")
    return words, ctrls


def write_case(out_dir: pathlib.Path, mode: str, key: bytes, nonce: bytes, aad: bytes, pt: bytes) -> tuple[bytes, bytes]:
    enc = mode == "encrypt"
    ct_tag = ChaCha20Poly1305(key).encrypt(nonce, pt, aad)
    ct, tag = ct_tag[:-16], ct_tag[-16:]

    aad_w, aad_c = _pack(aad, 1)
    if enc:
        pl_w, pl_c = _pack(pt, 0)
        in_w, in_c = aad_w + pl_w, aad_c + pl_c
        ct_w, ct_c = _pack(ct, 0) if ct else ([], [])
        tg_w, tg_c = _pack(tag, 1)
        out_w, out_c = ct_w + tg_w, ct_c + tg_c
    else:
        pl_w, pl_c = _pack(ct, 0)
        tg_w, tg_c = _pack(tag, 1)
        in_w, in_c = aad_w + pl_w + tg_w, aad_c + pl_c + tg_c
        out_w, out_c = _pack(pt, 0) if pt else ([], [])

    case_dir = out_dir / f"cli_case_{'enc' if enc else 'dec'}"
    case_dir.mkdir(parents=True, exist_ok=True)
    cfg = [
        key[::-1].hex(),
        nonce[::-1].hex(),
        tag[::-1].hex(),
        f"{1 if enc else 0:08x}",
        f"{0 if enc else 1:08x}",
        f"{len(aad):08x}",
        f"{len(pt):08x}",
        f"{len(in_w):08x}",
        f"{len(out_w):08x}",
    ]
    (case_dir / "rtl_config.hex").write_text("\n".join(cfg) + "\n", encoding="utf-8")
    (case_dir / "rtl_input.hex").write_text("\n".join(in_w) + "\n", encoding="utf-8")
    (case_dir / "rtl_input_control.hex").write_text("\n".join(in_c) + "\n", encoding="utf-8")
    (case_dir / "rtl_expected.hex").write_text("\n".join(out_w) + "\n", encoding="utf-8")
    (case_dir / "rtl_expected_control.hex").write_text("\n".join(out_c) + "\n", encoding="utf-8")
    (out_dir / "suite_cases.txt").write_text(f"{case_dir}\n", encoding="utf-8")
    return ct, tag
