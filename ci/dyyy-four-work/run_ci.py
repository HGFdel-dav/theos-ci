#!/usr/bin/env python3
"""41.1.21 entry; prior full runner is restored byte-for-byte from db92c41."""
import pathlib, subprocess, sys
sys.dont_write_bytecode=True
ROOT=pathlib.Path(__file__).resolve().parents[2]
def main():
    driver=ROOT/'ci/dyyy-rotation-diagnostic/run_ci.py'
    if not driver.is_file():
        print('REQUIRED_DIAGNOSTIC_CI_ENTRY_UNAVAILABLE',file=sys.stderr);return 1
    return subprocess.call([sys.executable,'-S',str(driver),*sys.argv[1:]])
if __name__=='__main__':sys.exit(main())
