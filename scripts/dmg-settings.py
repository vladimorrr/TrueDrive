# TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
# dmgbuild settings: a clean drag-to-Applications installer window.
import os
app = defines.get("app", "dist/TrueDrive.app")
bg_dir = defines.get("bg", ".build/dmg")

format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = "Resources/AppIcon.icns"            # volume icon
background = os.path.join(bg_dir, "background.tiff")
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
window_rect = ((200, 120), (640, 400))
default_view = "icon-view"
show_icon_preview = False
icon_size = 112
text_size = 13
arrange_by = None
icon_locations = {"TrueDrive.app": (170, 200), "Applications": (470, 200)}
