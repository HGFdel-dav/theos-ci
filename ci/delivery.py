#!/usr/bin/env python3
"""Finish the Linux cross-check; never install or invoke package content."""
from pathlib import Path
import json, os, stat, sys, zipfile, shutil
from verify import git, validate, sha
from verify_package import EXPECTED_FILES, BINARY_PATHS, require, _parse_control


def source_zip(root, files, path):
    # Stable bytes, permissions and order across runners (independent of zlib).
    validate(root, files)
    with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_STORED) as z:
        for n in files:
            p=root/n
            item=zipfile.ZipInfo(n,(2026,12,14,0,0,0))
            item.create_system=3
            item.external_attr=(stat.S_IFREG|stat.S_IMODE(p.stat().st_mode))<<16
            z.writestr(item,p.read_bytes())
    with zipfile.ZipFile(path) as z:
        require(z.testzip() is None and z.namelist()==files,'source ZIP CRC or file list')
        for item in z.infolist():
            p=root/item.filename
            require(z.read(item)==p.read_bytes() and (item.external_attr>>16)&0o777==stat.S_IMODE(p.stat().st_mode),'source ZIP content/mode')


def check_payload(root, control, receipt):
    listed={m['path']:m for m in receipt['payload_members'] if m['kind']=='file'}
    require(set(listed)==set(EXPECTED_FILES),'receipt file list')
    actual=set()
    for p in root.rglob('*'):
        require(not p.is_symlink() and (p.is_file() or p.is_dir()),'unexpected link/special member')
        if p.is_dir(): continue
        n=p.relative_to(root).as_posix()
        require(n in listed and sha(p)==listed[n]['sha256'],'dpkg byte mismatch: '+n)
        require(stat.S_IMODE(p.stat().st_mode)==EXPECTED_FILES[n],'dpkg mode mismatch: '+n)
        actual.add(n)
    require(actual==set(listed),'incomplete dpkg extraction')
    require(all(p.is_file() and not p.is_symlink() and p.name in {'control','md5sums'} for p in control.iterdir()),'unexpected maintainer action')
    require(_parse_control((control/'control').read_bytes())==receipt['package']['fields'],'control mismatch')


def deliver(deb):
    require(os.getenv('GITHUB_ACTIONS')=='true' and sys.platform=='linux','Linux CI only')
    audit=Path('ci-out'); transfer=Path('transfer'); dest=Path('delivery')
    receipt=json.loads((audit/'independent/VERIFICATION.json').read_bytes())
    source=json.loads((audit/'SOURCE.json').read_bytes()); build=json.loads((transfer/'BUILD.json').read_bytes())
    require(source['commit']==build['commit']==git('rev-parse','HEAD')==os.environ['GITHUB_SHA'],'commit binding')
    require(build['runtime_compiled'] is True and build['user_default_enabled'] is False and build['host']=='com.apple.mobilenotes','trial policy')
    require(build['sha256']==sha(deb)==receipt['package']['sha256'],'digest mismatch')
    require([i['file'] for i in build['images']]==list(BINARY_PATHS) and [i['sha256'] for i in build['images']]==[i['sha256'] for i in receipt['binaries']],'different images')
    check_payload(audit/'payload',audit/'debian',receipt)
    dest.mkdir()
    source_zip(Path.cwd(),git('ls-files').splitlines(),dest/'KeyboardUnifier-0.1.6-Source.zip')
    for p in (deb, transfer/'SOURCE.json',transfer/'BUILD.json',audit/'independent/VERIFICATION.json',audit/'contents.txt',audit/'control.txt'):
        shutil.copyfile(p,dest/p.name)
        require(sha(p)==sha(dest/p.name),'delivery copy mismatch')
    (dest/'RESULT.md').write_text(f'''# 统一键盘增强 0.1.6 · 备忘录诊断版

源提交 `{source['commit']}`，RootHide arm64e，iOS 15.5。包 SHA256 `{sha(deb)}`。

两个节点独立核对包内容，已比对实际解包的九个文件、设置资源、依赖、二进制架构与签名代码页。没有安装或卸载脚本。签名页校验不代表系统信任或真机加载成功。

在“设置 → 统一键盘增强”开启总开关和副字符开关，使用备忘录中的空白笔记、系统英文或简体拼音 26 键键盘试用。默认关闭。只在宿主和接口符合时尝试启用；不承诺所有手势、外观和触感已生效。若输入异常，关闭总开关、结束备忘录进程再打开；必要时通过包管理器仅卸载本测试包。

未真机验证，未安装、未注销或重启。不替代原三款插件：原生词库合并/加载、云候选接入、部分外观、旧设置迁移及全局使用均不在本测试包交付范围。
''',encoding='utf-8')
    print('PASS independently unpacked payload and source-bound test DEB; no installation')

if __name__=='__main__':
    deliver(Path(sys.argv[1]))
