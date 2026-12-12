"""Run dmgbuild from the repository root after building the app."""

format = "UDZO"
files = [".build/QuickPlus.app"]
symlinks = {"Applications": "/Applications"}
icon = "Resources/QuickPlus.icns"
icon_locations = {"QuickPlus.app": (160, 153), "Applications": (470, 153)}
window_rect = ((260, 240), (630, 324))
icon_size = 116
text_size = 14
background = "Resources/Install.png"
show_toolbar = False
show_status_bar = False
show_pathbar = False
show_sidebar = False
show_tab_view = False
default_view = "icon-view"
