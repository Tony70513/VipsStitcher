# VipsStitcher — 阶段 1 技术核查报告

- 核查日期：2026-12-23（UTC）
- 核查环境：Android 上的 DSH 容器（无 Xcode、无 macOS、无 iOS SDK）
- 核查方式：直接读取上游仓库的 `Package.swift`、README、许可证、发布资产列表，并下载 `vips-static-ios.zip` 核对 xcframework 内容；阅读 libvips 8.18.0 对应源码确认 API 语义。
- 本次**没有编译任何 iOS 代码**，也没有运行过拼接。所有“可编译 / 可运行 / 性能”结论都留到后续阶段用 GitHub Actions 和 iPad mini 6 实测。

---

## 0. 结论摘要

1. **技术路线可行**：VIPSKit 官方 SPM 集成 iOS 15+，Xcode 16+，提供动态库 Product；`vips-cocoa` v8.18.0 提供 iOS arm64 的静态/动态 xcframework。App 只需链接并嵌入 `VIPSKit`，**不要**再单独链接 `vips` 动态库，否则会重复链接两份 libvips。
2. **必须先修正依赖写法**：VIPSKit **没有任何 tag 或 GitHub Release**，README 里的 `from: "1.0.0"` 不可用。必须用 `branch: main` 或固定 `revision`（建议固定到本次核查的 `aa96d5c876e611b820696fdfac542b6735a18a0c`）。
3. **拼接 API 的真实行为与 VIPSKit 注释不一致**：`joinedHorizontally/joinedVertically` 底层是 `vips_join(..., NULL)`，默认 `expand = false`。高度不同时横向拼接的结果高度是**较小值**（高图被静默裁掉），不是 VIPSKit 注释写的“最大值”。因此必须在调用前校验尺寸，禁止把不等尺寸交给 `joinedHorizontally/joinedVertically`。
4. VIPSKit **没有封装 `arrayjoin`**，也没有暴露 `join` 的 `expand / shim / background / align` 参数。网格用“行内横向 join → 行间纵向 join”的链式方案即可；只要提前强制“行高一致、每列宽度跨行一致”，就不会触发 join 的裁切或黑边填充。
5. **PNG 读取访问模式已核实**：发布版 libvips 使用 libpng 加载器（不是 spng）。非交错 PNG 标记为 `VIPS_FOREIGN_SEQUENTIAL`，可以按行流式读取；**交错（Adam7）PNG 标记为 `VIPS_FOREIGN_PARTIAL`，会被整体解压到内存缓冲区**。因此大图处理必须使用 `contentsOfFileSequential:`，并在导入时用 IHDR 的 interlace 字节识别 interlaced PNG，明确拒绝或警告。
6. **进度与取消是硬缺口**：VIPSKit 公开 API 没有 progress、没有 kill/cancel；`async` 方法只是 `Task.detached`，不响应任务取消，也不能中断正在执行的 `vips_pngsave`。按要求“取消时正确终止”需要在阶段 7 之前做选择：最小化 fork VIPSKit 暴露 `vips_image_set_kill`，或接受“阶段状态 + 完成后丢弃”的降级方案。**当前不满足 8.14 的强要求，已明确暴露，不隐瞒。**
7. **许可证比 README 描述更复杂**：VIPSKit 声称动态框架满足 LGPL-2.1；但其发布的 `vips-static` 二进制里实际静态包含 **FFTW 3.3.10（GPL-2.0-or-later）** 与 **libheif（LGPL-3.0）**。公开分发 IPA 时，最稳妥的做法是把整个 VipsStitcher 以 **GPL-3.0-or-later** 发布并提供完整对应源码；否则需要自建不含 FFTW 的 vips 二进制。需要你确认许可证策略。
8. **iOS 15 目标可行**：Apple 官方系统要求表显示 Xcode 26.6 支持 iOS 15–26.5，macOS 26 runner 默认 Xcode 26.6；VIPSKit 要求 Xcode 16+，不会冲突。
9. VIPSKit 不公开像素格式、位深、色彩解释（interpretation）。位深/PNG 类型需自行解析 IHDR；不要用 `withPixelData` / `cgImage` 做元数据检查，它们会转成 sRGB 8-bit。
10. 阶段 1 **没有**验证：真实 iOS arm64 编译、SPM 解析、动态框架嵌入、SideStore 重签名、31,680 × 4,320 实机处理、内存峰值、耗时。这些必须在阶段 2/3/8/9 实测。

---

## 1. 上游仓库核查结果

### 1.1 VIPSKit

| 项目 | 核查结果 |
|---|---|
| 仓库 | https://github.com/TimOliver/VIPSKit |
| 默认分支 | `main` |
| 最新提交（核查时） | `aa96d5c876e611b820696fdfac542b6735a18a0c`，2026-02-15 |
| tag / Release | **无任何 tag，无 Release** |
| README 声明 | iOS 15+ / macOS 12+ / visionOS 1.0+；Xcode 16+（Swift 6.0+） |
| `Package.swift` tools | `swift-tools-version: 5.9` |
| `platforms` | `.iOS(.v15)`, `.macOS(.v12)`, `.visionOS(.v1)` |
| Product | `.library(name: "VIPSKit", type: .dynamic, targets: ["VIPSKit"])` |
| 依赖 | `vips-cocoa`，`from: "8.18.0"` |
| C shim | `CVIPS` target 依赖 `vips-static`（不是 `vips` 动态 product） |
| 额外链接 | `libz`、`libiconv`、`libresolv`、`libc++`（由 CVIPS 的 linkerSettings 处理） |
| 许可证 | README 与 LICENSE 标注 LGPL-2.1 |

**含义**：官方推荐的 Xcode 集成方式就是只依赖 VIPSKit。VIPSKit 自己把 libvips 静态链接进动态框架，以达到“动态链接”目的；App 侧不应再加 `vips` 动态 product，否则运行时会加载/链接两份 libvips。

**SPM 版本写法修正**：`project.yml` 中应使用固定 revision：

```yaml
packages:
  VIPSKit:
    url: https://github.com/TimOliver/VIPSKit.git
    revision: aa96d5c876e611b820696fdfac542b6735a18a0c
```

而不是 README 的 `from: 1.0.0`。`from:` 会因仓库没有版本 tag 而解析失败。已确认 XcodeGen 支持 `revision`。

### 1.2 vips-cocoa

| 项目 | 核查结果 |
|---|---|
| 仓库 | https://github.com/TimOliver/vips-cocoa |
| tag | `v8.18.0`（commit `987c467028a20f4813523f6c821a037adc1f8ae0`） |
| Release | v8.18.0，发布于 2026-02-14 |
| `Package.swift` | 两个 binaryTarget：`vips`（动态，`vips-dynamic.zip`）和 `vips-static`（静态，`vips-static.zip`） |
| checksum（静态） | `66495f4016c3658d23250a98576711aaf69308625692b9e1918945c5a35f75cf` |
| checksum（动态） | `95e8771b208f3ce4257991eed6e9efd69f7bd26775b701aacf45ea805e77b88b` |
| 平台 | iOS 15.0 / macOS 12.0 / visionOS 1.0 |
| iOS 设备架构 | arm64 |
| iOS 模拟器 | arm64 + x86_64 |
| Mac Catalyst | arm64 + x86_64 |

本次实际下载了 `vips-static-ios.zip`（49,770,189 bytes）并核对：

- 包含 `ios-arm64`（arm64）、`ios-arm64_x86_64-simulator`、`ios-arm64_x86_64-maccatalyst` 三个 slice；
- 二进制是 `libvips.a`（static archive）；
- `Scripts/env.sh` 中 `IOS_MIN_VERSION="15.0"`，`Scripts/cross-files/ios.ini` 使用 `-mios-version-min=15.0`；
- libvips 版本 8.18.0；依赖库版本包含 libpng 1.6.54、libwebp 1.6.0、libjxl 0.11.1、libheif 1.21.2、libtiff 4.7.1、libexif 0.6.25、lcms2 2.18、**FFTW 3.3.10** 等。

**重要**：VIPSKit 的 `CVIPS` target 依赖 `vips-static`，所以 App 最终只有 `VIPSKit.framework` 这一个动态框架；`vips.xcframework` 是被静态并入 VIPSKit 的，不应再嵌入。

### 1.3 libvips

| 项目 | 核查结果 |
|---|---|
| 版本 | 8.18.0（vips-cocoa Release 中的版本） |
| 许可证 | LGPL-2.1-or-later（LICENSE 为 LGPL 2.1 文本；源码头声明 "version 2.1 ... or any later version"） |
| PNG 读 | 发布产物使用 libpng 加载器（`pngload`），未编入 spng（在 `libvips.a` 中找不到 `spng_decode_row`，能找到 `png_read_row`） |
| PNG 写 | libpng（`pngsave`） |
| 版本兼容 | 与 vips-cocoa v8.18.0 的预编译产物一致 |

### 1.4 Xcode / Swift / XcodeGen / GitHub Actions

| 项目 | 核查结果 |
|---|---|
| Apple 官方系统要求 | Xcode 26.6 支持部署目标 iOS 15–26.5，Swift 编译器 6.3，语言模式 Swift 6/5/4.2/4 |
| GitHub Actions runner | `macos-26`（arm64），镜像 20261215.0569.1，默认 Xcode 26.6；`macos-15` 镜像也可用，默认 Xcode 16.4 |
| 选定 runner | `macos-26`，显式选择 Xcode 26.6 |
| XcodeGen | 最新 2.49.1（2026-12-10），支持 `packages` + `revision` |
| 参考 workflow | `Jeho974/ipa-build-template`：`xcodebuild archive` + `CODE_SIGNING_ALLOWED=NO`，再把 `.app` 放进 `Payload/` 压缩为未签名 IPA |

**结论**：最低 iOS 15、Swift 6 语言模式、XcodeGen 工程均可在此 runner 上尝试；但**必须等阶段 2/3 的 CI 真正跑通**才能确认。

---

## 2. VIPSKit 公共 API 核查（逐项）

以下 API 来自下载的源码（`VIPSImage.swift`、`VIPSImage+*.swift`、`VIPSError.swift`、`CVIPS.c`）。

### 2.1 初始化与资源控制

`VIPSImage.initialize()`：

- 调用 `vips_init("VIPSKit")`；
- 设置 cache：最多 100 个操作、50 MB、10 个打开文件；
- 设置 `vips_concurrency_set(1)`（单线程）。

公开的 `VIPSImage.Cache.maxOperations/maxMemory/maxFiles/clear()` 与 `VIPSImage.concurrency`、`VIPSImage.memoryUsage`、`VIPSImage.memoryHighWater` 可用于阶段 7 调优。**不要**把缓存设为无限大；也不能把 `initialize()` 当作线程安全的一次性初始化随意并发调用（App 侧要保证只初始化一次）。

### 2.2 加载

| 公开 API | 底层 | 语义 |
|---|---|---|
| `VIPSImage(contentsOfFile:)` | `vips_image_new_from_file(path, NULL)` | 随机访问；大 PNG 不建议 |
| `VIPSImage(contentsOfFileSequential:)` | `vips_image_new_from_file(path, "access", VIPS_ACCESS_SEQUENTIAL, NULL)` | 顺序访问；大 PNG 主路径 |
| `VIPSImage.imageInfo(atPath:)` | `cvips_image_new_from_file_sequential` + 读 header | 只取宽/高/格式，不解码像素 |
| `VIPSImage.thumbnail(fromFile:width:height:)` | `cvips_thumbnail` | 生成小预览；PNG 仍需解码原图，逐张串行执行 |
| `VIPSImage(data:)` | 从内存缓冲区加载 | 大文件禁止使用 |

约束：`imageInfo` 只返回宽/高/`VIPSImageFormat`，不返回 bands、ICC、orientation、位深。

### 2.3 元数据

公开可读：

- `width`、`height`、`bands`、`hasAlpha`
- `sourceFormat`、`loaderName`
- `orientation`（EXIF 1–8）
- `xResolution`、`yResolution`
- `pageCount`、`pageHeight`
- `exifData`、`xmpData`、`iccProfile`
- `metadataFields`、`getString/getInt/getDouble/getBlob`、`exifField(_:)`

**未公开**：

- 像素格式（uchar/ushort 等）
- 色彩解释（interpretation，如 sRGB / RGB16 / B_W）
- 位深
- 色彩空间名称（ICC 内容需要自行解析或只展示“有/无 + 字节数”）

因此阶段 2 之后需要一个小型 PNG IHDR/chunk 解析器，仅读取文件头（8 字节签名 + IHDR + chunk 列表），获取：

- width / height / bit depth / color type / interlace method
- 是否存在 `iCCP`、`sRGB`、`gAMA`、`cHRM`、`cICP`、`eXIf`
- （可选）tRNS 透明信息

**禁止**用 `withPixelData` 或 `cgImage` 做元数据检查：`withPixelData` 会先把图像转到 sRGB 并 cast 成 uchar，`cgImage` 也是显示路径，二者都会破坏“原样保留位深/颜色”的前提。它们只允许用于小尺寸缩略图预览。

### 2.4 裁切

`crop(x:y:width:height:) throws -> VIPSImage`（以及 `crop(_ rect:)`）：

- 底层 `vips_crop(pointer, &out, left, top, width, height, NULL)`；
- 出错时通过 `VIPSError.fromVips()` 抛出 libvips 的错误文本；
- `crop` 不会自动补边；越界/零尺寸会失败；
- 必须由 App 在调用前校验 `left/top >= 0`、`width/height > 0`。

### 2.5 拼接（最关键）

`joinedHorizontally(with:)` / `joinedVertically(with:)`：

- 底层 `vips_join(in1, in2, out, direction, NULL)`，所有可选参数都是默认值；
- `expand` 默认 **false**；
- 由 `join.c` 实现可确认：
  - 横向：输出高度 = `min(in1.height, in2.height)`；宽度 = 两者宽度之和；较矮的对齐方式为顶部（`align` 默认 LOW），**高出的部分被裁掉**；
  - 纵向：输出宽度 = `min(in1.width, in2.width)`；高度 = 两者高度之和；超出部分被裁掉；
  - 默认 `shim = 0`、`background = 黑色`，但在 `expand = false` 且尺寸校验通过时，输出中不会出现背景填充像素；
- VIPSKit 的文档注释写“高度为两者最大值”，与 libvips 源码行为不一致。**以实现为准**。
- VIPSKit **没有** `join(expand:shim:background:align:)` 的公开版本。

因此本项目的拼接前置校验必须是硬性的：

- Horizontal：所有输入（裁切后）高度必须相等；宽度可不同；输出宽 = 各宽之和。
- Vertical：所有输入（裁切后）宽度必须相等；高度可不同；输出高 = 各高之和。
- Grid：同一行内所有单元高度相等；同一列的所有单元宽度相等；行宽之和必须彼此相等。满足这些条件后，链式 join 不会发生任何隐式裁切/补黑。

`arrayjoin`：

- VIPSKit 公共 API 未封装；
- libvips 的 `arrayjoin` 默认 `hspacing/vspacing = 最大宽/高`，会**裁切**每个输入到统一格子；`shim=0`、`background=黑色`；可通过设置明确的 spacing 避免裁切，但 VIPSKit 不暴露；
- 第一版不引入 `arrayjoin`，也不需要自写 C 桥接；用已验证的链式 `join` + 尺寸校验即可达到“不缩放、不裁切、不补边”的语义。

### 2.6 保存

`write(toFile:path, format: .png)` → `cvips_pngsave(pointer, path)` → `vips_pngsave(in, filename, NULL)`。

已核实的默认行为：

- PNG 无损写入；
- `compression` 默认 6，`interlace` 默认 false；
- `bitdepth` 未显式指定时按输入 interpretation 自动选择 8 或 16（RGB16/GREY16 → 16），所以 16-bit 输入不会因默认值被降到 8-bit；
- `VipsForeignSave` 的 `keep` 默认是 `KEEP_ALL`，PNG 写出时 ICC Profile 默认保留（`pngsave` 侧没有强制 strip）；
- 输出文件路径由调用方提供；大输出必须走文件写入，**禁止** `data(format:.png)`（会把整张 PNG 读进内存）。

**尚未实测**：链式 `join` 之后 ICC/EXIF 等元数据是否完整地从第一张图传到输出（`join → insert` 使用 `vips_image_pipeline_array`，预期从第一个输入复制字段，但必须用 CI 测试断言）。

### 2.7 错误处理

- 所有失败都会抛 `VIPSError`，其 `message` 来自 `vips_error_buffer()`；
- 没有错误码分类；
- libvips 错误缓冲是全局的，因此任务必须串行执行，并在捕获错误后立即读取信息；不要并行跑多个 vips 操作再统一报错；
- 需要由 App 层把错误映射为中文提示（文件无法读取、尺寸不一致、ICC 不一致、裁切非法、磁盘不足、用户取消等）。

### 2.8 进度与取消

- 没有任何 progress API，也没有 `vips_image_set_kill` / cancel API；
- `async` 版本只是 `Task.detached` 包一层，**不检查 `Task.isCancelled`**，取消外部 Task 不会取消内部 vips 计算；
- `vips_pngsave` 是一次同步的整图评估，没有在公开 API 层面拆分进度或中断的钩子；
- 目前只能做到“导入/裁切/校验阶段看到细化状态”，开始写 PNG 后只有“正在编码 PNG”阶段状态；取消只能标记意图并在写完后删除输出，**不满足“正确终止处理”**。

需要在阶段 7 前决定：

- 方案 A（推荐用于满足强要求）：维护一个最小 VIPSKit fork，仅在 `CVIPS` 增加 `vips_image_set_kill` 等 1–2 个包装，并在 `VIPSImage` 暴露取消方法；在编码线程外调用 kill。是否能在 libpng 写出阶段及时中断，需要真机/CI 测试确认。
- 方案 B：保持上游 VIPSKit，接受“阶段状态 + 完成后丢弃”的降级；与需求 8.14 冲突，必须明确告知你。
- 方案 C：自己用 vips-cocoa 的**动态** vips.xcframework 写 C/ObjC 桥接，不使用 VIPSKit 的静态封装；但这会放弃 VIPSKit 的 Swift API，并需要严格避免与 VIPSKit 重复链接，改动大。

---

## 3. PNG 访问模式与内存（阶段 1 重点核查）

### 3.1 发布版使用哪个 PNG 加载器

- vips-cocoa 的依赖构建脚本列出的是 libpng 1.6.54，没有 spng 构建脚本；
- 在下载的 `vips-static-ios.zip` 的 `ios-arm64/libvips.a` 中：
  - 能找到 `png_read_row`、`vips_foreign_load_png`；
  - 找不到 `spng_decode_row`；
- 结论：**实际编入的是 libpng 加载器**（libvips 8.18 的 `pngload.c`，不是 `spngload.c`）。

### 3.2 非交错 PNG

`libvips/foreign/pngload.c` 的 `vips_foreign_load_png_get_flags_source()`：

```
if (vips__png_isinterlaced_source(source))
    flags |= VIPS_FOREIGN_PARTIAL;
else
    flags |= VIPS_FOREIGN_SEQUENTIAL;
```

- 非交错 PNG：标记为 sequential，libpng 可按行读取，进入 libvips 的流水线；配合 `VIPS_ACCESS_SEQUENTIAL`，理论上可以做到低内存流式处理；
- 交错（Adam7）PNG：标记为 partial，无法顺序读取，libvips 会走整体加载路径（与 spng 路径相同思路：先放入内存缓冲区）；对 31,680 × 4,320 这类图像这是不可接受的；
- 因此必须：
  1. 导入时解析 IHDR 的 interlace byte（PNG 文件偏移 28）；
  2. 对 interlaced PNG 给出明确错误或警告，默认拒绝大尺寸交错 PNG；
  3. 所有大图统一用 `VIPSImage(contentsOfFileSequential:)`，不用默认 `contentsOfFile:`；
  4. 不把多张图并行解码，不让缩略图与正式任务并发。

**注意**：这是源码结论，尚未在 iPad 上实测。libvips 的顺序读取 + `join` 链是否能稳定流式工作，必须在阶段 5/7 用真实大图验证。

### 3.3 16-bit 与 PNG 类型

- `pngsave` 会根据输入 interpretation 自动选 8/16，因此 16-bit 输入在 VIPSKit 路径下可保留 16-bit；
- 但 VIPSKit 不暴露输入位深，必须解析 IHDR；
- 非交错 1/2/4-bit 灰度或调色板 PNG 会被 libvips 展开成 8-bit（或 RGB），这属于表示形式转换，不是保持原始位深/类型；
- 建议 v1 支持范围（明确提示并拒绝其他类型）：
  - 8/16-bit，color type 0（gray）、2（RGB）、4（gray+alpha）、6（RGBA）；
  - 对 palette（3）、1/2/4-bit、interlaced PNG 明确拒绝并给出原因；
  - 这样可严格满足“不自动缩放、不自动裁切、不改变像素内容”的目标；
  - 若后续需要支持调色板/低位深，再单独设计显式转换提示。

### 3.4 目标尺寸的量级

目标输出：31,680 × 4,320 = **136,857,600 像素**。

| 像素格式 | 原始字节 | 约 MiB |
|---|---:|---:|
| RGB 8-bit | 410,572,800 | 391.6 |
| RGBA 8-bit | 547,430,400 | 522.1 |
| RGB 16-bit | 821,145,600 | 783.1 |

- 这张图不可能整张放进内存（更不可能同时放 16 张输入的原图）；
- 若使用流式流水线，实际内存应主要由 libvips 的条带缓存、PNG 解码缓冲和输出编码缓冲决定；具体数值必须以真机 `vips_tracked_get_mem_highwater()` 和系统内存日志为准；
- 不能因为“用了 libvips”就承诺不闪退；必须做 4GB 设备实测。

### 3.5 是否需要磁盘中间格式

- 正常路径（非交错 8/16-bit PNG + 顺序读取 + 链式 join）：**理论上不需要**中间文件，直接 lazy pipeline → 最终 `pngsave`；
- 仅当实测发现某些输入（例如交错 PNG、异常 PNG、顺序读取失败）导致内存飙升时，才考虑：
  - 把输入逐张转成非交错、无压缩或低压缩的临时 PNG/TIFF；
  - 转换必须逐张进行，且不得改变像素内容；
  - 最终输出仍为 PNG；
- 第一版不引入中间格式，先验证直接流水线；阶段 7 根据实测再决定。

---

## 4. 拼接与网格的校验规则（基于实际 API）

### 4.1 Horizontal

- 输入数量 ≥ 2（或允许 1 张，由 UI 决定）；
- 所有裁切后图像 `bands` 相同、位深相同、PNG 颜色类型大类相同、ICC 一致；
- 所有裁切后图像高度相等；
- 输出宽 = Σ width，高 = 共同高度；
- 不做缩放、不做裁切、不加间距、不补边。

### 4.2 Vertical

- 所有裁切后图像宽度相等；
- 输出高 = Σ height，宽 = 共同宽度；
- 其余同上。

### 4.3 Grid

- `rows × cols` 由用户输入（v1 至少支持 2×2、3×3、4×4，且允许一般行列数）；
- 图片顺序即左到右、上到下；
- 需要校验：
  - 每行内所有图像（裁切后）高度相等；
  - 每列跨所有行的图像（裁切后）宽度相等；
  - 所有图像 bands/位深/颜色类型/ICC 一致；
  - 若某行/列不满足，明确指出 `row i`/`column j` 不兼容，禁止开始；
- 拼接算法：
  1. 每行横向链式 `joinedHorizontally`（行内高度一致，不会裁切）；
  2. 行与行纵向 `joinedVertically`（列宽一致保证所有行总宽一致）；
  3. 输出尺寸 = Σ 列宽 × Σ 行高；
- 不提供自动缩放、自动裁切、自动留白、自动补黑。

### 4.4 Overlap Crop

- 默认关闭；
- 每张图独立设置 top / bottom / left / right 像素；
- 裁切后的尺寸 = `(w-left-right) × (h-top-bottom)`，必须都 > 0；
- 任何非法值（负数、超过图像、裁剪后零尺寸、总宽高溢出）直接禁止开始；
- 裁切在拼接之前执行（调用 `crop`），不自动猜测重叠宽度；
- UI 显示每张图裁切前/后尺寸，以及最终输出尺寸。

### 4.5 元数据一致性

导入时逐张读取（不解码像素）：

- 宽、高、bands、是否 alpha；
- PNG IHDR：位深、颜色类型、interlace；
- ICC：`iccProfile` 是否存在、字节是否完全一致；
- EXIF orientation：`orientation`（1–8）；
- 文件大小。

拦截规则（v1 建议）：

- 位深不同 → 拒绝（避免 libvips 隐式 cast）；
- bands 不同 → 拒绝（避免 bandalike 隐式扩带/丢 alpha）；
- PNG 颜色类型大类不同（如 RGB vs Gray）→ 拒绝；
- ICC 存在性不同或内容不同 → 拒绝（除非以后增加显式覆盖选项，且明确告知输出只保留第一张 ICC）；
- 尺寸规则不满足 → 拒绝；
- EXIF orientation：
  - 不自动旋转；
  - UI 对每张图显示 orientation；
  - 只有用户显式打开“应用 EXIF 方向”时才调用 `autoRotated()`，且该操作会改变该图宽高，需在裁切/尺寸校验前进行；
  - 不应用时保留原始像素方向，并在 UI 显示“未应用方向信息”。

---

## 5. 内存、磁盘与临时文件策略（计划，尚待实测）

1. 只允许一个拼接任务运行；libvips 内部线程固定为 1；App 侧不并行解码。
2. `VIPSImage.initialize()` 只调用一次；任务开始时按需收紧 `Cache.maxMemory` / `maxOperations` / `maxFiles`（具体值阶段 7 实测后定，不做“无限缓存”）。
3. 大图加载用 sequential；缩略图逐张生成并只保留小图；拼图完成后不把结果读回 `UIImage`。
4. 预览页用输入缩略图 + SwiftUI 布局合成，不加载完整结果图；结果仅显示文件信息/尺寸。
5. 导入时把 security-scoped URL 指向的文件复制到应用临时工作目录，复制完立即 `stopAccessingSecurityScopedResource()`；不长期持有外部 URL 权限。
6. 每次任务创建独立临时目录（UUID），任务结束/取消/失败时清理；App 启动时清理残留。
7. 运行前检查可用磁盘：至少 `输入文件大小总和 + 预估输出原始字节 + 安全余量`。31,680 × 4,320 的 RGB 8-bit 原始数据约 391.6 MiB，输出 PNG 实际大小未知（取决于压缩），因此余量不能太小。
8. 输出尺寸用 Int64 计算，检查：
   - 单边 ≤ Int32.max（libvips 使用 int）；
   - 宽 × 高不溢出 Int64；
   - 像素总数超过设定阈值（例如 5 亿像素）时先警告/阻止，阈值可调；
   - 任何溢出直接报错，不开始任务。
9. 监听 `UIApplication.didReceiveMemoryWarningNotification`，提示/记录；不保证系统不杀进程。
10. 取消：见 2.8，当前是未解决项；在未决定 fork 前，只能做到阶段状态、任务结束后清理。

---

## 6. 许可证与分发（重点风险）

### 6.1 事实

- VIPSKit：README 声明 LGPL-2.1，LICENSE 为 LGPL 2.1 文本。
- vips-cocoa：README 称 build system MIT，但 LICENSE 文本是 LGPL-2.1；v8.18.0 的 `Scripts/env.sh` 构建了 `FFTW 3.3.10`、libheif 1.21.2、libtiff、libexif、lcms2 等。
- `Scripts/build-libvips.sh` 中 `-Dfftw=enabled`、`-Dheif=...`，`Scripts/create-xcframework.sh` 将 `libfftw3.a` 合并进 `libvips.a`。
- 在发布的 `vips-static-ios.zip` 的 `ios-arm64/libvips.a` 中可找到 `fftw_plan_dft` 和 `heif_context_alloc` 符号。
- FFTW 官方许可：GPL-2.0-or-later（https://www.fftw.org/doc/License-and-Copyright.html）；源码构建脚本明确 `-Dfftw=enabled` 并把 `libfftw3.a` 静态并入。
- libheif 1.21.2：LGPL-3.0（其 COPYING 为 LGPLv3 文本）。
- 因此，VIPSKit 的动态框架虽然满足“对 LGPL 部分可替换”的形式，但其中包含 GPL 的 FFTW，**不能仅按 LGPL-2.1 的义务处理**。

### 6.2 建议

- **方案 A（最快，推荐先确认）**：VipsStitcher 整体以 **GPL-3.0-or-later** 发布，公开完整源码、构建脚本、许可证文本、上游源码链接与修改说明；SideStore IPA 也随源码公开。GPL-3.0 与 GPL-2.0-or-later 的 FFTW 兼容，也覆盖 LGPL-3.0 的 libheif。这不影响“完全免费、无广告/内购”。
- **方案 B（想要 LGPL-only/闭源分发时）**：自建 vips-cocoa，关闭 `fftw`（可能还需关闭不需要的 heif/jxl/webp 等），生成不含 GPL 组件的静态 xcframework，再让 VIPSKit 引用该二进制；或者在 CI 里用 vips-cocoa 脚本重建。工作量明显更大，且会把构建时间拉长很多。
- 在最终分发前，建议让律师/合规人员复核；本报告不是法律意见。

**需要你确认**：是否接受 GPL-3.0-or-later 方案，还是要求做“去 FFTW”的自建二进制。

---

## 7. 构建与 IPA 计划（阶段 2/3/8 实施，阶段 1 未执行）

1. `project.yml`（XcodeGen，2.49.1）：
   - iOS application，`deploymentTarget: iOS 15.0`；
   - `SWIFT_VERSION: 6.0`；
   - `TARGETED_DEVICE_FAMILY: 2`（iPad）；
   - `GENERATE_INFOPLIST_FILE: NO`，使用 `Supporting/Info.plist`；
   - package `VIPSKit` 固定 revision；
   - 目标依赖 `package: VIPSKit, product: VIPSKit, embed: true`；
   - 测试 target（XCTest）用于阶段 4/5/6 的逻辑测试。
2. GitHub Actions（`macos-26`，Xcode 26.6）：
   - `xcodegen generate`；
   - `xcodebuild -resolvePackageDependencies`，保留日志；
   - Release `xcodebuild archive`（或 build）到 `iphoneos`，`CODE_SIGNING_ALLOWED=NO`；
   - 断言：`VipsStitcher.app/Frameworks/VIPSKit.framework` 存在、无重复框架、`otool -L` 无缺失动态库、二进制为 arm64、最低系统版本为 15.0；
   - 打包 `Payload/VipsStitcher.app` 为未签名 IPA；
   - 上传 artifact；失败时上传完整 `xcodebuild` 日志和 DerivedData 诊断信息；
   - 不要求付费账号、不添加特殊 entitlements；
   - 可选：模拟器测试（不能替代真机测试）。
3. SideStore：
   - 未签名 IPA 可被 SideStore 重签名；App 不使用通知/App Group 等受限能力；
   - 仍需在阶段 9 真机安装验证。

**尚未验证的构建风险**：

- XcodeGen 对 SPM **动态库 Product** 的嵌入行为（`embed: true` 是否生成正确的 Embed Frameworks phase）需要在阶段 3 的 CI 中用 `otool -L`/`Frameworks/` 目录检查确认；
- VIPSKit 的 `Package.swift` 使用 `internal import`（AccessLevelOnImport upcoming feature），要求 Xcode 16+ 编译器；Xcode 26.6 满足，但“实际能编译”需 CI 验证；
- VIPSKit 没有 tag，如果 GitHub 未来重写 main 历史，固定 revision 仍可复现，但需保留 `Package.resolved`；
- 不能把模拟器编译成功当成真机成功，也不能把 IPA 打包成功当成拼接功能验证。

---

## 8. UI 与 iOS 15 约束（阶段 2 设计输入）

- 最低 iOS 15：不能使用 `NavigationStack`（iOS 16+）、`ShareLink`（iOS 16+）、`Grid`（iOS 16+）等；使用 `NavigationView` / `LazyVGrid` / `UIDocumentPickerViewController` 或 `.fileImporter`（iOS 14+）。
- 导入：系统文件选择器多选；对 security-scoped URL 调用 `startAccessingSecurityScopedResource()`，复制到临时目录后 `stop...()`；不在主线程做文件复制/解码；重复导入按文件标识/内容哈希去重（具体策略阶段 2 设计）。
- 导出：系统文件选择器（`UIDocumentPickerViewController(forExporting:)`，或在 iOS 15 可用的导出方式），保存临时输出文件；不要用会整文件读入内存的 `FileDocument` 实现。
- 三页：主页（导入/模式/行列/排序/输出格式）、预览（缩略图/顺序/裁切/预计尺寸）、处理（阶段状态/已处理数量/取消/导出）。进度不伪造百分比。
- iPad mini 6 尺寸适配；横竖屏都要可用。

---

## 9. 阶段 1 已生成文件

- `VipsStitcher/docs/phase1-technical-verification.md`（本文件）

## 10. 已验证内容

- [x] VIPSKit 仓库结构、Package.swift、动态 Product、iOS 15 平台、依赖关系。
- [x] VIPSKit 无 tag/Release，README 的 `from: 1.0.0` 不能直接使用。
- [x] vips-cocoa v8.18.0 发布资产与静态 iOS xcframework 的 slice/arm64/部署目标 15.0。
- [x] VIPSKit 的 `initialize`、加载、crop、join、保存、元数据、错误 API 的真实实现。
- [x] `vips_join` 默认行为（min 尺寸裁切、无 expand/shim/background 暴露）。
- [x] VIPSKit 未封装 `arrayjoin`；网格需链式 join。
- [x] 发布版 libvips 使用 libpng 加载器；非交错 = sequential，交错 = partial（整图内存）的源码逻辑。
- [x] pngsave 默认 bitdepth 自动、keep metadata、ICC 保留相关代码路径。
- [x] VIPSKit 公开 API 缺少 progress / cancel。
- [x] 发布产物包含 FFTW 与 libheif 符号；GPL/LGPL 许可证事实。
- [x] Xcode 26.6 支持 iOS 15–26.5；GitHub Actions `macos-26` 默认 Xcode 26.6。
- [x] XcodeGen 2.49.1 支持 package revision。

## 11. 尚未验证 / 待阶段 2+ 验证

- [ ] 阶段 2：XcodeGen 生成工程、`xcodebuild` 编译空 SwiftUI 工程、SPM 解析日志。
- [ ] 阶段 3：VIPSKit 真正链接 iOS arm64；`VIPSKit.framework` 被正确嵌入 App；无重复 libvips；`otool -L` 无缺失库。
- [ ] 阶段 4：两张 PNG 横向/纵向拼接，输出像素与输入完全一致（含 ICC/alpha）。
- [ ] 阶段 5：2×2 / 3×3 / 4×4 网格与排序、尺寸/band/ICC 校验。
- [ ] 阶段 6：重叠裁切、非法裁切拒绝、EXIF orientation 显式开关。
- [ ] 阶段 7：大图内存/磁盘/耗时实测；直连流水线是否真的低内存；取消机制（fork 与否）。
- [ ] 阶段 8：未签名 IPA 结构、SideStore 重签名安装。
- [ ] 阶段 9：iPad mini 6 真机，31,680 × 4,320 目标尺寸实测（当前没有任何实测数据）。

## 12. 需要你确认的两个决策

1. **许可证**：接受 VipsStitcher 以 GPL-3.0-or-later 发布（推荐，最省事），还是要求自建“去 FFTW”的 vips 二进制以尽量只受 LGPL 约束？
2. **取消能力**：阶段 7 是否允许维护一个最小 VIPSKit fork（仅暴露 kill/取消，必要时加进度钩子），以满足“取消时正确终止处理”；还是接受阶段状态 + 完成后丢弃的降级方案？

> 在收到确认前，阶段 2 可以先用“空 SwiftUI 工程 + 固定 revision 的依赖声明”推进；但阶段 3 集成前必须知道许可证与取消策略，避免返工。

---

## 13. 参考来源（核查时访问）

- VIPSKit 仓库：https://github.com/TimOliver/VIPSKit
- VIPSKit Package.swift（固定提交）：https://github.com/TimOliver/VIPSKit/blob/aa96d5c876e611b820696fdfac542b6735a18a0c/Package.swift
- VIPSKit 核心源码：https://github.com/TimOliver/VIPSKit/tree/aa96d5c876e611b820696fdfac542b6735a18a0c/Sources
- vips-cocoa 仓库：https://github.com/TimOliver/vips-cocoa
- vips-cocoa v8.18.0 发布：https://github.com/TimOliver/vips-cocoa/releases/tag/v8.18.0
- vips-cocoa Package.swift：https://github.com/TimOliver/vips-cocoa/blob/v8.18.0/Package.swift
- vips-cocoa 构建环境：https://github.com/TimOliver/vips-cocoa/blob/v8.18.0/Scripts/env.sh
- vips-cocoa libvips 构建脚本：https://github.com/TimOliver/vips-cocoa/blob/v8.18.0/Scripts/build-libvips.sh
- libvips join.c：https://github.com/libvips/libvips/blob/v8.18.0/libvips/conversion/join.c
- libvips arrayjoin.c：https://github.com/libvips/libvips/blob/v8.18.0/libvips/conversion/arrayjoin.c
- libvips pngload.c：https://github.com/libvips/libvips/blob/v8.18.0/libvips/foreign/pngload.c
- libvips pngsave.c：https://github.com/libvips/libvips/blob/v8.18.0/libvips/foreign/pngsave.c
- libvips join 文档：https://www.libvips.org/API/current/method.Image.join.html
- libvips arrayjoin 文档：https://www.libvips.org/API/current/method.Image.arrayjoin.html
- Apple Xcode 系统要求：https://developer.apple.com/xcode/system-requirements
- GitHub Actions macOS runner 镜像：https://github.com/actions/runner-images
- XcodeGen：https://github.com/yonaskolb/XcodeGen
- ipa-build-template：https://github.com/Jeho974/ipa-build-template
- FFTW 许可证：https://www.fftw.org/doc/License-and-Copyright.html
- libheif：https://github.com/strukturag/libheif
- Apple UIDocumentPickerViewController：https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller
