#!/usr/bin/env python3
"""Validate an unsigned device app before packaging it for external re-signing."""
from pathlib import Path
import plistlib
import subprocess
import sys
import zipfile

app = Path(sys.argv[1])

def require(condition, message):
    if not condition:
        raise SystemExit(message)

def executable(bundle):
    info = bundle / 'Info.plist'
    require(info.is_file(), f'Missing bundle plist: {info}')
    with info.open('rb') as handle:
        metadata = plistlib.load(handle)
    name = metadata.get('CFBundleExecutable')
    require(name, f'No executable declared in {info}')
    binary = bundle / name
    require(binary.is_file() and binary.stat().st_size > 0, f'Missing executable: {binary}')
    return binary

require(app.is_dir(), f'Missing app: {app}')
binaries = [executable(app)]
for name in ['MinisShare', 'AgentWidgetExtension', 'MinisFileProvider']:
    binaries.append(executable(app / 'PlugIns' / f'{name}.appex'))
for name in ['FFmpeg', 'libavcodec', 'libavformat', 'libavutil', 'libavfilter', 'libswresample', 'libswscale']:
    binaries.append(executable(app / 'Frameworks' / f'{name}.framework'))
# Include optional package frameworks and Debug's real implementation dylib.
for framework in (app / 'Frameworks').glob('*.framework'):
    binary = executable(framework)
    if binary not in binaries:
        binaries.append(binary)
for binary in app.glob('*.dylib'):
    binaries.append(binary)
require((app / 'RootfsPatch.bundle').is_dir(), 'Missing RootfsPatch.bundle')
rootfs = app / 'alpine-rootfs.zip'
require(rootfs.is_file(), 'Missing embedded Alpine rootfs')
with zipfile.ZipFile(rootfs) as archive:
    require(archive.testzip() is None, 'Corrupt embedded Alpine rootfs')
    names = archive.namelist()
    require('alpine-rootfs/meta.db' in names, 'Rootfs metadata is missing')
    require(any(name.startswith('alpine-rootfs/data/') for name in names), 'Rootfs data tree is missing')

for binary in binaries:
    subprocess.run(['xcrun', 'lipo', '-verify_arch', 'arm64', str(binary)], check=True)
    build = subprocess.check_output(['xcrun', 'vtool', '-show-build', str(binary)], text=True)
    require('platform IOS' in build and 'IOSSIMULATOR' not in build,
            f'Expected iOS device platform: {binary}\n{build}')
    dependencies = subprocess.check_output(['xcrun', 'otool', '-L', str(binary)], text=True).splitlines()[1:]
    for line in dependencies:
        dependency = line.strip().split(' (', 1)[0]
        require(dependency.startswith(('@rpath/', '@loader_path/', '@executable_path/', '/System/Library/', '/usr/lib/')),
                f'Non-device dynamic dependency in {binary}: {dependency}')
print(f'Validated unsigned arm64 device app, {len(binaries)} Mach-O binaries, three extensions and rootfs.')
print('Installation still requires compatible provisioning, entitlements and signing of all nested code.')
