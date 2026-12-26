#!/usr/bin/env python3
"""Build the official riscv-tests (https://github.com/riscv-software-src/riscv-tests) for this core and run
them on the RTL. Usage: run_isa.py <path to riscv-tests checkout> [-D...]   (needs riscv64-elf-gcc and iverilog)
-D options are passed to iverilog, e.g. -DICACHE -DDCACHE to run with the caches."""
import glob, os, shutil, struct, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
BUILD = os.path.join(ROOT, 'build', 'isa')
SUITES = ['rv32ui', 'rv32um', 'rv32ua', 'rv32mi']          # I, M, A, machine mode: what the core implements
# Tests that are expected not to pass, each with the reason. Anything else failing is an error.
EXPECTED_FAIL = {
    'rv32ui-ld_st': 'program is larger than the 4 KiB the core can fetch from',
    'rv32mi-breakpoint': 'needs debug triggers (tselect / tdata), an optional extension this core does not have',
}
PREFIX = next((p for p in ('riscv64-elf-', 'riscv64-unknown-elf-') if shutil.which(p + 'gcc')), None)


def build(tests, src, name):
    elf = os.path.join(BUILD, name + '.elf')
    p = subprocess.run([PREFIX + 'gcc', '-march=rv32ima_zicsr_zifencei', '-mabi=ilp32', '-nostdlib', '-nostartfiles',
                        '-static', '-mcmodel=medany', f'-I{tests}/env/p', f'-I{tests}/isa/macros/scalar',
                        f'-T{ROOT}/sw/isa/link.ld', src, '-o', elf], capture_output=True, text=True)
    if p.returncode:
        return None, p.stderr.strip().splitlines()[-1] if p.stderr else 'compile error'
    binf = os.path.join(BUILD, name + '.bin')
    subprocess.run([PREFIX + 'objcopy', '-O', 'binary', elf, binf], check=True)
    data = open(binf, 'rb').read()
    data += b'\0' * (-len(data) % 4)
    with open(os.path.join(BUILD, name + '.hex'), 'w') as f:
        f.writelines(f'{w:08x}\n' for (w,) in struct.iter_unpack('<I', data))
    syms = subprocess.run([PREFIX + 'nm', elf], capture_output=True, text=True, check=True).stdout
    return next(l.split()[0] for l in syms.splitlines() if l.endswith(' tohost')), None


def main():
    if len(sys.argv) < 2 or not all(a.startswith('-D') for a in sys.argv[2:]) or not PREFIX:
        sys.exit(__doc__)
    tests = os.path.abspath(sys.argv[1])
    os.makedirs(BUILD, exist_ok=True)
    sim = os.path.join(BUILD, 'sim')
    subprocess.run(['iverilog', '-g2012', *sys.argv[2:], '-o', sim] + sorted(glob.glob(f'{ROOT}/rtl/*.v')) + [f'{ROOT}/tb/tb_isa.v'], check=True)
    passed, unexpected, expected = 0, [], []
    for suite in SUITES:
        for src in sorted(glob.glob(f'{tests}/isa/{suite}/*.S')):
            name = f'{suite}-{os.path.basename(src)[:-2]}'
            tohost, err = build(tests, src, name)
            if err:
                result = 'build: ' + err[-120:]
            else:
                out = subprocess.run(['vvp', sim, f'+hex={os.path.relpath(BUILD, ROOT)}/{name}.hex', f'+tohost={tohost}'],
                                     capture_output=True, text=True, cwd=ROOT, timeout=300).stdout
                value = next((l[7:] for l in out.splitlines() if l.startswith('RESULT ')), 'no result')
                result = 'pass' if value == '1' else (f'failed at test case {int(value) >> 1}' if value.isdigit() else value)
            if result == 'pass':
                passed += 1
                if name in EXPECTED_FAIL:
                    unexpected.append((name, 'passed although listed as expected to fail'))
            else:
                (expected if name in EXPECTED_FAIL else unexpected).append((name, result))
            print(f'{name:<28}{result}')
    print(f'\n{passed} passed, {len(expected)} expected failures, {len(unexpected)} unexpected')
    for n, r in unexpected:
        print('  UNEXPECTED', n, r)
    sys.exit(1 if unexpected or not passed else 0)


if __name__ == '__main__':
    main()
