# 分发（打包 → 签名 → 公证 → DMG → Homebrew cask）

从源码产出一个可分发的 macOS `.app` 的完整流程。

## 0. 前置

- macOS 15+，Xcode 命令行工具已装（`xcode-select --install`）。
- **手动放好两个内嵌依赖**：它们不进 git，`package.sh` 只会从仓库的 `Resources/` 拷贝，缺了就直接报错。

| 文件 | 来源 | 要求 |
|---|---|---|
| `Resources/adb` | Android SDK platform-tools（`~/Library/Android/sdk/platform-tools/adb`），或 `brew install --cask android-platform-tools` | 通用二进制（arm64 + x86_64），只依赖系统库，可以直接内嵌 |
| `Resources/scrcpy-server.jar` | scrcpy GitHub Release 的 `scrcpy-server-v5.0.1`（下载后改名），或 `brew install scrcpy` 后的 `share/scrcpy/scrcpy-server` | **必须是 5.0.1**，跟代码里的 `ConnectionManager.scrcpyVersion` 一致，否则手机端 server 拒绝启动 |

```bash
# 例：从 Android SDK 拷 adb（cp 会跟随软链）
cp ~/Library/Android/sdk/platform-tools/adb Resources/adb
file Resources/adb   # 确认是 universal binary
```

## 1. 打包 .app

```bash
bash scripts/package.sh
# 产物：dist/AndroidMirror.app
open dist/AndroidMirror.app   # 双击/启动验证
```

脚本做的事：
1. `swift build -c release`；
2. 组装 `dist/AndroidMirror.app/Contents/{MacOS,Resources}`；
3. 从仓库 `Resources/` 拷入 `adb`、`scrcpy-server.jar`、`LICENSE`、`AppIcon.icns`（图标不存在时先跑 `make-icon.sh` 生成纯色占位）；
4. 拷入 `Info.plist`（取自 `Resources/Info.plist.template`，版本号在里面改）；
5. 给 `adb` 加执行位。

> 运行时依赖定位：先找 `.app` 内的 `Resources/`；开发态（`swift run`）找仓库的 `Resources/`；再找不到就依次尝试 `/opt/homebrew/bin/adb`、`/usr/local/bin/adb`、`~/Library/Android/sdk/platform-tools/adb`（scrcpy-server 则回退到 Homebrew scrcpy 5.0.1 的 Cellar 路径）。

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
