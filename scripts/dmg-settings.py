# dmgbuild 的配置：安装窗口的大小、背景和图标位置。由 scripts/make-dmg.sh 通过 scripts/build-dmg.py 调用，参数用 -D 传入：
#   app=dist/Porthole.app  background=<背景 PNG，同目录下放 @2x 版本>
# 图标坐标要和 scripts/make-dmg-background.swift 里画的箭头对得上。
import os.path

app = defines["app"]
app_name = os.path.basename(app)

format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}

background = defines["background"]
window_rect = ((200, 200), (660, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

icon_size = 128
text_size = 13
icon_locations = {
    app_name: (180, 180),
    "Applications": (480, 180),
}
