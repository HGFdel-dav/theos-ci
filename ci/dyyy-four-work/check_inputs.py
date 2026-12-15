#!/usr/bin/env python3
"""41.1.22 fixed-parent gate. Committed remains default; local must be explicit."""
import pathlib,sys
sys.dont_write_bytecode=True
ROOT=pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'ci/dyyy-preview-diagnostic-gate'))
from inputs28 import *
if __name__=='__main__':
    try:main()
    except (OSError,ValueError,subprocess.SubprocessError) as e:sys.exit('EXACT_INPUTS_REFUSED: '+str(e))
