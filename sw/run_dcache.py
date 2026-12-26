#!/usr/bin/env python3
"""Run the tests with the data cache, alone and together with the instruction cache.
Usage: run_dcache.py [N_RANDOM]
"Tiny" builds have 2 sets (64 bytes), so dirty lines are written back all the time."""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
import run_icache as ri, run_tests as rt

def run_all(nrand, wait, seed):
    ri.plus[:] = [f'+ifwait={wait}', f'+ifseed={seed}']
    fails, cyc, ins, acc, miss, wb, n = [], 0, 0, 0, 0, 0, 0
    for name, text, selfcheck in ri.programs(nrand, wait):
        ok, msg, perf = rt.check(name, text, selfcheck=selfcheck)
        n += 1
        if not ok: fails.append((name, ri.last['error'] or msg))
        if perf and not selfcheck:
            cyc += perf[0]; ins += perf[1]
            if ri.last['dcache']:
                a, m, w = ri.last['dcache']; acc += a; miss += m; wb += w
    print(f'  wait 0..{wait}: {n - len(fails)}/{n} passed', end='')
    if acc: print(f', data hit rate {100 * (1 - miss / acc):.1f}%, {wb} write-backs', end='')
    print(f', CPI {cyc / ins:.2f}' if ins else '')
    for name, msg in fails[:3]:
        print(f'    {name}: {msg}')
    return len(fails)

def main():
    nrand = int(sys.argv[1]) if len(sys.argv) > 1 else 50
    total = 0
    d, i = ['-DFETCH_WAIT', '-DDCACHE'], '-DICACHE'
    for title, name, defs in (('data cache', 'sim_dc', d),
                              ('tiny data cache', 'sim_dc2', d + ['-DDCACHE_SETS=2']),
                              ('both caches', 'sim_both', d + [i]),
                              ('both caches, tiny', 'sim_both2', d + [i, '-DDCACHE_SETS=2', '-DICACHE_LINES=4'])):
        print(title)
        ri.build(name, defs)
        for wait, seed in ((0, 1), (3, 2), (8, 3)):
            total += run_all(nrand, wait, seed)
    print('ALL DATA CACHE TESTS PASSED' if total == 0 else f'{total} FAILURES')
    sys.exit(1 if total else 0)

if __name__ == '__main__': main()
