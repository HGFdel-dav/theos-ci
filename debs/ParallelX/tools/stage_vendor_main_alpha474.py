#!/usr/bin/env python3
"""Sign only an exact alpha474 staging copy; verify before atomic replacement."""
import argparse
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
from prepare_vendor_signer import ci_only, verify_tool
from vendor_signature_alpha474 import SOURCE, ROOT, REL, original, verify, sha, require


def regular(path):
    st = path.lstat()
    require(stat.S_ISREG(st.st_mode) and st.st_nlink == 1, 'not a private regular copy')
    return st


def stage(source, destination, tool):
    # Private caller in tests substitutes only the external signer. Production
    # main is macOS-CI-only and rechecks pinned source/binary provenance.
    source, destination = Path(source), Path(destination)
    regular(source); st = regular(destination)
    require(source.resolve() != destination.resolve(), 'cannot sign the original')
    require(not os.path.samefile(source, destination), 'source and staging alias')
    raw = source.read_bytes(); original(raw)
    require(destination.read_bytes() == raw, 'staging is not exact original')
    with tempfile.TemporaryDirectory(prefix='.px-sign-',dir=destination.parent) as tmp:
        work=Path(tmp); req=work/'requirements.bin'; image=work/'ParallelX.dylib'
        req.write_bytes(original(raw)[1]); image.write_bytes(raw); image.chmod(0o755)
        # Fixed Procursus semantics: retain identifier, both algorithms and the
        # original binary requirements. Input has no XML/DER permissions/CMS.
        subprocess.run([str(tool),'-Hsha1','-Hsha256','-s','-Q'+str(req),str(image)],
                       check=True,timeout=90)
        signed = regular(image)
        require(stat.S_IMODE(signed.st_mode) == 0o755, 'signed main mode must be 0755')
        result=verify(raw,image.read_bytes())
        regular(source); now=regular(destination)
        require(source.read_bytes() == raw, 'original changed while signing')
        require((now.st_dev,now.st_ino)==(st.st_dev,st.st_ino) and destination.read_bytes()==raw,
                'staging changed while signing')
        os.replace(image,destination)
    return result


def main():
    ci_only()
    ap=argparse.ArgumentParser();ap.add_argument('--destination',type=Path,required=True);a=ap.parse_args()
    dest=a.destination
    require(dest.resolve().is_relative_to((ROOT/'.theos').resolve()) and
            dest.as_posix().endswith('/'+REL), 'unexpected staging destination')
    require(all(not x.is_symlink() for x in (dest,*dest.parents)), 'symlink staging path')
    tool=Path(os.environ['PX_VENDOR_LDID']); stamp=verify_tool(tool)
    result=stage(SOURCE,dest,tool)
    import json
    result['signer_binary_sha256']=stamp['binary_sha256']
    print('VENDOR_SIGNATURE_ONLY_VERIFIED '+json.dumps(result,sort_keys=True))

if __name__=='__main__':
    main()
