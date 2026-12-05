#!/usr/bin/env python3
"""Generate DMA vectors and run unit plus 0-BRAM DSP/no-DSP simulations."""

from __future__ import annotations

import argparse
import subprocess
from pathlib import Path
import random
from dataclasses import dataclass

from cryptography.hazmat.primitives.ciphers import Cipher, algorithms
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305


ROOT = Path(__file__).resolve().parent.parent
VECTOR_DIR = ROOT / "dv" / "vectors" / "dma_suite"
CASE_FILE = VECTOR_DIR / "dma_cases.txt"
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



RTL_FILES = [
    *sorted((ROOT / "rtl/chacha20").glob("*.v")),
    *sorted((ROOT / "rtl/poly1305").glob("*.v")),
    *sorted((ROOT / "rtl/aead").glob("*.v")),
    *sorted((ROOT / "rtl/top").glob("*.v")),
    ROOT / "dv/common/xilinx_sim_prims.v",
]
UNIT_TESTS = {
    "tb_chacha20": ("dv/chacha20/tb_chacha20.v", "TB_CHACHA20_PASS"),
    "tb_poly1305": ("dv/poly1305/tb_poly1305.v", "TB_POLY1305_PASS"),
    "tb_aead_engine": ("dv/aead/tb_aead_engine.v", "TB_AEAD_ENGINE_PASS"),
}


def run_testbench(top: str, bench: Path, image: Path, marker: str,
                  parameters: tuple[str, ...] = (), plusargs: tuple[str, ...] = ()) -> tuple[bool, str]:
    command = ["iverilog", "-g2001", "-Wall", "-s", top, *parameters,
               "-o", str(image), *map(str, RTL_FILES), str(bench)]
    compiled = subprocess.run(command, cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if compiled.returncode:
        return False, "compile failed:\n" + compiled.stdout.strip()
    simulated = subprocess.run(["vvp", str(image), *plusargs], cwd=ROOT, text=True,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return simulated.returncode == 0 and marker in simulated.stdout, simulated.stdout.strip()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--variant", choices=("dsp", "nodsp", "all"), default="all")
    parser.add_argument("--skip-unit", action="store_true")
    parser.add_argument("--gen-only", action="store_true")
    args = parser.parse_args()
    VECTOR_DIR.mkdir(parents=True, exist_ok=True)
    build_dir = VECTOR_DIR / "build"
    build_dir.mkdir(parents=True, exist_ok=True)
    failed = False
    try:
        if not args.skip_unit:
            for top, (bench_name, marker) in UNIT_TESTS.items():
                image = build_dir / f"{top}.vvp"
                ok, output = run_testbench(top, ROOT / bench_name, image, marker)
                print(f"[{top}] {'PASS' if ok else 'FAIL'}")
                if not ok:
                    print(output)
                    failed = True
                image.unlink(missing_ok=True)
        count = generate_vectors()
        if args.gen_only:
            return 1 if failed else 0
        variants = ("dsp", "nodsp") if args.variant == "all" else (args.variant,)
        for variant in variants:
            dsp = 1 if variant == "dsp" else 0
            image = build_dir / f"{variant}.vvp"
            ok, output = run_testbench(
                "tb_aead_dma", ROOT / "dv/top/tb_aead_dma.v", image, "ALL_TESTS_PASS",
                (f"-Ptb_aead_dma.USE_DSP={dsp}",), (f"+CASE_FILE={CASE_FILE}",))
            print(f"\n[{variant} USE_DSP={dsp} USE_BRAM=0] {'PASS' if ok else 'FAIL'}")
            if not ok:
                print(output)
                failed = True
            for line in output.splitlines():
                if line.startswith("CASE ") and "cyc_per_16b=" in line:
                    print(line)
            print(f"Cases expected: {count}")
            image.unlink(missing_ok=True)
        return 1 if failed else 0
    finally:
        for image in build_dir.glob("*.vvp"):
            image.unlink(missing_ok=True)


if __name__ == "__main__":
    raise SystemExit(main())
