#!/usr/bin/env python3
"""Package only reviewed runtime files; no dependencies, test fixtures or credentials."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import json

root = Path(__file__).resolve().parents[1]
source = root / 'extensions' / 'linkedin-bridge'
files = ['manifest.json', 'background.mjs', 'linkedin-session.mjs', 'popup.html', 'popup.css', 'popup.mjs', 'dashboard.js']
manifest = json.loads((source / 'manifest.json').read_text())
assert manifest['manifest_version'] == 3
assert 'scripting' not in manifest['permissions']
assert 'tabs' not in manifest['permissions']
assert 'offscreen' not in manifest['permissions']
for runtime in ['background.mjs', 'linkedin-session.mjs']:
    code = (source / runtime).read_text()
    assert 'chrome.tabs' not in code
    assert 'chrome.scripting' not in code
    assert 'chrome.offscreen' not in code
output = root / 'public' / 'linkedin-bridge-extension.zip'
with ZipFile(output, 'w', ZIP_DEFLATED) as archive:
    for filename in files:
        archive.write(source / filename, filename)
print(output)
