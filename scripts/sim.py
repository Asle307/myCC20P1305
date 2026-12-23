#!/usr/bin/env python3

import argparse
import json
from pathlib import Path
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[1]
BENCH = ROOT / 'dv/tb_aead.v'
RTL = ROOT / 'rtl'

# Mục RFC → số byte AAD và phần tải. Mã HPKE gồm cả số thứ tự.
RFC_SECTIONS = {
    8439: {'2.8.2': (12, 114), 'A.5': (12, 265)},
    9180: {f'A.{section}.{mode}.1#{seq}': (len(f'Count-{seq}'), 29)
           for section in (2, 5) for mode in range(1, 5) for seq in (0, 1, 2, 4, 255, 256)},
}
RFC_PATHS = {num: ROOT / f'dv/vectors/rfc{num}.json' for num in RFC_SECTIONS}
RFC_CASE_COUNT = 2 * sum(map(len, RFC_SECTIONS.values()))


# Mô hình RFC 8439 chỉ dùng cho vector công khai, không bảo đảm thời gian hằng.
def chacha_block(key, nonce, counter):
    state = struct.unpack('<12I', b'expand 32-byte k' + key) + (counter,) + struct.unpack('<3I', nonce)
    x = list(state)
    mask = 0xffffffff
    for _ in range(10):
        for step in (0, 1):  # Vòng cột trước, vòng chéo sau.
            for i in range(4):
                a, b, c, d = (4 * row + (i + step * row) % 4 for row in range(4))
                for shift in (16, 12, 8, 7):
                    x[a] = (x[a] + x[b]) & mask
                    v = x[d] ^ x[a]
                    x[d] = ((v << shift) | (v >> (32 - shift))) & mask
                    a, b, c, d = c, d, a, b
    return struct.pack('<16I', *((u + v) & mask for u, v in zip(state, x)))


def chacha_xor(key, nonce, data):
    stream = b''.join(chacha_block(key, nonce, i // 64 + 1) for i in range(0, len(data), 64))
    return bytes(a ^ b for a, b in zip(data, stream))


def aead_tag(key, nonce, aad, ciphertext):
    otk = chacha_block(key, nonce, 0)
    r = int.from_bytes(otk[:16], 'little') & 0x0ffffffc0ffffffc0ffffffc0fffffff
    s = int.from_bytes(otk[16:32], 'little')
    mac = aad + bytes(-len(aad) % 16) + ciphertext + bytes(-len(ciphertext) % 16)
    mac += struct.pack('<QQ', len(aad), len(ciphertext))
    h = 0
    for i in range(0, len(mac), 16):
        n = int.from_bytes(mac[i:i+16] + b'\x01', 'little')
        h = (h + n) * r % (2**130 - 5)
    return ((h + s) % 2**128).to_bytes(16, 'little')


def rfc_vectors():
    fields = ('key', 'nonce', 'aad', 'plaintext', 'ciphertext', 'tag')
    for num in RFC_PATHS:
        rows = json.loads(RFC_PATHS[num].read_bytes())['aead']
        if [row['id'] for row in rows] != [f'RFC{num}-{ref}' for ref in RFC_SECTIONS[num]]:
            raise ValueError(f'Incomplete or unexpected RFC {num} AEAD vectors')
        for row, (aad_len, length) in zip(rows, RFC_SECTIONS[num].values()):
            v = {name: bytes.fromhex(row[name]) for name in fields}
            if tuple(map(len, v.values())) != (32, 12, aad_len, length, length, 16):
                raise ValueError(f"Invalid lengths for {row['id']}")
            ct = chacha_xor(v['key'], v['nonce'], v['plaintext'])
            tag = aead_tag(v['key'], v['nonce'], v['aad'], ct)
            if (ct, tag) != (v['ciphertext'], v['tag']):
                raise ValueError(f"Known-answer mismatch for {row['id']}")
            yield row['id'], v


def rfc_cases():
    suite, ids = [], []
    for section, v in rfc_vectors():
        key, nonce, aad = v['key'], v['nonce'], v['aad']
        msg, ct, tag = v['plaintext'], v['ciphertext'], v['tag']
        if chacha_xor(key, nonce, ct) != msg:
            raise ValueError(f'Decryption mismatch: {section}')
        # Gói 114 byte có tám beat, đủ để đo nhịp ngay trong testbench.
        measure = section == 'RFC8439-2.8.2'
        suite.append((0, 1, False, measure, key, nonce, aad, msg, ct, bytes(16), tag))
        suite.append((1, 1, True, False, key, nonce, aad, ct, msg, tag, bytes(16)))
        ids.extend([section, section])
    return suite, ids


def beats(data, pad):
    return [data[i:i+16].ljust(16, pad) for i in range(0, len(data), 16)]


def write_vectors(path, suite):
    with path.open('w', encoding='ascii') as out:
        print(len(suite), file=out)
        for dec, ok, stall, measure, key, nonce, aad, src, dst, supplied, tag in suite:
            print(dec, ok, int(stall), int(measure), len(aad), len(src), file=out)
            # Đặt byte thừa khác 0 để phát hiện lỗi đưa chúng vào phép xác thực.
            words = [key, nonce, supplied, tag] + beats(aad, b'\xa5') + beats(src, b'\x5a')
            for word in words + beats(dst, b'\0'):
                print(word[::-1].hex(), file=out)
    return len(suite)


def write_headers():
    vectors = dict(rfc_vectors())
    out = ROOT / 'build/vectors'
    out.mkdir(parents=True, exist_ok=True)
    with (out / 'rfc_aead.h').open('w', encoding='ascii') as c:
        print('#ifndef RFC_AEAD_H\n#define RFC_AEAD_H\n#include <stdint.h>\n', file=c)
        print('static const struct rfc_vector {\n    unsigned aad_len, msg_len;', file=c)
        for field in vectors['RFC8439-2.8.2']:
            size = max(len(v[field]) for v in vectors.values())
            print(f'    uint8_t {field}[{size}];', file=c)
        print('} rfc_vectors[] = {', file=c)
        for section, v in vectors.items():
            print(f'    // {section}', file=c)
            print(f"    {{ .aad_len = {len(v['aad'])}, .msg_len = {len(v['plaintext'])},", file=c)
            for name, data in v.items():
                print(f'        .{name} = {{', file=c)
                for i in range(0, len(data), 16):
                    print('            ' + ', '.join(f'0x{x:02x}' for x in data[i:i+16]) + ',', file=c)
                print('        },', file=c)
            print('    },', file=c)
        print('};\n#endif', file=c)

    # Byte thấp nhất là lane 0 của AXI. Chỉ đệm 0 cho beat dữ liệu DMA.
    with (out / 'rfc8439.vh').open('w', encoding='ascii') as vh:
        for prefix, ref in [('LP_282', 'RFC8439-2.8.2'), ('LP_A5', 'RFC8439-A.5')]:
            v = vectors[ref]
            print(f"    localparam [31:0] {prefix}_MSG_LEN = 32'd{len(v['plaintext'])};", file=vh)
            for name, data in v.items():
                if name in ('aad', 'plaintext', 'ciphertext'):
                    data = b''.join(beats(data, b'\0'))
                width = len(data) * 8
                value = data[::-1].hex('_', 4)
                print(f"    localparam [{width-1}:0] {prefix}_{name.upper()} = {width}'h{value};", file=vh)
    print(f'{len(vectors)} AEAD vectors verified; wrote rfc_aead.h and rfc8439.vh to {out}')


def vivado_project(work):
    # Chạy từ build/sim/vivado để đường dẫn không phụ thuộc thư mục gọi.
    setup = """
set root [file normalize ../../..]
create_project -force aead_wave ./project -part xck26-sfvc784-2LV-c
add_files -norecurse [glob $root/rtl/*/*.v]
set sim [get_filesets sim_1]
add_files -fileset sim_1 -norecurse [list $root/dv/tb_aead.v vectors.txt $root/dv/waves/aead.wcfg]
set_property file_type {Data Files} [get_files vectors.txt]
set_property top tb_aead $sim
set_property xsim.simulate.runtime all $sim
update_compile_order -fileset sim_1
close_project
"""
    command = 'if {[catch {' + setup + '} reason]} {puts stderr $reason; exit 1}\nexit\n'
    subprocess.run(['vivado-25', '-mode', 'tcl', '-nojournal'], input=command,
                   cwd=work, text=True, check=True)
    print(f'Run: (cd build/sim/vivado && vivado-25 -nojournal -nolog project/aead_wave.xpr)')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('target', choices=('rfc', 'vectors', 'selftest', 'wave', 'trace', 'vivado'), nargs='?', default='rfc')
    target = parser.parse_args().target
    selftest = target == 'selftest'
    if target == 'vectors':
        write_headers()
        return
    work = ROOT / 'build/sim' / target
    work.mkdir(parents=True, exist_ok=True)
    suite, ids = rfc_cases()
    if target in ('wave', 'trace'):
        index = ids.index('RFC8439-2.8.2')
        encrypt, decrypt = suite[index:index+2]
        suite = [encrypt]
        if target == 'trace':
            # Giải mã lại, chỉ đảo bit 0 của thẻ đầu vào.
            _, _, stress, measure, key, nonce, aad, ct, pt, tag, result = decrypt
            bad_tag = bytes([tag[0] ^ 1]) + tag[1:]
            suite += [decrypt, (1, 0, stress, measure, key, nonce, aad, ct, pt, bad_tag, result)]
        ids = [ids[index]] * len(suite)
    print(f"RTL inputs: {len(suite)} AEAD cases")
    count = write_vectors(work / 'vectors.txt', suite)
    sources = sorted(RTL.glob('*/*.v'))
    if not selftest and not sources:
        raise SystemExit(f'No RTL for {target}')
    if target == 'vivado':
        vivado_project(work)
        return
    args = ['-DTB_SELFTEST'] if selftest else sources
    if target in ('wave', 'trace'):
        args = ['-DTB_WAVE', *sources]
    subprocess.run(['iverilog', '-g2001', '-Wall', '-s', BENCH.stem, '-o', 'sim.vvp',
                    BENCH, *args], cwd=work, check=True)

    def run(*opts):
        return subprocess.run(['vvp', '-n', 'sim.vvp', *opts], cwd=work, check=True,
                              text=True, stdout=subprocess.PIPE, timeout=180).stdout

    log = run()
    marker = 'TB_SELFTEST_OK' if selftest else 'AEAD_PASS'
    if 'FAIL' in log or f'{marker} cases={count}' not in log.splitlines():
        print(log, end='')
        if ' case=' in log:
            index = int(log.split(' case=', 1)[1].split()[0])
            if 0 <= index < count:
                raise SystemExit(f'RFC failed: {ids[index]} decrypt={suite[index][0]}')
        raise SystemExit('Missing clean completion marker')
    metrics = [line.split() for line in log.splitlines() if line.startswith('METRIC ')]
    expected_cadence = 4 if selftest else 5
    if (len(metrics) != 1 or metrics[0][1:3] != ['114', '0'] or
            float(metrics[0][4]) != expected_cadence):
        raise SystemExit(f'Expected {expected_cadence} cycles per beat on RFC 8439 §2.8.2')
    if target in ('wave', 'trace'):
        print(f'RFC 8439 §2.8.2: {work / "aead.vcd"}')
    elif not selftest:
        for num in RFC_SECTIONS:
            cases = sum(section.startswith(f'RFC{num}-') for section in ids)
            print(f'RFC {num} AEAD  PASS  {cases}/{cases}')
        print(f'TOTAL          PASS  {count}/{count}')
    print(f'{marker} cases={count}')
    if selftest:
        for fault in ('data', 'tag', 'auth', 'stall', 'timeout', 'hold_result'):
            result = run('+' + fault)
            reason = 'tag_stall' if fault == 'hold_result' else fault
            if f'FAIL {reason} ' not in result or marker in result:
                raise SystemExit(f'Checker missed {fault}: {result}')
        print('Checker rejected 6 injected errors. No DUT was simulated.')


if __name__ == '__main__':
    main()
