# VipsStitcher — 阶段 2 交付报告

- 日期：2026-12-23
- 环境：Android DSH 容器（无 Xcode、无 macOS、无 iOS SDK）
- 范围：最小 SwiftUI 工程 + 自建 no-FFTW vips 依赖链 + GitHub Actions 构建流水线
- 重要：本阶段没有执行 GitHub Actions，也没有编译出任何 IPA。下面凡涉及 macOS/Xcode 的结果一律标记为“未验证”。

## 1. 验收状态

| 验收项目 | 状态 | 说明 |
|---|---|---|
| 项目文件生成 | **成功** | 全部文件已写入 `VipsStitcher/` |
| XcodeGen 工程生成 | **未验证** | 当前环境无法运行 XcodeGen（macOS 工具）；工作流已包含该步骤 |
| SPM 依赖解析 | **未验证** | 本地包依赖已写死；需要 CI 生成 `vips.xcframework` 后才能解析 |
| iOS ARM64 编译 | **未验证** | 需要 macOS Runner |
| IPA 打包 | **未验证** | 工作流包含未签名 IPA 打包与结构检查 |
| iPad mini 6 安装 | **未验证** | SideStore 流程未执行 |
| iPad mini 6 启动 | **未验证** | 未安装 |

## 2. 已生成的工程结构

```text
VipsStitcher/
├── .github/workflows/ios-build.yml
├── .gitignore
├── README.md
├── project.yml
├── Sources/VipsStitcher/
│   ├── App/VipsStitcherApp.swift
│   ├── Views/ContentView.swift
│   └── Services/VipsRuntime.swift
├── Supporting/
│   ├── Info.plist
│   ├── generate-app-icon.py
│   └── Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
├── Dependencies/
│   ├── VIPSKit/ (upstream sources + patched Package.swift + PATCHES.md + LICENSE)
│   └── vips-cocoa/ (local binary package + LICENSE + Artifacts/README.md)
├── LICENSES/ (upstream license texts + README.md)
├── ci/
│   ├── patch-vips-cocoa.py
│   └── build-vips-no-fftw.sh
└── docs/
    ├── phase1-technical-verification.md
    └── phase2-report.md
```

## 3. 依赖决策与版本

| 项 | 决策 |
|---|---|
| VIPSKit | vendor 上游 commit `aa96d5c876e611b820696fdfac542b6735a18a0c`；源码不改 |
| VIPSKit Package.swift | 依赖改为本地 `../vips-cocoa`；平台限定 iOS 15；移除未 vendor 的 Tests target |
| vips-cocoa | 不在仓库里携带二进制；CI 克隆 tag `v8.18.0`（commit `987c467028a20f4813523f6c821a037adc1f8ae0`）并构建 |
| libvips | 8.18.0，构建参数 `-Dfftw=disabled -Dheif=disabled` |
| vips 产物 | 仅 `ios-arm64` 设备 slice 的静态 `vips.xcframework` |
| 依赖接入 | App 只依赖 `VIPSKit` dynamic product；libvips 静态链接在 VIPSKit 内部 |
| Xcode / Swift | Xcode 26.6；Swift 6 language mode；deployment target iOS 15.0 |
| XcodeGen | 2.49.1（CI 由 Homebrew 安装） |
| Runner | `macos-26`（arm64） |

## 4. FFTW 排除：已做到的静态验证与尚未做的二进制验证

### 4.1 事实（阶段 1 已核实）

- vips-cocoa v8.18.0 的 `Scripts/env.sh` 默认包含 FFTW 3.3.10。
- `Scripts/build-libvips.sh` 默认 `-Dfftw=enabled`，并把 `libfftw3.a` 加入静态链接。
- `Scripts/create-xcframework.sh` 把 `libfftw3.a` 合并进 `libvips.a`。
- 上游发布资产 `vips-static-ios.zip` 的 `ios-arm64/libvips.a` 中能找到 `fftw_plan_dft` 符号。
- FFTW 许可证为 GPL-2.0-or-later。

### 4.2 本项目的处理

`ci/patch-vips-cocoa.py` 对 vips-cocoa v8.18.0 执行以下确定性修改：

1. `Scripts/env.sh`：`IOS_TARGETS` 只保留 `ios`（只编设备 arm64）。
2. `build.sh`：从 `BUILD_ORDER` 移除 `fftw`、`dav1d`、`libheif`。
3. `Scripts/build-libvips.sh`：
   - 移除 `fftw_dir`/`libheif_dir`/`dav1d_dir` 及其 pkg-config、静态库引用；
   - `-Dfftw=enabled` → `-Dfftw=disabled`；
   - `-Dheif=enabled` → `-Dheif=disabled`。
4. `Scripts/create-xcframework.sh`：
   - iOS 只保留 `ios-arm64` slice；
   - 从静态合并和动态链接列表中移除 `libfftw3.a`、`libheif.a`、`libdav1d.a`。
5. `Scripts/download-sources.sh`：不再下载 FFTW/HEIF/dav1d 源码。

### 4.3 本阶段实际执行的静态检查

- 在真实的 vips-cocoa v8.18.0 checkout 上运行 patch 脚本：成功。
- 对修改后的 `build.sh`、`Scripts/env.sh`、`Scripts/build-libvips.sh`、`Scripts/create-xcframework.sh`、`Scripts/download-sources.sh` 执行 `bash -n`：全部通过。
- `grep` 确认：
  - 不再存在 `-Dfftw=enabled`、`-Dheif=enabled`；
  - 不再存在 `libfftw3.a`、`libheif.a`、`libdav1d.a`；
  - `BUILD_ORDER` 不再包含 `fftw`/`libheif`/`dav1d`。
- `ci/build-vips-no-fftw.sh` 在真实构建后会执行：
  - `lipo -info` 检查 arm64；
  - `nm -gU libvips.a` 检查不得出现 `fftw_`、`heif_context_alloc`、`dav1d_`；
  - `ar -t libvips.a` 检查不得出现 fftw/heif/dav1d 目标文件；
  - 检查 staging 中不存在 fftw/libheif/dav1d 目录。

### 4.4 尚未完成

- 还没有在 macOS 上真正编译过这个 no-FFTW vips。
- 因此还没有真实二进制可展示 `nm` 结果；“最终二进制不依赖 FFTW”目前只能说是“构建脚本层面已排除，CI 将验证”，**不是已观察到的构建产物结论**。
- 如果 CI 在这个自建构建中失败，必须先报告失败原因，不得回退去用含 FFTW 的上游二进制。

## 5. 取消能力

本阶段只做可行性核查，未实现取消界面/取消逻辑。

- VIPSKit 公开 API 没有 cancel/kill/progress。
- 已核实 libvips 8.18.0 的 `vips_image_set_kill()` / `vips_image_iskilled()` 存在于发布二进制中，但 VIPSKit 未暴露 `VipsImage *` 指针。
- 因此“在 App 里直接 C 桥接调用”需要新增一个 C target 并链接 libvips，而 libvips 已经静态链接在 VIPSKit 内部；这样做会造成第二份 libvips 链接，违反“不重复链接”。

结论：阶段 7 之前需要最小化 VIPSKit fork（或上游补丁），暴露 kill 接口；本阶段未修改 VIPSKit 的取消 API。**不得把 Swift Task.cancel() 当成底层计算已停止。**

## 6. 尚未解决的问题 / 风险

1. 首次 CI 尚未执行；vips-cocoa 的 no-FFTW 构建可能遇到未预见的编译问题（例如关闭 heif 后的 meson 配置、依赖顺序）。
2. 构建产物 `vips.xcframework` 只有 `ios-arm64`，没有模拟器 slice；单元测试/模拟器构建暂不可用。
3. XcodeGen 对本地 dynamic SPM product 的 `embed: true` 行为需由 CI 的 `find`/`otool -L` 检查确认。
4. macOS Runner 的 Xcode 26.6 可能在今后镜像更新中移除；工作流会显式报错而不是静默换版本。
5. 构建耗时未测量；vips-cocoa 从源码编译多个库可能较慢。
6. 应用源码许可证尚未确定；在发布 IPA 前应补充根目录 LICENSE 并复核 LGPL 声明。当前 `LICENSES/README.md` 已列出依赖许可证与源码获取方式。
7. HEIF/AVIF 在本构建中被禁用；VIPSKit 源码仍保留相关枚举，但运行时没有对应 libvips loader。这不影响 PNG 拼接范围。
8. VIPSKit 的 `joinedHorizontally/joinedVertically` 尺寸行为、ICC 传递、16-bit 输出等仍未在本阶段验证（属于阶段 4/5）。
9. 还没有任何 iPad mini 6 安装/启动/处理测试数据。

## 7. 下一步（不自动执行）

阶段 3 应先让 GitHub Actions 跑通：

1. 上传本目录到 GitHub，手动触发 `iOS Build (unsigned IPA)`。
2. 查看 `build-logs`：
   - `vips-build.log`：确认 no-FFTW 构建成功，且 `nm` 检查通过；
   - `spm-resolve.log`：确认本地 VIPSKit + vips-cocoa 解析；
   - `xcodebuild-build.log`：确认 arm64 真机编译；
   - `verify` 步骤：确认 `VIPSKit.framework` 已嵌入且没有 `vips.framework`。
3. 下载 IPA，用 SideStore 在 iPad mini 6 安装并启动；确认屏幕显示 `VipsStitcher` 和 `libvips 已初始化`。
4. 将真实 CI 日志/产物结果补进本报告，再进入阶段 3 的依赖集成确认。

在 CI 结果出来前，本阶段不应声称“可编译”或“FFTW 已从最终二进制排除”。
