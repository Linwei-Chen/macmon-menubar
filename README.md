# macmon-menubar

把 [macmon](https://github.com/vladkens/macmon)（Apple Silicon 性能监控 CLI）搬进 macOS 顶部菜单栏：**每秒实时显示 CPU/GPU 温度、功耗，点开看完整详情**。无需占用终端窗口，跑推理、剪视频、编译代码时随时瞟一眼机器状态。

![菜单栏效果](screenshots/title.png)

```
CPU 55° 11W        ← 第一排：CPU 温度 + 功耗
GPU 56° 61W        ← 第二排：GPU 温度 + 功耗
```

## 为什么做这个

macmon 是优秀的终端监控工具，但它得占一个终端窗口。而大多数时候你只想要菜单栏上的一小块常驻信息：GPU 现在多少度、烧了多少瓦。

现成的 iStat Menus 等方案要么收费、要么看不到 Apple Silicon 的细粒度数据（GPU 逐簇功耗、ANE、内存压力、双 die 逐核使用率）。macmon-menubar = macmon 的完整数据 + 菜单栏的随手可见，全部免费开源。

## 功能

- **实时标题栏**：CPU/GPU 温度、功耗、使用率、内存、总功耗、风扇、电池，共 10 个显示项，点菜单即开即关，排版自动均衡（不会出现某排空着）
- **完整详情下拉**：P/E 核分簇使用率与频率（支持 Ultra 双 die 逐核）、GPU 频率与显存占用、内存压力与 Swap、风扇转速、功耗分解（CPU/GPU/ANE/内存/加速单元）、网络与磁盘吞吐
- **温度告警**：CPU 或 GPU 超过 80°C 标题变橙，超过 90°C 变红
- **1 秒刷新**，开机自启，纯本地运行（零网络请求）
- **断线自恢复**：采集进程崩溃由 launchd 自动拉起；菜单栏检测到数据过期会显示 ⚠️ 并提供一键重启

## 工作原理

```
┌─────────────────┐    每秒 JSON     ┌──────────────┐    每秒读取    ┌─────────────┐
│  macmon pipe    │ ───────────────> │  state.json  │ ────────────> │ SwiftBar    │
│ （LaunchAgent   │   原子写入        │  （本地缓存） │   毫秒级开销   │ 菜单栏插件   │
│  常驻守护进程） │                  └──────────────┘               └─────────────┘
└─────────────────┘                                                   渲染成高清图片
```

- **采集与显示分离**：常驻守护进程持续跑 `macmon pipe`，把最新一秒的完整 JSON 原子写入缓存文件；SwiftBar 插件每秒只做一次文件读取，开销极小。
- **标题用 PIL 渲染成图片**（关键设计，见下）；无 Pillow 时自动降级为文本标题。
- **下拉菜单**用 SwiftBar 原生文本渲染，中文、颜色、勾选状态全部支持。

### 技术要点：为什么标题是图片而不是文本

SwiftBar 原生支持标题行内用 `\n` 分两行，但其内置双行标题的**行距约为字号的 2 倍**（实测 8pt 字号行距 16.5pt，任何字体都一样，且无参数可调），观感是两行字被撑到菜单栏上下边缘。

本项目改为插件内用 Pillow 把文字渲染成 4x 高清图（行距 11pt，与系统其他菜单栏双排文字风格一致），通过 `image=<亮色base64>,<深色base64>` 传给 SwiftBar 并配合 `width/height` 参数缩放，实现：

- 行距、字距、行内居中完全自控
- 深浅色模式自动适配（分别渲染两套）
- 高温时直接渲染橙/红色文字
- 所有开启项按实际像素宽度自动均衡切成两行，行内居中，整图垂直居中

## 安装

### 前置依赖

| 依赖 | 用途 | 安装 |
|---|---|---|
| [macmon](https://github.com/vladkens/macmon) | 数据源 | `curl -sL https://raw.githubusercontent.com/vladkens/macmon/main/install.sh \| sh` |
| [SwiftBar](https://github.com/swiftbar/SwiftBar) | 菜单栏载体 | 从 [Releases](https://github.com/swiftbar/SwiftBar/releases) 下载 zip，**用 `ditto` 解压到 /Applications**（`cp -R` 会破坏签名） |
| Python 3 + [Pillow](https://pillow.readthedocs.io)（可选） | 高清标题 | `<你的python> -m pip install pillow`；没有也能跑，标题降级为文本 |

### 一键安装

```bash
git clone https://github.com/Linwei-Chen/macmon-menubar.git
cd macmon-menubar
./install.sh
```

脚本会检查依赖、把插件装到 `~/SwiftBar/`、注册采集守护 LaunchAgent（开机自启）、配置 SwiftBar 插件目录并启动。

### 卸载

```bash
./uninstall.sh
```

## 使用与自定义

- **点菜单栏文字** → 展开完整详情（CPU 逐核、GPU、内存、温度、风扇、功耗、吞吐）
- **点"菜单栏显示内容"里的任意项** → 立即开关该指标，配置持久化在
  `~/Library/Application Support/macmon-menu/config.json`
- **高温告警**：>80°C 橙、>90°C 红（阈值可改 `plugin/macmon.1s.sh` 里的 `hot` 判断）
- **采集进程异常**：标题变 `⚠️ macmon`，菜单里点"重启采集进程"

### 下拉菜单示例

```
Apple M4 Max · macmon v0.12
CPU
  总使用率 11.7%
  性能核 P（10 核） 4% · 2213 MHz
  芯片0 各核%:   1   1   0   1   1 ...
  能效核 E（4 核） 28% · 2767 MHz
GPU
  使用率 98.7% · 1598 MHz
  显存 48.2 / 96.0 GB
内存
  已用 61.3 / 128.0 GB（48%）
  内存压力 12%
温度
  CPU 61.2°C
  GPU 66.5°C
风扇
  fan0 2504 / 最大 3625 rpm
功耗
  整机 204.6 W
  CPU 13.4 W · GPU 114.2 W · 内存 20.6 W ...
吞吐
  网络 ↓ 12.3M/s · ↑ 795.8K/s
  磁盘 读 53.3K/s · 写 881.1K/s
─────────────────────────
菜单栏显示内容（点击开关）
  ✓ CPU 温度   ✓ GPU 温度   ✓ CPU 功耗   ✓ GPU 功耗
    CPU 使用率   GPU 使用率   内存占用   整机总功耗
    风扇转速     电池
```

## 典型使用场景

| 场景 | 建议配置 | 关注点 |
|---|---|---|
| **本地跑大模型推理/训练** | GPU 温度 + GPU 功耗 + 内存 | GPU 是否顶到温度墙降频、显存还剩多少 |
| **视频导出 / 编译** | CPU 温度 + CPU 功耗 + 风扇 | 散热是否压得住、风扇是否拉满 |
| **夏天给机器降火** | 整机总功耗 + 温度 | 后台有没有东西在偷烧电 |
| **日常挂机监控** | GPU 温度（单项） | 单行极简，温度异常一眼可见 |

## FAQ

**Q: 标题变成了行距很大的文本，不是图片？**
SwiftBar 执行插件时的 PATH 可能不含你装了 Pillow 的 Python。`install.sh` 会自动检测并改写插件 shebang；手动安装的话把插件第一行改成带 Pillow 的解释器路径即可。

**Q: SwiftBar 不显示插件？**
SwiftBar 的插件目录配置键是 `PluginDirectory`（不是 `pluginDirectoryPath`）。手动设置：
`defaults write com.ameba.SwiftBar PluginDirectory -string ~/SwiftBar` 后重启 SwiftBar。

**Q: 双芯片 Ultra（M3/M4/M5 Ultra）显示正确吗？**
正确。下拉菜单按 die 分组显示每个核心的使用率，功耗字段也区分两个 die 的数据源。

**Q: 菜单栏文字位置偏上/偏下？**
不同 macOS 版本菜单栏高度不同（实测 macOS 27 为 29.5pt）。插件里的 `nudge` 常量（默认 3px = 0.75pt）用于微调垂直位置，改小改大后菜单栏立即生效。

**Q: 数据存在哪？会联网吗？**
全部数据只在本机：`~/Library/Application Support/macmon-menu/`。整个项目零网络请求，macmon 本身也不需要联网。

## 文件结构

```
macmon-menubar/
├── README.md
├── LICENSE                 # MIT
├── install.sh              # 一键安装（依赖检查 + LaunchAgent + SwiftBar 配置）
├── uninstall.sh
├── plugin/
│   ├── macmon.1s.sh        # SwiftBar 插件（显示、菜单、自定义开关）
│   └── stream.sh           # 采集守护（macmon pipe → state.json）
└── screenshots/
    └── title.png
```

## 致谢

- [vladkens/macmon](https://github.com/vladkens/macmon) —— Sudoless 的 Apple Silicon 监控，本项目的数据源
- [swiftbar/SwiftBar](https://github.com/swiftbar/SwiftBar) —— 菜单栏插件框架

## License

MIT
