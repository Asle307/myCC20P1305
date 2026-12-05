#!/usr/bin/env python3
"""Generate RFC 8439 DMA vectors and run the four implementation variants."""

from __future__ import annotations

import argparse
import random
import shutil
import subprocess
from dataclasses import dataclass
from pathlib import Path

from cryptography.hazmat.primitives.ciphers import Cipher, algorithms
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305

ROOT = Path(__file__).resolve().parent.parent
VECTOR_DIR = ROOT / "dv" / "vectors" / "dma_suite"
CASE_FILE = VECTOR_DIR / "dma_cases.txt"
RTL_FILES = [
    "rtl/cc20_qr.v",
    "rtl/cc20_round.v",
    "rtl/aead_ks_fifo.v",
    "rtl/cc20_d4.v",
    "rtl/p1305_dsp_mac.v",
    "rtl/aead_engine_dsp.v",
    "rtl/cc20_2qr.v",
    "rtl/p1305_nodsp_heaps.v",
    "rtl/p1305_nodsp_tables.v",
    "rtl/p1305_nodsp.v",
    "rtl/aead_engine_nodsp.v",
    "rtl/aead_dma.v",
    "dv/common/xilinx_sim_prims.v",
    "dv/tb_aead_dma.v",
]
VARIANTS = {
    "v1": (1, 1),
    "v2": (1, 0),
    "v3": (0, 1),
    "v4": (0, 0),
}


@dataclass
class Case:
    name: str
    key: bytes
    nonce: bytes
    aad: bytes
    plaintext: bytes
    mode: int
    bp_mode: int = 0
    do_soft_rst: int = 0
    dirty_padding: bool = False
    received_aad: bytes | None = None
    received_ct: bytes | None = None
    received_tag: bytes | None = None
    exp_auth_ok: int = 0
    exp_err_frame: int = 0


def round16(data: bytes, dirty: bool = False) -> bytes:
    if not data or len(data) % 16 == 0:
        return data
    tail = bytearray(16 - (len(data) % 16))
    if dirty:
        for i in range(len(tail)):
            tail[i] = (0xA5 + 17 * i) & 0xFF
    return data + bytes(tail)


def beats(data: bytes) -> list[tuple[bytes, int, int]]:
    """Pack bytes into 128-bit little-lane beats; optional exact section tails."""
    result = []
    for off in range(0, len(data), 16):
        chunk = data[off:off + 16]
        result.append((chunk.ljust(16, b"\0"), (1 << len(chunk)) - 1, 0))
    if result:
        result[-1] = (result[-1][0], result[-1][1], 1)
    return result


def exact_keep_for_sections(sections: list[bytes], exact_lengths: list[int]) -> list[tuple[bytes, int, int]]:
    result: list[tuple[bytes, int, int]] = []
    for section, exact_len in zip(sections, exact_lengths):
        if not section:
            continue
        for off in range(0, len(section), 16):
            chunk = section[off:off + 16]
            keep = (1 << (exact_len % 16)) - 1 if off + 16 == len(section) and exact_len % 16 else 0xffff
            result.append((chunk.ljust(16, b"\0"), keep, 0))
    if result:
        result[-1] = (result[-1][0], result[-1][1], 1)
    return result


def chacha20_xor(key: bytes, nonce: bytes, data: bytes) -> bytes:
    # RFC 8439 payload encryption begins at counter 1; the AEAD API owns auth.
    initial_counter_nonce = (1).to_bytes(4, "little") + nonce
    stream = Cipher(algorithms.ChaCha20(key, initial_counter_nonce), mode=None).encryptor().update(bytes(len(data)))
    return bytes(a ^ b for a, b in zip(data, stream))


def add_pair(cases: list[Case], name: str, key: bytes, nonce: bytes, aad: bytes, plaintext: bytes,
             *, bp_mode: int = 0, do_soft_rst: int = 0, dirty_padding: bool = False) -> tuple[bytes, bytes]:
    combined = ChaCha20Poly1305(key).encrypt(nonce, plaintext, aad)
    ct, tag = combined[:-16], combined[-16:]
    cases.append(Case(f"{name}_enc", key, nonce, aad, plaintext, 1, bp_mode, do_soft_rst,
                      dirty_padding=dirty_padding))
    cases.append(Case(f"{name}_dec", key, nonce, aad, plaintext, 0, bp_mode, do_soft_rst,
                      dirty_padding=dirty_padding, received_ct=ct, received_tag=tag, exp_auth_ok=1))
    return ct, tag


def add_bad(cases: list[Case], name: str, key: bytes, nonce: bytes, aad: bytes, plaintext: bytes,
            ct: bytes, tag: bytes, what: str, *, bp_mode: int = 0) -> None:
    bad_aad, bad_ct, bad_tag = aad, ct, tag
    if what == "aad":
        bad_aad = bytes([aad[0] ^ 1]) + aad[1:] if aad else b"\x01"
    elif what == "ct":
        bad_ct = bytes([ct[0] ^ 1]) + ct[1:] if ct else b"\x01"
    elif what == "tag":
        bad_tag = bytes([tag[0] ^ 1]) + tag[1:]
    else:
        raise ValueError(what)
    tentative = chacha20_xor(key, nonce, bad_ct)
    cases.append(Case(f"{name}_bad_{what}", key, nonce, aad, tentative, 0, bp_mode,
                      received_aad=bad_aad, received_ct=bad_ct, received_tag=bad_tag,
                      exp_auth_ok=0))


def build_cases() -> list[Case]:
    cases: list[Case] = []
    rfc_key = bytes.fromhex("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f")
    rfc_nonce = bytes.fromhex("070000004041424344454647")
    rfc_aad = bytes.fromhex("50515253c0c1c2c3c4c5c6c7")
    rfc_pt = (b"Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, "
              b"sunscreen would be it.")
    assert ChaCha20Poly1305(rfc_key).encrypt(rfc_nonce, rfc_pt, rfc_aad)[-16:].hex() == \
        "1ae10b594f09e26a7e902ecbd0600691"
    rfc_ct, rfc_tag = add_pair(cases, "rfc_8439_2_8_2", rfc_key, rfc_nonce, rfc_aad, rfc_pt)
    for what in ("aad", "ct", "tag"):
        add_bad(cases, "rfc_8439_2_8_2", rfc_key, rfc_nonce, rfc_aad, rfc_pt, rfc_ct, rfc_tag, what)

    a5_key = bytes.fromhex("1c9240a5eb55d38af333888604f6b5f0473917c1402b80099dca5cbc207075c0")
    a5_nonce = bytes.fromhex("000000000102030405060708")
    a5_aad = bytes.fromhex("f33388860000000000004e91")
    a5_pt = (b"Internet-Drafts are draft documents valid for a maximum of six months and may be updated, "
             b"replaced, or obsoleted by other documents at any time. It is inappropriate to use "
             b"Internet-Drafts as reference material or to cite them other than as /\xe2\x80\x9cwork in progress./\xe2\x80\x9d")
    assert ChaCha20Poly1305(a5_key).encrypt(a5_nonce, a5_pt, a5_aad)[-16:].hex() == \
        "eead9d67890cbb22392336fea1851f38"
    a5_ct, a5_tag = add_pair(cases, "rfc_8439_a5", a5_key, a5_nonce, a5_aad, a5_pt)
    add_bad(cases, "rfc_8439_a5", a5_key, a5_nonce, a5_aad, a5_pt, a5_ct, a5_tag, "tag")

    rng = random.Random(0x8439D00D)
    def material(n: int) -> bytes:
        return bytes(rng.randrange(256) for _ in range(n))

    key, nonce = material(32), material(12)
    for aad_len, pl_len in ((0, 0), (0, 1), (1, 0), (16, 0), (17, 0)):
        aad, pt = material(aad_len), material(pl_len)
        ct, tag = add_pair(cases, f"empty_a{aad_len}_p{pl_len}", key, nonce, aad, pt)
        if aad_len == 0 and pl_len == 0:
            add_bad(cases, "empty_a0_p0", key, nonce, aad, pt, ct, tag, "tag")

    payload_lengths = (1, 2, 7, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129,
                       191, 192, 255, 256, 257)
    aad_lengths = (0, 1, 12, 13, 15, 16, 17, 31, 32, 33)
    for i, pl_len in enumerate(payload_lengths):
        aad_len = aad_lengths[i % len(aad_lengths)]
        aad, pt = material(aad_len), material(pl_len)
        add_pair(cases, f"boundary_p{pl_len}_a{aad_len}", key, nonce, aad, pt,
                 dirty_padding=(i % 2 == 0))
    # Byte-exact section tails exercise the optional sparse physical KEEP mask.
    for aad_len, pl_len in ((1, 17), (17, 33), (15, 129)):
        aad, pt = material(aad_len), material(pl_len)
        add_pair(cases, f"exact_keep_a{aad_len}_p{pl_len}", key, nonce, aad, pt, bp_mode=3)

    for pl_len in (7, 129, 257, 4096):
        aad, pt = material(13), material(pl_len)
        ct, tag = add_pair(cases, f"random_bp_p{pl_len}", key, nonce, aad, pt, bp_mode=1)
        add_bad(cases, f"random_bp_p{pl_len}", key, nonce, aad, pt, ct, tag, "tag", bp_mode=1)
    for pl_len in (15, 129, 257, 4096):
        aad, pt = material(17), material(pl_len)
        add_pair(cases, f"heavy_bp_p{pl_len}", key, nonce, aad, pt, bp_mode=2)

    for pl_len in (4096, 16384):
        aad, pt = material(16), material(pl_len)
        ct, tag = add_pair(cases, f"throughput_p{pl_len}", key, nonce, aad, pt)
        add_bad(cases, f"throughput_p{pl_len}", key, nonce, aad, pt, ct, tag, "ct")
        add_bad(cases, f"throughput_p{pl_len}", key, nonce, aad, pt, ct, tag, "tag")

    # Consecutive sessions vary key/nonce and force a soft reset between jobs.
    for i, pl_len in enumerate((0, 1, 16, 129, 257)):
        key_i, nonce_i = material(32), material(12)
        aad_i, pt_i = material(i + 1), material(pl_len)
        add_pair(cases, f"session_{i}", key_i, nonce_i, aad_i, pt_i, do_soft_rst=int(i != 0))
    return cases


def input_sections(case: Case) -> list[bytes]:
    aad = case.received_aad if case.received_aad is not None else case.aad
    ct = case.received_ct
    if case.mode:
        payload = case.plaintext
        sections = [round16(aad, case.dirty_padding), round16(payload, case.dirty_padding)]
    else:
        if ct is None:
            combined = ChaCha20Poly1305(case.key).encrypt(case.nonce, case.plaintext, case.aad)
            ct = combined[:-16]
            tag = combined[-16:]
        else:
            tag = case.received_tag or b""
        sections = [round16(aad, case.dirty_padding), round16(ct, case.dirty_padding), tag]
    return sections


def output_bytes(case: Case) -> bytes:
    if case.mode:
        combined = ChaCha20Poly1305(case.key).encrypt(case.nonce, case.plaintext, case.aad)
        ct, tag = combined[:-16], combined[-16:]
        return round16(ct) + tag
    return round16(case.plaintext)


def write_manifest(cases: list[Case]) -> None:
    VECTOR_DIR.mkdir(parents=True, exist_ok=True)
    with CASE_FILE.open("w", encoding="ascii", newline="\n") as out:
        for case in cases:
            sections = input_sections(case)
            if case.bp_mode == 3:
                exact_aad = case.received_aad if case.received_aad is not None else case.aad
                if case.mode:
                    exact_sections = [len(exact_aad), len(case.plaintext)]
                else:
                    exact_ct = case.received_ct
                    if exact_ct is None:
                        exact_ct = ChaCha20Poly1305(case.key).encrypt(case.nonce, case.plaintext, case.aad)[:-16]
                    exact_sections = [len(exact_aad), len(exact_ct), len(case.received_tag or b"\0" * 16)]
                in_beats = exact_keep_for_sections(sections, exact_sections)
            else:
                in_beats = beats(b"".join(sections))
            exp_bytes = output_bytes(case)
            out_beats = beats(exp_bytes)
            if len(in_beats) > 2048 or len(out_beats) > 2048:
                raise ValueError(f"{case.name}: packet exceeds 2048 beats")
            key_words = [int.from_bytes(case.key[i:i + 4], "little") for i in range(0, 32, 4)]
            nonce_words = [int.from_bytes(case.nonce[i:i + 4], "little") for i in range(0, 12, 4)]
            out.write(f"{case.name} {case.mode} {len(case.aad)} {len(case.plaintext)} "
                      f"{case.exp_auth_ok} {case.exp_err_frame} {case.bp_mode} {case.do_soft_rst} "
                      f"{len(in_beats)} {len(out_beats)}\n")
            out.write(" ".join(f"{word:08x}" for word in key_words) + "\n")
            out.write(" ".join(f"{word:08x}" for word in nonce_words) + "\n")
            for data, keep, last in in_beats:
                out.write(f"{data[::-1].hex()} {keep:04x} {last}\n")
            for data, keep, last in out_beats:
                out.write(f"{data[::-1].hex()} {keep:04x} {last}\n")


def generate_vectors() -> int:
    cases = build_cases()
    write_manifest(cases)
    print(f"Generated {len(cases)} cases in {CASE_FILE}")
    print(f"Manifest size: {CASE_FILE.stat().st_size:,} bytes")
    return len(cases)


def run_variant(variant: str) -> tuple[bool, str]:
    dsp, bram = VARIANTS[variant]
    missing = [p for p in RTL_FILES if not (ROOT / p).is_file()]
    if missing:
        return False, "missing RTL: " + ", ".join(missing)
    if shutil.which("iverilog") is None or shutil.which("vvp") is None:
        return False, "iverilog/vvp not found"
    sim_dir = VECTOR_DIR / "build"
    sim_dir.mkdir(parents=True, exist_ok=True)
    image = sim_dir / f"{variant}.vvp"
    command = ["iverilog", "-g2001", "-Wall", "-s", "tb_aead_dma",
               f"-Ptb_aead_dma.USE_DSP={dsp}", f"-Ptb_aead_dma.USE_BRAM={bram}",
               "-o", str(image), *[str(ROOT / p) for p in RTL_FILES]]
    compiled = subprocess.run(command, cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if compiled.returncode:
        return False, "compile failed:\n" + compiled.stdout.strip()
    simulated = subprocess.run(["vvp", str(image), f"+CASE_FILE={CASE_FILE}"], cwd=ROOT,
                               text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    output = simulated.stdout
    if simulated.returncode or "ALL_TESTS_PASS" not in output:
        return False, "simulation failed:\n" + output.strip()
    return True, output.strip()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--variant", choices=("v1", "v2", "v3", "v4", "all"), default="all")
    parser.add_argument("--gen-only", action="store_true", help="generate the manifest and stop")
    args = parser.parse_args()
    count = generate_vectors()
    if args.gen_only:
        return 0
    variants = list(VARIANTS) if args.variant == "all" else [args.variant]
    results: dict[str, tuple[bool, str]] = {}
    for variant in variants:
        ok, detail = run_variant(variant)
        results[variant] = (ok, detail)
        if detail:
            print(f"\n[{variant}] {detail}")
    print("\nVariant summary")
    print("variant  USE_DSP  USE_BRAM  result")
    for variant in variants:
        ok, _ = results[variant]
        dsp, bram = VARIANTS[variant]
        print(f"{variant:<8} {dsp:<8} {bram:<9} {'PASS' if ok else 'FAIL'}")
    print(f"Cases: {count}")
    return 0 if all(ok for ok, _ in results.values()) else 1


if __name__ == "__main__":
    raise SystemExit(main())
