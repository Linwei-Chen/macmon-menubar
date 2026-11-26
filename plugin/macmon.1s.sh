#!/usr/bin/env python3
# macmon-menubar：macOS 菜单栏实时监控插件（SwiftBar）
#
# 标题实时显示 CPU/GPU 温度、功耗等指标（菜单里可自定义开关，自动均衡排版），
# 下拉菜单显示完整详情（逐核使用率、显存、风扇、功耗分解、网络/磁盘吞吐）。
# 数据来自 macmon pipe 的 JSON 输出，由常驻采集进程每秒写入本地缓存，
# 本插件每次刷新只读缓存文件，开销极小。
#
# 依赖：
#   - macmon: https://github.com/vladkens/macmon
#   - SwiftBar: https://github.com/swiftbar/SwiftBar
#   - Pillow（推荐，用于高清双排标题渲染；缺失时自动降级为文本标题）
#
# 注意：SwiftBar 执行插件时的 PATH 可能不含你常用的 Python。
# install.sh 会自动检测带 Pillow 的解释器并改写本文件的 shebang。
import json, os, sys, subprocess
from datetime import datetime, timezone

HOME = os.path.expanduser("~")
BASE = os.path.join(HOME, "Library", "Application Support", "macmon-menu")
STATE = os.path.join(BASE, "state.json")
CONFIG = os.path.join(BASE, "config.json")
PLUGIN = os.path.realpath(__file__)
LAUNCHD = f"gui/{os.getuid()}/com.user.macmon-menu"

DEFAULT_CONFIG = {
    "cpu_temp": True, "gpu_temp": True, "cpu_power": True, "gpu_power": True,
    "cpu_usage": False, "gpu_usage": False, "ram": False,
    "sys_power": False, "fans": False, "battery": False,
}
TOGGLES = [
    ("cpu_temp", "CPU 温度"), ("gpu_temp", "GPU 温度"),
    ("cpu_power", "CPU 功耗"), ("gpu_power", "GPU 功耗"),
    ("cpu_usage", "CPU 使用率"), ("gpu_usage", "GPU 使用率"),
    ("ram", "内存占用"), ("sys_power", "整机总功耗"),
    ("fans", "风扇转速"), ("battery", "电池"),
]

def load_config():
    cfg = dict(DEFAULT_CONFIG)
    try:
        with open(CONFIG) as f:
            cfg.update(json.load(f))
    except Exception:
        pass
    return cfg

def save_config(cfg):
    os.makedirs(BASE, exist_ok=True)
    tmp = CONFIG + ".tmp"
    with open(tmp, "w") as f:
        json.dump(cfg, f, indent=1)
    os.replace(tmp, CONFIG)

def toggle(key):
    cfg = load_config()
    if key in cfg:
        cfg[key] = not cfg[key]
        save_config(cfg)
    sys.exit(0)

def human_bytes(n):
    sign = "-" if n < 0 else ""
    n = abs(float(n))
    for unit in ("B", "K", "M", "G", "T"):
        if n < 1024 or unit == "T":
            return f"{sign}{n:.0f}{unit}" if unit == "B" else f"{sign}{n:.1f}{unit}"
        n /= 1024.0
    return f"{sign}{n:.1f}T"

def gb(n):
    return float(n) / (1024 ** 3)

def read_cache(name, fallback=""):
    p = os.path.join(BASE, name)
    try:
        if os.path.exists(p):
            return open(p).read().strip() or fallback
    except Exception:
        pass
    return fallback

def write_cache(name, value):
    try:
        os.makedirs(BASE, exist_ok=True)
        with open(os.path.join(BASE, name), "w") as f:
            f.write(value)
    except Exception:
        pass

def render_image_title(units, hot):
    """把若干显示单元自动均衡成最多两行、行内居中，渲染成高清图片作为 SwiftBar 标题
    （image=亮色模式base64,深色模式base64）。行距/居中完全自控，失败返回 False 由调用方兜底。

    为什么不用 SwiftBar 原生文本双行（标题行内 \\n）：其内置两行标题行距约为字号的
    2 倍（实测 8pt 字号行距 16.5pt，任何字体都一样且无参数可调），观感是上下贴边。
    图片方案行距 11pt 紧凑居中，与系统菜单栏其他双排文字风格一致。"""
    try:
        import base64, io
        from PIL import Image, ImageDraw, ImageFont
        S = 4                                # 4x 渲染，显示时缩回 → Retina 像素级清晰
        FONT_SIZE, PITCH = 8 * S, 11 * S
        SEP = " · "
        font = ImageFont.truetype("/System/Library/Fonts/Menlo.ttc", FONT_SIZE, index=0)
        cap_h = int(FONT_SIZE * 0.69)        # Menlo 大写高度 ≈ 0.69em
        pad_x, pad_y = 2 * S, 1 * S
        nudge = 3                            # 0.75pt：实测系统居中后需下移量（按菜单栏 29.5pt 校准）
        # 保持原有顺序，枚举切点，选两行宽度差最小的方案（≤1 项则单行）
        ws = [font.getlength(u) for u in units]
        sep_w = font.getlength(SEP)
        split = len(units)
        if len(units) > 1:
            best = None
            for i in range(1, len(units)):
                w1 = sum(ws[:i]) + sep_w * (i - 1)
                w2 = sum(ws[i:]) + sep_w * (len(units) - i - 1)
                if best is None or abs(w1 - w2) < best:
                    best, split = abs(w1 - w2), i
        rows = [SEP.join(units[:split]), SEP.join(units[split:])] if split < len(units) else [SEP.join(units)]
        rows = [r for r in rows if r]
        n = len(rows)
        W = int(max(font.getlength(r) for r in rows)) + pad_x * 2
        IMG_H = PITCH * (n - 1) + cap_h + pad_y * 2
        # 墨迹区在图内垂直居中，再整体下移 nudge
        base = (IMG_H - (PITCH * (n - 1) + cap_h)) // 2 + cap_h + nudge
        fills = [(0, 0, 0, 225), (255, 255, 255, 235)] if hot is None else [hot, hot]
        b64s = []
        for fill in fills:
            img = Image.new("RGBA", (W, IMG_H), (0, 0, 0, 0))
            dr = ImageDraw.Draw(img)
            for k, r in enumerate(rows):
                dr.text((W / 2, base + PITCH * k), r, font=font, fill=fill, anchor="ms")
            buf = io.BytesIO()
            img.save(buf, "PNG")
            b64s.append(base64.b64encode(buf.getvalue()).decode())
        print(f"| image={b64s[0]},{b64s[1]} width={W // S} height={IMG_H // S}")
        return True
    except Exception:
        return False

def main():
    args = sys.argv[1:]
    if args and args[0] == "toggle" and len(args) > 1:
        toggle(args[1])
    if args and args[0] == "restart":
        subprocess.run(["launchctl", "kickstart", "-k", LAUNCHD],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        sys.exit(0)

    cfg = load_config()

    # 芯片名与 macmon 版本（缓存，避免每次 sysctl / 起子进程）
    chip = read_cache("chip.txt") or "Apple Silicon"
    if not os.path.exists(os.path.join(BASE, "chip.txt")):
        try:
            chip = subprocess.run(["sysctl", "-n", "machdep.cpu.brand_string"],
                                  capture_output=True, text=True, timeout=2).stdout.strip() or chip
            write_cache("chip.txt", chip)
        except Exception:
            pass
    ver = read_cache("version.txt") or ""
    if not ver:
        try:
            ver = subprocess.run(["macmon", "--version"], capture_output=True,
                                 text=True, timeout=2).stdout.strip().split()[-1]
            write_cache("version.txt", ver)
        except Exception:
            ver = "?"

    # 读最新采样
    try:
        with open(STATE) as f:
            d = json.load(f)
        ts = datetime.fromisoformat(d["timestamp"])
        age = (datetime.now(timezone.utc) - ts).total_seconds()
    except Exception:
        d, age = None, 999

    if d is None or age > 5:
        print("⚠️ macmon | color=#FF3B30 font=Menlo-Regular size=13")
        print("---")
        print("采集进程未运行 | color=#FF3B30 disabled=true")
        print(f"重启采集 | shell='{PLUGIN}' param1=restart terminal=false refresh=1")
        return

    cpu_t = d.get("temp", {}).get("cpu_temp_avg")
    gpu_t = d.get("temp", {}).get("gpu_temp_avg")
    cpu_w, gpu_w, sys_w = d.get("cpu_power", 0), d.get("gpu_power", 0), d.get("sys_power", 0)
    cpu_u = d.get("cpu_usage_pct", d.get("cpu_scaled_ratio", 0)) * 100
    gpu_u = d.get("gpu_scaled_ratio", 0) * 100
    mem = d.get("memory", {})
    ram_pct = (mem.get("ram_usage", 0) / mem.get("ram_total", 1)) * 100 if mem.get("ram_total") else 0

    # ---- 标题：每个开启的显示项作为独立单元，交给渲染器自动均衡成两行 ----
    # CPU/GPU 各自指标合并为一个单元（标签和数值不拆散），其余独立，
    # 任何开关组合都不会出现空排。
    units = []
    cpu_subs, gpu_subs = [], []
    if cfg["cpu_usage"]: cpu_subs.append(f"{cpu_u:.0f}%")
    if cfg["cpu_temp"] and cpu_t is not None: cpu_subs.append(f"{cpu_t:.0f}°")
    if cfg["cpu_power"]: cpu_subs.append(f"{cpu_w:.0f}W")
    if cpu_subs: units.append("CPU " + " ".join(cpu_subs))
    if cfg["gpu_usage"]: gpu_subs.append(f"{gpu_u:.0f}%")
    if cfg["gpu_temp"] and gpu_t is not None: gpu_subs.append(f"{gpu_t:.0f}°")
    if cfg["gpu_power"]: gpu_subs.append(f"{gpu_w:.0f}W")
    if gpu_subs: units.append("GPU " + " ".join(gpu_subs))
    if cfg["ram"]:
        units.append(f"RAM {gb(mem.get('ram_usage', 0)):.0f}G")
    if cfg["sys_power"]:
        units.append(f"Σ {sys_w:.0f}W")   # 标题走 Menlo 图片渲染，避免中文字形缺失
    if cfg["fans"]:
        fans = d.get("fans") or []
        if fans: units.append(f"{fans[0].get('rpm', 0):.0f}rpm")
    if cfg["battery"] and (d.get("battery_percent") or not d.get("battery_plugged", True)):
        icon = "AC" if d.get("battery_plugged") else "BAT"
        units.append(f"{icon}{d.get('battery_percent', 0)}%")
    if not units:
        units = ["macmon"]

    hot = None
    if (cpu_t or 0) > 90 or (gpu_t or 0) > 90:
        hot = (255, 69, 58, 255)     # 红
    elif (cpu_t or 0) > 80 or (gpu_t or 0) > 80:
        hot = (255, 159, 10, 255)    # 橙

    if not render_image_title(units, hot):
        # 兜底：Pillow 不可用时退回纯文本双行（按顺序对半切）
        half = (len(units) + 1) // 2
        line1, line2 = " · ".join(units[:half]), " · ".join(units[half:])
        title = f"{line1} \\n {line2}" if line2 else line1
        color = ""
        if hot == (255, 69, 58, 255): color = " color=#FF453A"
        elif hot: color = " color=#FF9F0A"
        print(f"{title} | font=Menlo-Regular size=8 valign=-8.05{color}")

    # ---- 下拉详情 ----
    print("---")
    print(f"{chip} · macmon v{ver} | size=13 disabled=true")

    print("CPU | size=13 disabled=true")
    print(f"-- 总使用率 {cpu_u:.1f}%")
    for tier in d.get("cpu_tiers", []):
        name = {"P": "性能核 P", "S": "能效核 S", "E": "能效核 E"}.get(tier.get("label"), tier.get("label"))
        n = len(tier.get("cores", []))
        print(f"-- {name}（{n} 核） {tier.get('scaled_ratio', 0)*100:.0f}% · {tier.get('freq_mhz', 0)} MHz")
        dies = {}
        for c in tier.get("cores", []):
            dies.setdefault(c.get("die_id", 0), []).append(c)
        for die, cores in sorted(dies.items()):
            bars = " ".join(f"{c['active_ratio']*100:3.0f}" for c in cores)
            print(f"-- 芯片{die} 各核%: {bars}")

    print("GPU | size=13 disabled=true")
    print(f"-- 使用率 {gpu_u:.1f}% · {d.get('gpu_freq_mhz', 0)} MHz")
    print(f"-- 显存 {gb(d.get('gpu_mem_in_use', 0)):.1f} / {gb(d.get('gpu_mem_alloc', 0)):.1f} GB")

    print("内存 | size=13 disabled=true")
    print(f"-- 已用 {gb(mem.get('ram_usage', 0)):.1f} / {gb(mem.get('ram_total', 0)):.1f} GB（{ram_pct:.0f}%）")
    print(f"-- 内存压力 {mem.get('pressure_percent', 0)}%")
    if mem.get("swap_total"):
        print(f"-- Swap {gb(mem.get('swap_usage', 0)):.1f} / {gb(mem.get('swap_total', 0)):.1f} GB")

    print("温度 | size=13 disabled=true")
    if cpu_t is not None: print(f"-- CPU {cpu_t:.1f}°C{' | color=#FF3B30' if cpu_t > 90 else ''}")
    if gpu_t is not None: print(f"-- GPU {gpu_t:.1f}°C{' | color=#FF3B30' if gpu_t > 90 else ''}")

    fans = d.get("fans") or []
    if fans:
        print("风扇 | size=13 disabled=true")
        for f_ in fans:
            print(f"-- {f_['name']} {f_['rpm']:.0f} / 最大 {f_['max_rpm']:.0f} rpm")

    print("功耗 | size=13 disabled=true")
    print(f"-- 整机 {sys_w:.1f} W")
    for key, name in [("cpu_power", "CPU"), ("gpu_power", "GPU"), ("ane_power", "ANE"),
                      ("ram_power", "内存"), ("dcs_power", "加速单元"), ("gpu_ram_power", "显存")]:
        v = d.get(key) or 0
        if v > 0.05: print(f"-- {name} {v:.1f} W")
    if (d.get("dc_in_power") or 0) > 0.05: print(f"-- 外接供电 {d['dc_in_power']:.1f} W")
    if (d.get("display_power") or 0) > 0.05: print(f"-- 显示器 {d['display_power']:.1f} W")

    print("吞吐 | size=13 disabled=true")
    print(f"-- 网络 ↓ {human_bytes(d.get('net_in', 0))}/s · ↑ {human_bytes(d.get('net_out', 0))}/s")
    print(f"-- 磁盘 读 {human_bytes(d.get('disk_read', 0))}/s · 写 {human_bytes(d.get('disk_write', 0))}/s")

    if d.get("battery_percent") or not d.get("battery_plugged", True):
        st = "充电中" if d.get("battery_charging") else ("已接电源" if d.get("battery_plugged") else "电池供电")
        print(f"电池 {d.get('battery_percent', 0)}%（{st}）| size=13 disabled=true")

    print("---")
    print("菜单栏显示内容（点击开关）| size=13 disabled=true")
    for key, name in TOGGLES:
        mark = " checked=true" if cfg.get(key) else ""
        print(f"-- {name} | shell='{PLUGIN}' param1=toggle param2={key} terminal=false refresh=1{mark}")
    print("---")
    print(f"重启采集进程 | shell='{PLUGIN}' param1=restart terminal=false refresh=1")
    print(f"打开配置目录 | shell=open param1='{BASE}' terminal=false")
    print("macmon 项目主页 | href=https://github.com/vladkens/macmon")
    print("---")
    print("退出 SwiftBar | shell=osascript param1=-e param2='tell application \"SwiftBar\" to quit' terminal=false")

main()
