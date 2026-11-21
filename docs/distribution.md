# 分发（打包 → 签名 → 公证 → DMG → Homebrew cask）

从源码产出一个可分发的 macOS `.app` 的完整流程。

## 0. 前置

- macOS 15+，Xcode 命令行工具已装（`xcode-select --install`）。
- `adb`（`/opt/homebrew/bin/adb`，来自 `platform-tools`）与 scrcpy-server 已就位 —— 打包脚本会从 Homebrew 拷贝进 bundle。
- 若已编译过，直接 `bash scripts/package.sh` 即可。

## 1. 打包 .app

```bash
bash scripts/package.sh
# 产物：dist/AndroidMirror.app
open dist/AndroidMirror.app   # 双击/启动验证
```

脚本做的事：`swift build -c release` → 组装 `dist/AndroidMirror.app/Contents/{MacOS,Resources}` → 拷入内嵌依赖（`adb`、`scrcpy-server.jar`、`LICENSE`、`AppIcon.icns`）→ 生成 `Info.plist` → 给 `adb` 加执行位。

> 依赖定位：运行时优先 `Bundle.main` 内资源，开发态（`swift run`）fallback 到 `/opt/homebrew` 路径。`adb` 是通用单文件二进制（仅依赖系统库），可安全内嵌；`Resources/adb`、`Resources/scrcpy-server.jar` 已在 `.gitignore`（不进 git，由脚本从 Homebrew 拷贝）。

## 2. 签名 + 公证（需要 Apple Developer ID）

开发者账号由你处理；这里只需一个「Developer ID Application」证书 + 一次 notarytool 凭据配置：

```bash
# 查证书
security find-identity -v -p codesigning

# 建公证凭据（一次性；凭据存在钥匙串，命名 notarytool-profile）
xcrun notarytool store-credentials notarytool-profile \
  --apple-id "你的 Apple ID" --team-id "你的 TEAMID" --password "app-specific-password"

# 签名 + 公证（证书名带 TEAMID）
DEV_ID_IDENTITY="Developer ID Application: 你的名字 (TEAMID)" bash scripts/sign.sh
```

`sign.sh` 流程：先签内嵌 `adb` → 签 bundle → `ditto` 打包 zip → `notarytool submit --wait` → `stapler staple` 装订。

## 3. 生成 DMG

```bash
bash scripts/make-dmg.sh
# 产物：dist/AndroidMirror.dmg（含 /Applications 软链，拖拽安装）
shasum -a 256 dist/AndroidMirror.dmg
```

## 4. 上 GitHub Release + Homebrew cask

1. 在 GitHub 建 Release（tag `v0.1.0`），上传 `dist/AndroidMirror.dmg`。
2. 把 `shasum` 结果和你的 GitHub 用户名填进 `packaging/Homebrew/android-mirror.rb` 的占位。
3. 把该文件提交到 `homebrew/homebrew-cask`（或自建 tap），用户即可：

```bash
brew install --cask android-mirror
```

## 5. 常见坑

- **Gatekeeper 拦截「无法打开，因为无法验证开发者」**：说明没公证成功；重跑 `sign.sh`，确认 `notarytool` 返回 `Accepted` 且 `stapler staple` 成功。
- **内嵌 adb 无法执行**：确认 `package.sh` 里 `chmod +x` 生效，且 `codesign` 先签了 `adb` 再签 bundle（`sign.sh` 已处理）。
- **改了编码参数**：设置页改档位/编码后自动重连生效，无需重启 app。
