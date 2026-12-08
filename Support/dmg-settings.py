# -*- coding: utf-8 -*-
"""dmgbuild settings for the MacBit disk image.

dmgbuild writes the .DS_Store directly instead of driving Finder through AppleScript,
so the window keeps its layout on a headless CI runner. Icon coordinates are top-left
origin and must line up with the artwork in Support/dmg-background.png:
the app sits at (150, 170), the Applications alias at (410, 170), and the orange
arrow between them is drawn at y=170.
"""

import os

ROOT = os.environ.get("MACBIT_ROOT", os.getcwd())

app = os.path.join(ROOT, "build", "MacRabbit.app")

files = [app]
symlinks = {"Applications": "/Applications"}

icon = os.path.join(ROOT, "Support", "AppIcon.icns")
background = os.path.join(ROOT, "Support", "dmg-background.png")

format = "UDZO"
default_view = "icon-view"
icon_size = 120
text_size = 13

window_rect = ((220, 160), (560, 360))
icon_locations = {
    "MacRabbit.app": (150, 170),
    "Applications": (410, 170),
}

show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
arrange_by = None
label_pos = "bottom"
