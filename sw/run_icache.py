#!/usr/bin/env python3
"""Run the tests with the instruction cache, then compare CPI with and without it.
Usage: run_icache.py [N_RANDOM]
The cache is also built with only 4 lines, so that lines are replaced all the time."""
import glob, os, subprocess, sys
sys.path.insert(0, os.path.dirname(__file__))
import run_tests as rt, gen_random

plus, defines, last = [], [], {}
plain_run = rt.run_rtl

def build(name, defs):
    rt.SIM = os.path.join(rt.BUILD, name)
    srcs = sorted(glob.glob(f'{rt.ROOT}/rtl/*.v')) + [f'{rt.ROOT}/tb/tb_riscv.v', f'{rt.ROOT}/tb/fetch_wait.v', f'{rt.ROOT}/tb/axi_stall.v']
    subprocess.run(['iverilog', '-g2012', *defs, '-o', rt.SIM] + srcs, check=True)

def run_rtl(hexfile, extra=()):
    args = [*extra, *plus, '+maxcycles=1000000']
    res = plain_run(hexfile, args)
    out = subprocess.run(['vvp', rt.SIM, f'+hex={os.path.relpath(hexfile, rt.ROOT)}', *args],
                         capture_output=True, text=True, cwd=rt.ROOT, timeout=300).stdout.splitlines()
    last['error'] = next((l for l in out if l.startswith(('FETCH', 'TIMEOUT'))), '') if res is None else ''
    last['cache'] = next((tuple(map(int, l.split()[1:])) for l in out if l.startswith('ICACHE ')), None)
    last['dcache'] = next((tuple(map(int, l.split()[1:])) for l in out if l.startswith('DCACHE ')), None)
    return res

rt.run_rtl = run_rtl

def programs(nrand, wait):
    for f in sorted(glob.glob(f'{rt.ROOT}/tests/*.s')):
        name, text = os.path.basename(f)[:-2], open(f).read()
        text = text.replace('# PERF', '# (perf)')       # limits assume there is no cache
        if name == 'sc_irq_timer':                      # 60 cycles is too short with misses
            text = text.replace(', 60\n', ', 600\n')
        yield name, text, name.startswith('sc_')
    for s in range(nrand):
        yield f'rand_{s}', gen_random.gen(s), False

def run_all(title, nrand, wait, seed):
    """Returns (failures, cycles, instructions, fetches, misses) over all programs."""
    plus[:] = [f'+ifwait={wait}', f'+ifseed={seed}']
    fails, cyc, ins, fetches, misses, n = [], 0, 0, 0, 0, 0
    for name, text, selfcheck in programs(nrand, wait):
        ok, msg, perf = rt.check(name, text, selfcheck=selfcheck)
        n += 1
        if not ok: fails.append((name, last['error'] or msg))
        if perf and not selfcheck: cyc += perf[0]; ins += perf[1]
        if last['cache'] and not selfcheck: fetches += last['cache'][0]; misses += last['cache'][1]
    if '2 KiB' in title or '64 byte' in title:      # a refused refill must trap
        plus.append('+ierr=30000804')
        ok, msg, _ = rt.check('fetch_error', open(f'{rt.ROOT}/tb/fetch_error.s').read(), selfcheck=True)
        n += 1
        if not ok: fails.append(('fetch_error', last['error'] or msg))
    print(f'  wait 0..{wait}: {n - len(fails)}/{n} passed', end='')
    if fetches: print(f', hit rate {100 * (1 - misses / fetches):.1f}%', end='')
    print(f', CPI {cyc / ins:.2f}' if ins else '')
    for name, msg in fails[:3]:
        print(f'    {name}: {msg}')
    return len(fails)

def main():
    nrand = int(sys.argv[1]) if len(sys.argv) > 1 else 50
    total = 0
    for title, name, defs in (('no cache (for comparison)', 'sim_nocache', ['-DFETCH_WAIT']),
                              ('2 KiB cache', 'sim_icache', ['-DFETCH_WAIT', '-DICACHE']),
                              ('64 byte cache', 'sim_icache4', ['-DFETCH_WAIT', '-DICACHE', '-DICACHE_LINES=4'])):
        print(title)
        build(name, defs)
        for wait, seed in ((0, 1), (3, 2), (8, 3)):
            total += run_all(title, nrand, wait, seed)
    print('ALL CACHE TESTS PASSED' if total == 0 else f'{total} FAILURES')
    sys.exit(1 if total else 0)

if __name__ == '__main__': main()
