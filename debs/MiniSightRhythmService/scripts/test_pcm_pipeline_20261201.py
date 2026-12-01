#!/usr/bin/env python3
"""Compatibility entry for the current caller-owned PCM observation suite.
The former post-render notification implementation is no longer production code.
All lifecycle, format/copy/drain/DSP/send and 20 bounds scenarios now execute the
current production bodies via the maintained observation suite, without Apple
runtime, microphone, sockets, device actions or a silent platform skip.
"""
from test_pcm_observation_20261201 import main

if __name__ == '__main__':
    raise SystemExit(main())
