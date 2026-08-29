# OpenInApp

给 macOS 访达（Finder）右键菜单加上 **「用 VSCode 打开」** 和 **「在终端中打开」**，**完全免费、不需要 Apple 付费开发者账号、不需要安装完整 Xcode**。

和系统自带「服务 / 快速操作」方案不同，本扩展基于 **Finder Sync 扩展**实现，因此能覆盖以下全部场景：

- ✅ 右键**文件 / 文件夹** → 用目标 App 打开它
- ✅ 右键访达窗口**空白处** → 打开**当前文件夹**（这是 Automator 快速操作做不到的）
- ✅ 菜单项出现在**右键菜单顶层**，不用钻进「快速操作」二级菜单
- ✅ 菜单项自带目标 App 的真实图标

---

## 为什么要这么做（设计要点）

整个项目最折腾的几个坑都记录在这里，避免后来人踩：

### 1. 不用 Xcode，纯 Command Line Tools 也能编译 App 扩展

`FinderSync.framework`、`swiftc`、`codesign`、`pluginkit` 全部包含在 **Command Line Tools** 里。
App 扩展的入口不是 `main`，而是通过链接参数指向 `NSExtensionMain`：

```sh
swiftc FinderExt.swift \
    -parse-as-library \
    -framework Cocoa -framework FinderSync \
    -Xlinker -e -Xlinker _NSExtensionMain
```

### 2. ⚠️ App 扩展**必须沙盒化**，否则 `pkd` 会静默拒绝注册

这是最大的坑：扩展能编译、能被 LaunchServices 识别，但右键菜单死活不出现。
原因是 `pkd`（PlugInKit 守护进程）对未沙盒化的扩展直接丢弃：

```
pkd: ignoring mis-configured plug-in ...: plug-ins must be sandboxed
```

所以 `FinderExt.entitlements` **必须**包含：

```xml
<key>com.apple.security.app-sandbox</key>
<true/>
```

### 3. 沙盒下如何访问「空白处的当前文件夹」并把权限传给目标 App

`com.apple.security.files.user-selected.read-write` 只覆盖「用户主动选中」的项，
空白处右键得到的当前文件夹不算选中，会报「xx 没有权限打开 xx 文件夹」。
非商店分发可用**临时例外**开放全盘读写来解决：

```xml
<key>com.apple.security.temporary-exception.files.absolute-path.read-write</key>
<array><string>/</string></array>
```

> 注意：临时例外仅适用于自用 / 非 Mac App Store 分发。上架商店不允许。

### 4. 终端不能直接「打开文件」

`open -a Terminal 某个文件` 会把这个文件**当命令执行**。
所以终端项走 `folderOnly` 策略：选中的是文件时，改用它所在的文件夹。
VSCode 则不需要，直接打开文件是符合预期的。

### 5. 菜单图标不打包资源，运行时取

```swift
NSWorkspace.shared.icon(forFile: "/Applications/Visual Studio Code.app")
```

省掉了往 bundle 里塞 `@1x/@2x` PNG，换目标 App 时图标自动跟着换。

---

## 目录结构

```
OpenInApp/
├── build.sh                   # 一键编译 + 签名 + 注册 + 启用
└── src/
    ├── HostMain.swift         # 宿主 App（无界面，只负责承载扩展）
    ├── FinderExt.swift        # Finder 扩展主类（菜单 + 打开逻辑）
    ├── Host-Info.plist        # 宿主 App 的 Info.plist
    ├── Ext-Info.plist         # 扩展的 Info.plist（含 NSExtension 配置）
    └── FinderExt.entitlements # 沙盒 + 文件访问授权（关键）
```

最终产物是一个标准的 App 扩展 bundle：

```
OpenInApp.app/
└── Contents/
    ├── MacOS/OpenInApp                          # 宿主二进制
    └── PlugIns/FinderExt.appex/                 # 扩展
        └── Contents/MacOS/FinderExt
```

---

## 安装 / 使用

### 前置条件

- macOS（Apple Silicon；Intel 需把 `build.sh` 里的 `arm64-apple-macos11` 改成 `x86_64-apple-macos11`）
- 已安装 Command Line Tools：`xcode-select --install`
- 已安装 VSCode 到 `/Applications/Visual Studio Code.app`

### 一键构建

```sh
chmod +x build.sh
./build.sh
```

脚本会自动：编译 → ad-hoc 签名（带沙盒授权）→ 用 `lsregister` 注册 → `pluginkit` 启用 → 重启 Finder。

构建完成后，到访达里右键任意文件夹 / 空白处，应能看到两个菜单项。

### 手动开关扩展

```sh
# 查看 FinderSync 扩展列表（带 + 表示已启用）
pluginkit -m -p com.apple.FinderSync

# 启用 / 停用
pluginkit -e use    -i com.gs.OpenInApp.FinderExt
pluginkit -e ignore -i com.gs.OpenInApp.FinderExt
```

也可在「系统设置 → 隐私与安全性 → 扩展 → 添加的扩展 / 访达扩展」里勾选。

### 卸载

```sh
pluginkit -e ignore -i com.gs.OpenInApp.FinderExt
rm -rf /Applications/OpenInApp.app
rm -rf ~/Library/Containers/com.gs.OpenInApp*
rm -rf ~/Library/Application\ Scripts/com.gs.OpenInApp*
killall Finder
```

---

## 自定义

菜单项由 `src/FinderExt.swift` 顶部的 `apps` 数组驱动，加一个编辑器 / 终端只要加一行：

```swift
TargetApp(title: "用 iTerm 打开",
          appPath: "/Applications/iTerm.app",
          folderOnly: true),
```

- `title`：菜单文字
- `appPath`：目标 App 路径，不存在时该菜单项自动隐藏
- `folderOnly`：选中文件时是否改用其所在文件夹（终端类填 `true`，编辑器填 `false`）

改 Bundle ID 的话，全局替换 `com.gs.OpenInApp`（两个 plist + `build.sh`）。

---

## License

MIT，见 [LICENSE](LICENSE)。
