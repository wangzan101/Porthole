# Porthole 宣传短片

用 [Remotion](https://www.remotion.dev) 写的社媒宣传视频，竖屏和横屏两个版本，约 28 秒。发布文案见 [发布文案.md](发布文案.md)。

```bash
cd promo
npm install
npm run studio            # 在浏览器里预览、逐帧调整
npm run render:vertical   # → out/porthole-promo-9x16.mp4
npm run render:landscape  # → out/porthole-promo-16x9.mp4
```

- 镜头和时长在 `src/scenes.tsx` 末尾的 `SCENES`；共用的窗口、手机界面、按键在 `src/ui.tsx`。
- 手机里的画面都是虚构的示意界面；`public/hero.jpg` 是 README 里的桌面实拍图。
- 以后有真机录屏，可以把 mp4 放进 `public/`，用 Remotion 的 `<OffthreadVideo>` 替换某个镜头里的 `MirrorWindow` 内容。
