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
    'Contents/Resources/en.lproj/InfoPlist.strings',
    'Contents/Resources/zh-Hans.lproj/InfoPlist.strings',
    'Contents/Resources/AppIcon.icns', 'Contents/Info.plist', 'Contents/MacOS/ClaudeCodeButler',
    'Contents/Resources/ThirdPartyNotices.txt',
    'Contents/Resources/default-models.json', 'Contents/_CodeSignature/CodeResources',
}
seasonal = {f'Contents/Resources/SeasonalIcons/{name}.png' for name in (
    'Clawd-Classic', 'Clawd-Christmas', 'Clawd-2027', 'Laba', 'SpringCleaning',
    'LittleYearNorth', 'LittleYearSouth', 'WanderingEarth3', 'SleepIn', 'BackToWork',
    'Clawd-Spring', 'GodOfWealth', 'Valentine', 'Lantern',
)}
allowed.update(seasonal)
root = Path(sys.argv[1])
if root.suffix == '.app' and any(not (root / item).is_file() for item in seasonal):
    sys.exit('Missing seasonal icon')
if root.suffix == '.app':
    classic = Path(__file__).resolve().parents[1] / 'Artwork/Clawd-Icons/Clawd-Classic.icns'
    if (root / 'Contents/Resources/AppIcon.icns').read_bytes() != classic.read_bytes():
        sys.exit('The static app icon must be Classic')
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
