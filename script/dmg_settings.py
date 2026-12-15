from pathlib import Path

app = Path(defines["app"])
files = [str(app)]
symlinks = {"Applications": "/Applications"}
icon_locations = {app.name: (192, 218), "Applications": (528, 218)}

background = defines["background"]
badge_icon = str(app / "Contents/Resources/BarKit.icns")
window_rect = ((160, 150), (720, 450))
icon_size = 112
text_size = 14
format = "UDZO"
