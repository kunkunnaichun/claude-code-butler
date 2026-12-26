"""Render an illustration at the Finder coordinates specified in layout.py."""
from pathlib import Path
from PIL import Image,ImageDraw,ImageFont
import subprocess, sys
tmp=Path(sys.argv[1]).resolve()
tmp.mkdir(exist_ok=True,parents=True)
version=next(line.split('"')[1] for line in Path("scripts/build.sh").read_text().splitlines() if line.startswith("SHORT_VERSION="))
subprocess.run([sys.executable,"scripts/installer/background.py",str(tmp),version],check=True)
subprocess.run(["swift","-e", """
import AppKit
let image = NSWorkspace.shared.icon(forFile: "/Applications")
image.size = NSSize(width: 256, height: 256)
try image.tiffRepresentation!.write(to: URL(fileURLWithPath: CommandLine.arguments.last!))
""",str(tmp/"folder.tif")],check=True)
preview=Image.open(tmp/"Install@2x.png").convert("RGBA")
for x,path,title in [(166,"Artwork/Clawd-Icons/Clawd-Classic.png","Claude Code 管家"),(514,tmp/"folder.tif","应用程序")]:
    icon=Image.open(path).convert("RGBA").resize((236,236),Image.Resampling.LANCZOS)
    preview.alpha_composite(icon,(x*2-118,223*2-118))
    d=ImageDraw.Draw(preview)
    d.text((2*x,602),title,font=ImageFont.truetype("/System/Library/Fonts/STHeiti Medium.ttc",26),anchor="mm",fill="#183c42")
preview.convert("RGB").save("Artwork/Installer.png")
