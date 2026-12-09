# 分发（打包 → 签名 → 公证 → DMG → GitHub Release → Homebrew tap）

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

## 1. 一次性准备：证书 + 公证凭据

需要付费的 Apple Developer Program 账号（个人或组织都行）。

**Developer ID Application 证书**（不用装 Xcode）：

```bash
# 在本机生成私钥和证书申请文件（私钥只留在这台 Mac）
mkdir -p ~/.porthole-signing && chmod 700 ~/.porthole-signing && cd ~/.porthole-signing
openssl genrsa -out devid.key 2048
openssl req -new -key devid.key -out Porthole.certSigningRequest -subj "/CN=Porthole Developer ID/C=CN"
```

1. 打开 <https://developer.apple.com/account/resources/certificates/add>，选 **Developer ID Application** → **G2 Sub-CA**，上传 `Porthole.certSigningRequest`，下载得到 `developerID_application.cer`。
2. 把私钥和证书导入登录钥匙串，并装上苹果的中间证书：

```bash
security import ~/.porthole-signing/devid.key -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign
security import ~/Downloads/developerID_application.cer -k ~/Library/Keychains/login.keychain-db
curl -sO https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer
security import DeveloperIDG2CA.cer -k ~/Library/Keychains/login.keychain-db
security find-identity -v -p codesigning   # 应看到 Developer ID Application: …
```

> 个人账号的证书名是苹果按开发者实名生成的，签过名的 App 里任何人都能看到。

**公证凭据**：在 <https://account.apple.com> 的「登录与安全 › App 专用密码」生成一个，然后自己在终端运行（会提示输入密码，只存进钥匙串）：

```bash
xcrun notarytool store-credentials notarytool-profile --apple-id "你的 Apple ID" --team-id "你的 TEAMID"
```

## 2. 一键出正式版 DMG

版本号在 `Resources/Info.plist.template` 的 `CFBundleShortVersionString`（每次发布顺手把 `CFBundleVersion` 加 1）。

```bash
bash scripts/release.sh
# 产物：dist/Porthole.dmg，最后打印架构和 sha256
```

`release.sh` 依次调用：

1. `package.sh`：arm64 和 x86_64 各编一份 release，`lipo` 成通用版，组装 `dist/Porthole.app`，拷入 `adb`、`scrcpy-server.jar`、`LICENSE`、`AppIcon.icns`（改了图标设计后跑 `scripts/make-icon.sh` 重新生成）和 `Info.plist`；
2. `sign.sh`：自动找钥匙串里的 Developer ID 证书（也可用 `DEV_ID_IDENTITY` 指定），先签内嵌 `adb` 再签 app（hardened runtime + 时间戳）→ 提交公证 → 装订票据；
3. `make-dmg.sh`：做 DMG，打开是带背景图的安装窗口，把 Porthole 拖到旁边的「应用程序」即可。背景图由 `make-dmg-background.swift` 画，布局在 `dmg-settings.py`，用 dmgbuild 1.6.5 打包（第一次运行时自动装进 `.build/dmgbuild-venv`）。`build-dmg.py` 修正了背景书签，否则 macOS 26 不显示背景；
4. DMG 本身签名 → 公证 → 装订，最后用 `spctl` 按 Gatekeeper 的视角校验 app 和 DMG。

公证没通过时脚本会把苹果返回的日志打出来再退出。

> 运行时依赖定位：先找 `.app` 内的 `Resources/`；开发态（`swift run`）找仓库的 `Resources/`；再找不到就依次尝试 `/opt/homebrew/bin/adb`、`/usr/local/bin/adb`、`~/Library/Android/sdk/platform-tools/adb`（scrcpy-server 则回退到 Homebrew scrcpy 5.0.1 的 Cellar 路径）。

## 3. 上 GitHub Release + Homebrew cask

1. 在 GitHub 建 Release，上传 `dist/Porthole.dmg`。App 内自动更新就是读这个 Release，所以有两条硬约定：
   - **tag 必须是 `v<版本号>`**（和 `Info.plist.template` 的 `CFBundleShortVersionString` 一致，如 `v1.0.1`）；
   - **附件文件名必须是 `Porthole.dmg`**；
   - Release 说明会原样显示在用户的更新弹窗里，写给用户看；草稿和预发布不会推送给用户。
2. 同步 Homebrew tap：

```bash
bash scripts/update-tap.sh
```

   它从 Release 下载 `Porthole.dmg` 算 sha256，改好 `packaging/Homebrew/porthole.rb` 的版本号和 sha256，再推到 tap 仓库 [wangzan101/homebrew-tap](https://github.com/wangzan101/homebrew-tap) 的 `Casks/porthole.rb`。之后把本仓库里 `porthole.rb` 的改动也提交上去，两边保持一致。用户这样安装：

```bash
brew install --cask wangzan101/tap/porthole
```

   cask 写了 `auto_updates true`：App 自己会更新，`brew upgrade` 默认跳过它，`brew upgrade --greedy` 才会更新。用全名 `wangzan101/tap/porthole` 安装时 Homebrew 会自动信任这个 cask；没装过就直接 `brew info` 之类，会提示先 `brew trust`（新版 Homebrew 默认不加载第三方 tap）。

## 4. 常见坑

- **Gatekeeper 拦截「无法打开，因为无法验证开发者」**：说明没公证成功；重跑 `release.sh`，确认两次 `notarytool` 都返回 `Accepted` 且 `stapler staple` 成功。
- **内嵌 adb 无法执行**：确认 `package.sh` 里 `chmod +x` 生效，且 `codesign` 先签了 `adb` 再签 bundle（`sign.sh` 已处理）。
- **改了编码参数**：设置页改档位/编码后自动重连生效，无需重启 app。
