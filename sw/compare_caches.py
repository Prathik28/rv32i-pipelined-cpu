#!/usr/bin/env python3
"""CPI of a few directed tests with no cache, each cache alone and both, with the same kind of
random delay (0, 0..3 and 0..8 cycles) on every memory handshake, instruction and data alike."""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
import run_icache as ri, run_tests as rt

setups = (('no cache', 'cmp_none', ['-DDATA_WAIT']),
          ('instruction cache', 'cmp_i', ['-DDATA_WAIT', '-DICACHE']),
          ('data cache', 'cmp_d', ['-DDCACHE']),
          ('both caches', 'cmp_both', ['-DICACHE', '-DDCACHE']))
tests = ('05_memory', '06_fibonacci', '07_bubble_sort', '12_branch_predict')

bad = 0
print(f'{"setup":<19}{"test":<20}{"none":>6}{"0..3":>7}{"0..8":>7}')
for title, name, defs in setups:
    ri.build(name, ['-DFETCH_WAIT', *defs])
    for t in tests:
        row = []
        for wait in (0, 3, 8):
            ri.plus[:] = [f'+ifwait={wait}', '+ifseed=2']
            ok, _, p = rt.check(t, open(f'{rt.ROOT}/tests/{t}.s').read().replace('# PERF', '# (perf)'))
            bad += not ok
            row.append(f'{p[0] / p[1]:.2f}' if ok else 'FAIL')
        print(f'{title:<19}{t:<20}{row[0]:>6}{row[1]:>7}{row[2]:>7}')
sys.exit(1 if bad else 0)
