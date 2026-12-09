# 包一层 dmgbuild：把背景图的书签改成 macOS 26 Finder 自己写的样子，再交给 dmgbuild 正常打包。
#
# 为什么要改：dmgbuild（mac_alias）写的书签路径只有卷内相对部分（[".background.tiff"]），
# macOS 26 的 Finder 解析不了，安装窗口就没有背景。Finder 自己写的是从根目录起的完整路径
# （["Volumes", "<卷名>", "<文件>"]，加上每一级的文件 ID）。照这个样子补全后背景就能显示。
# 给老系统用的 alias（icvp.backgroundImageAlias）不动。
#
# 用法和 dmgbuild 一样：python build-dmg.py -s settings.py -D k=v ... <卷名> <输出.dmg>
import os
import sys


from mac_alias import Bookmark, osx
from mac_alias.bookmark import (
    URL,
    kBookmarkCNIDPath,
    kBookmarkContainingFolder,
    kBookmarkPath,
    kBookmarkUID,
    kBookmarkUserName,
    kBookmarkVolumePath,
    kBookmarkVolumeURL,
)

_original_for_file = Bookmark.for_file


def _file_id(path):
    return osx.getattrlist(path, [osx.ATTR_CMN_FILEID, 0, 0, 0, 0], 0)[0]


def _for_file_with_full_path(path):
    bookmark = _original_for_file(path)
    toc = bookmark.tocs[0][1]
    vol_path = toc[kBookmarkVolumePath]
    if vol_path != "/":
        # 卷挂在 /Volumes/<名字>：在相对路径前面补上这两级。
        prefix = [part for part in vol_path.split("/") if part]
        ids, partial = [], "/"
        for part in prefix:
            partial = os.path.join(partial, part)
            ids.append(_file_id(partial))
        toc[kBookmarkPath] = prefix + toc[kBookmarkPath]
        toc[kBookmarkCNIDPath] = ids + toc[kBookmarkCNIDPath]
        toc[kBookmarkContainingFolder] = len(toc[kBookmarkPath]) - 2
        toc[kBookmarkVolumeURL] = URL("file://" + vol_path.rstrip("/") + "/")
    # Finder 写的书签里没有这两项（mac_alias 填的是占位值 "unknown" / 99）。
    toc.pop(kBookmarkUserName, None)
    toc.pop(kBookmarkUID, None)
    return bookmark


Bookmark.for_file = staticmethod(_for_file_with_full_path)

if __name__ == "__main__":
    from dmgbuild.__main__ import main

    sys.exit(main())
