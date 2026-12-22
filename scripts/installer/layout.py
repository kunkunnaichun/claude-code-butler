from pathlib import Path
app = Path(defines["app"])
files = [str(app)]
symlinks = {"Applications": "/Applications"}
format = "UDZO"
size = "24m"
icon = str(app / "Contents/Resources/AppIcon.icns")
background = defines["background"]
window_rect = ((160, 140), (680, 460))
icon_locations = {app.name: (166, 223), "Applications": (514, 223)}
icon_size = 118
text_size = 13
show_icon_preview = True
