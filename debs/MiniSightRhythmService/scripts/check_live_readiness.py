#!/usr/bin/env python3
"""Build admission is not release/device acceptance. Never installs or loads code.
An approved CI can compile an auditable test artifact before device acceptance;
release remains closed until that separately recorded acceptance exists.
"""
from pathlib import Path
import argparse
import json
import os
import sys


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--purpose', choices=['build', 'release'], default='release')
    p.add_argument('--service', type=Path, default=Path(__file__).resolve().parents[1])
    a = p.parse_args()
    result = {
        'status': 'BLOCKED_UNPROVEN_BORROWED_BUFFER_LIFETIME',
        'purpose': a.purpose, 'build_allowed': False, 'release_allowed': False,
        'native_AU_validated': False, 'device_validated': False,
        'required_before_device_acceptance': [
            'native AudioUnit callback coverage and concurrent cleanup/format-change evidence',
            'actual PCM/FFT/client capture and host audio non-interference',
        ],
    }
    if a.purpose != 'build':
        result['reason'] = 'Release/device acceptance remains separate from compilation.'
        print(json.dumps(result, sort_keys=True)); return 2
    if os.environ.get('CI') != 'true' or os.environ.get('MINISIGHT_RHYTHM_CI_BUILD_APPROVED') != '1':
        result['status'] = 'BLOCKED_BUILD_NOT_AUTHORIZED'
        print(json.dumps(result, sort_keys=True)); return 2
    s = a.service.resolve()
    sys.path.insert(0, str(s/'scripts'))
    try:
        from check_manifest import verify
        from check_contract import check_render_contract, check_snapshot_identity, check_epoch_chain
        m = verify(s)
        t = (s/'Tweak.cpp').read_text(); c = (s/'CaptureEngine.cpp').read_text()
        h = (s/'ServerInternal.h').read_text(); r = (s/'CaptureObservationRegistry.h').read_text()
        check_render_contract(t, c)
        check_snapshot_identity(t, r, c, h)
        check_epoch_chain(c, (s/'FeatureAnalyzer.cpp').read_text(), (s/'FeatureServer.cpp').read_text(), h)
        result.update(status='APPROVED_CI_TEST_BUILD_ADMITTED', build_allowed=True,
                      manifest_files=m['count'], artifact_purpose='compile_and_package_audit_then_user_test',
                      reason='Current ownership/epoch source checks passed. This permits compilation only, not installation or a claim of native safety.')
    except (AssertionError, OSError, ValueError, ImportError) as error:
        result.update(status='BLOCKED_BUILD_SOURCE_CONTRACT', reason=str(error))
        print(json.dumps(result, sort_keys=True)); return 2
    print(json.dumps(result, sort_keys=True)); return 0


if __name__ == '__main__':
    raise SystemExit(main())
