#!/usr/bin/env python3
"""Select an installed Xcode by its actual device SDK, not a guessed path."""
from pathlib import Path
import os
import subprocess
import sys

candidates = list(Path('/Applications').glob('Xcode*.app/Contents/Developer'))
default = subprocess.check_output(['xcode-select', '-p'], text=True).strip()
candidates.append(Path(default))
compatible = []
for directory in sorted(set(candidates)):
    env = dict(os.environ, DEVELOPER_DIR=str(directory))
    result = subprocess.run(['xcrun', '--sdk', 'iphoneos', '--show-sdk-version'], env=env,
                            text=True, capture_output=True)
    if result.returncode:
        print(f'Skipping {directory}: no usable iPhoneOS SDK', file=sys.stderr)
        continue
    sdk = result.stdout.strip()
    try:
        version = tuple(int(part) for part in sdk.split('.'))
    except ValueError:
        print(f'Skipping {directory}: unexpected SDK version {sdk!r}', file=sys.stderr)
        continue
    print(f'Installed: {directory} (iOS SDK {sdk})', file=sys.stderr)
    if version >= (26, 2):
        compatible.append((version, directory))
if not compatible:
    raise SystemExit('No installed Xcode provides iPhoneOS SDK >= 26.2; see candidates above.')
# Prefer the runner's supported default when it already meets our minimum.
# Do not silently opt into a newer beta SDK just because it sorts highest.
preferred = next((item for item in compatible if item[1] == Path(default)), None)
selected = preferred or max(compatible, key=lambda item: (
    not any(tag in str(item[1]).lower() for tag in ('beta', 'preview', 'rc.')),
    item[0], str(item[1])))
print(selected[1])
