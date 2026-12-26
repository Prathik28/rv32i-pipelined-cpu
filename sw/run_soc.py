#!/usr/bin/env python3
"""The whole SoC with both caches on one AXI port: all programs, random delays, a full-size and a
tiny build, with functional coverage (tb/coverage.vh) added up over every run.
Usage: run_soc.py [N_RANDOM]"""
import glob, os, subprocess, sys
sys.path.insert(0, os.path.dirname(__file__))
import run_icache as ri, run_tests as rt

cover = {}

def build(name, extra):
    rt.SIM = os.path.join(rt.BUILD, name)
    srcs = sorted(glob.glob(f'{rt.ROOT}/rtl/*.v')) + [f'{rt.ROOT}/tb/{f}' for f in ('tb_riscv.v', 'fetch_wait.v', 'axi_stall.v')]
    subprocess.run(['iverilog', '-g2012', f'-I{rt.ROOT}/tb', '-DFETCH_WAIT', '-DICACHE', '-DDCACHE', '-DCOVER',
                    *extra, '-o', rt.SIM] + srcs, check=True)

plain = ri.plain_run

def run_rtl(hexfile, extra=()):
    args = [*extra, *ri.plus, '+maxcycles=1000000']
    res = plain(hexfile, args)
    out = subprocess.run(['vvp', rt.SIM, f'+hex={os.path.relpath(hexfile, rt.ROOT)}', *args],
                         capture_output=True, text=True, cwd=rt.ROOT, timeout=300).stdout.splitlines()
    ri.last['error'] = next((l for l in out if l.startswith('TIMEOUT')), '') if res is None else ''
    for l in out:
        if l.startswith('COV '):
            _, name, n = l.split(); cover[name] = cover.get(name, 0) + int(n)
    return res

rt.run_rtl = run_rtl

def main():
    nrand = int(sys.argv[1]) if len(sys.argv) > 1 else 50
    total = 0
    for title, name, extra in (('full size', 'sim_soc', []),
                               ('tiny caches', 'sim_soc_tiny', ['-DDCACHE_SETS=2', '-DICACHE_LINES=4'])):
        build(name, extra)
        for wait, seed in ((0, 1), (3, 2), (8, 3)):
            ri.plus[:] = [f'+ifwait={wait}', f'+ifseed={seed}']
            fails, n = [], 0
            for tname, text, selfcheck in ri.programs(nrand, wait):
                ok, msg, _ = rt.check(tname, text, selfcheck=selfcheck)
                n += 1
                if not ok: fails.append((tname, ri.last['error'] or msg))
            ri.plus.append('+ierr=30000804')              # a refused refill must trap
            ok, msg, _ = rt.check('fetch_error', open(f'{rt.ROOT}/tb/fetch_error.s').read(), selfcheck=True)
            n += 1
            if not ok: fails.append(('fetch_error', ri.last['error'] or msg))
            print(f'{title}, wait 0..{wait}: {n - len(fails)}/{n} passed')
            for tname, msg in fails[:3]:
                print(f'    {tname}: {msg}')
            total += len(fails)
    holes = [k for k, v in cover.items() if not v]
    print(f'coverage: {len(cover) - len(holes)}/{len(cover)} bins hit')
    for k, v in cover.items():
        print(f'    {k:<28}{v:>9}{"   NEVER HIT" if not v else ""}')
    print('ALL SOC TESTS PASSED' if total == 0 and cover and not holes else f'{total} FAILURES, {len(holes)} coverage holes')
    sys.exit(0 if total == 0 and cover and not holes else 1)

if __name__ == '__main__': main()
