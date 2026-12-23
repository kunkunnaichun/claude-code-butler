"""Reject unexpected payloads and common embedded secrets without logging their values."""
from pathlib import Path
import re
import sys

patterns = [
    rb'/Users/[^/\s\x00]+/',
    rb'-----BEGIN [A-Z ]*PRIVATE KEY-----',
    rb'(?:sk-|gh[pousr]_|github_pat_)[A-Za-z0-9_-]{20,}',
    rb'(?i)(?:ANTHROPIC_API_KEY|ANTHROPIC_AUTH_TOKEN|apiKey)["\s]*[:=]\s*["\x27]?[A-Za-z0-9_-]{16,}',
]
allowed = {
    'Contents/Resources/AppIcon.icns', 'Contents/Info.plist', 'Contents/MacOS/ClaudeCodeButler',
    'Contents/Resources/ThirdPartyNotices.txt',
    'Contents/Resources/default-models.json', 'Contents/_CodeSignature/CodeResources',
}
root = Path(sys.argv[1])
for path in root.rglob('*'):
    name = path.relative_to(root).as_posix()
    if path.is_symlink():
        sys.exit(f'Symlink rejected: {name}')
    if path.is_dir():
        continue
    if root.suffix == '.app' and name not in allowed:
        sys.exit(f'Unexpected payload: {name}')
    data = path.read_bytes()
    for pattern in patterns:
        if re.search(pattern, data):
            sys.exit(f'Possible private data: {name}')
print(f'Privacy scan OK: {root.name}')
