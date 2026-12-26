#!/usr/bin/env python3
"""Run the normal tests with random instruction-fetch wait states (stage 1).
Usage: run_fetch.py [N_RANDOM]
With 0 wait states the cycle limits in the tests still apply; with more they are ignored."""
import glob, os, subprocess, sys
sys.path.insert(0, os.path.dirname(__file__))
import run_tests as rt, gen_random

SIM = os.path.join(rt.BUILD, 'sim_fetch')
plus = []
last_error = ''

def build_rtl():
    srcs = sorted(glob.glob(f'{rt.ROOT}/rtl/*.v')) + [f'{rt.ROOT}/tb/tb_riscv.v', f'{rt.ROOT}/tb/fetch_wait.v',
                                                    f'{rt.ROOT}/tb/axi_stall.v']
    subprocess.run(['iverilog', '-g2012', '-DFETCH_WAIT', '-o', SIM] + srcs, check=True)

plain_run = rt.run_rtl

def run_rtl(hexfile, extra=()):
    global last_error
    args = [*extra, *plus, '+maxcycles=1000000']
    res = plain_run(hexfile, args)
    last_error = ''
    if res is None:                      # run again to fetch the checker's message
        out = subprocess.run(['vvp', SIM, f'+hex={os.path.relpath(hexfile, rt.ROOT)}', *args],
                             capture_output=True, text=True, cwd=rt.ROOT, timeout=300).stdout
        last_error = next((l for l in out.splitlines() if l.startswith(('FETCH', 'TIMEOUT'))), '')
    return res

rt.SIM, rt.run_rtl = SIM, run_rtl

def main():
    nrand = int(sys.argv[1]) if len(sys.argv) > 1 else 50
    build_rtl()
    total = 0
    for wait, seed in ((0, 1), (1, 1), (3, 2), (8, 3)):
        plus[:] = [f'+ifwait={wait}', f'+ifseed={seed}']
        tests = []
        for f in sorted(glob.glob(f'{rt.ROOT}/tests/*.s')):
            name = os.path.basename(f)[:-2]
            text = open(f).read()
            if wait:
                text = text.replace('# PERF', '# (perf)')
                if name == 'sc_irq_timer':   # 60 cycles is too short to make progress with slow fetch
                    text = text.replace(', 60\n', ', 600\n')
            tests.append((name, text, name.startswith('sc_')))
        tests += [(f'rand_{s}', gen_random.gen(s), False) for s in range(nrand)]
        fails = []
        for name, text, selfcheck in tests:
            ok, msg, _ = rt.check(name, text, selfcheck=selfcheck)
            if not ok:
                fails.append((name, last_error or msg))
                if os.environ.get('FAILFAST'): break
        total += len(fails)
        print(f'wait 0..{wait}: {len(tests) - len(fails)}/{len(tests)} passed' if not (fails and os.environ.get('FAILFAST'))
              else f'wait 0..{wait}: stopped at first failure')
        for name, msg in fails[:3]:
            print(f'    {name}: {msg}')
    print('ALL FETCH TESTS PASSED' if total == 0 else f'{total} FAILURES')
    sys.exit(1 if total else 0)

if __name__ == '__main__': main()
