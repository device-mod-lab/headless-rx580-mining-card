# RX590矿卡 无硬解也能 GPU 加速看视频

> 2026-11-06。矿卡 UVD/VCE 编解码被 efuse 锁死（见主文档第15-18节），无法硬件解码视频。
> 但**解码**和**渲染**是两回事——本节记录：无硬解时如何用 GPU 加速视频**渲染**。

---

## 一、核心原理：解码 ≠ 渲染

| 环节 | 干什么 | 能否用 GPU | 说明 |
|---|---|---|---|
| **解码** | 压缩视频(H.264/HEVC)→原始帧 | ❌ 只能 CPU | UVD 被锁，硬解不可用 |
| **渲染** | YUV→RGB、缩放、锐化、色彩管理 | ✅ **GPU 着色器** | 这步能全甩给 GPU |

→ 解码必须 CPU，但解码完之后的所有处理（颜色转换、缩放、滤镜）
  **全部可以甩给 GPU 着色器**。CPU 只干解码，剩下 GPU 干，CPU 占用降低、画质更好。

**注意**：这不是硬解。压缩→帧这一步还是 CPU 软解。GPU 加速的是渲染那一步。

---

## 二、方案：mpv + libplacebo GPU 渲染

用 mpv 的 `vo=gpu-next`（基于 libplacebo），把视频渲染全走 GPU。

### 2.1 前提（本机已具备）

| 组件 | 状态 |
|---|---|
| libplacebo 349 | ✅ 已装（GPU 渲染引擎）|
| Vulkan (RADV POLARIS10) | ✅ 可用 |
| libEGL/libGL/mesa | ✅ 齐全 |

### 2.2 安装 mpv（网络慢的绕过法）

apt 源问题导致 `apt install mpv` 定位不到。绕过：从缓存列表确认 mpv 0.40.0
只缺 5 个小依赖 + 本体共 1.6MB，直接从 Aliyun 拉 .deb 用 dpkg 装：

```bash
# 需下载（仅1.6MB）：
# mpv, liblua5.2-0, libmujs3, libsixel1, libsndio7.0, libxpresent1
# 从镜像 pool 路径 curl 下载后：
sudo dpkg -i mpv_*.deb liblua5.2-0_*.deb libmujs3_*.deb \
             libsixel1_*.deb libsndio7.0_*.deb libxpresent1_*.deb
```

47 个依赖已装（含 libplacebo/libegl/ffmpeg 全套），只缺这 5 个小的。

### 2.3 GPU 渲染配置

`~/.config/mpv/mpv.conf`：

```ini
# GPU 加速视频渲染(解码仍CPU,颜色转换/缩放/滤镜全甩GPU)
vo=gpu-next
gpu-api=vulkan
hwdec=no
# 高质量缩放器(GPU着色器执行)
scale=ewa_lanczossharp
dscale=mitchell
cscale=ewa_lanczossharp
# 色彩管理走GPU
target-colorspace-hint=yes
```

- `vo=gpu-next`：用 libplacebo 渲染引擎
- `gpu-api=vulkan`：走 Vulkan 后端（RADV）
- `hwdec=no`：明确不用硬解（UVD 锁着，硬解不可用）
- `scale/cscale=ewa_lanczossharp`：高质量缩放，GPU 着色器执行

---

## 三、验证：GPU 真在渲染（非软渲染）

用 lavfi 生成测试图放 1 帧，抓 mpv 初始化日志：

```bash
mpv --vo=gpu-next --gpu-api=vulkan --frames=1 --no-audio -v \
    "av://lavfi:testsrc2=size=640x480:rate=30" 2>&1 | grep -iE "vulkan|placebo|device"
```

**关键证据**：

```
[vo/gpu-next/vulkan] Initializing GPU context 'waylandvk'
[vo/gpu-next/libplacebo] Initialized libplacebo v7.349.0
[vo/gpu-next/libplacebo]     Device Name: AMD Radeon RX 590 GME (RADV POLARIS10)
```

- ✅ GPU context = `waylandvk`（Vulkan）
- ✅ 设备 = **AMD Radeon RX 590 GME**，**不是 llvmpipe 软渲染**
- ✅ libplacebo v7.349.0 初始化成功
- 退出码 0，无真错误（仅 auto_profiles hook 无害提示）

---

## 四、效果与边界

| | 说明 |
|---|---|
| ✅ 得到 | 渲染(颜色转换/缩放/滤镜)走 GPU，CPU 只解码，CPU 占用降低、画质更好 |
| ✅ 得到 | 高质量缩放器(ewa_lanczossharp)提升放大画质 |
| ❌ 仍未解决 | **解码仍是 CPU 软解**——压缩→帧这步 GPU 帮不上（UVD 锁死）|
| ⚠️ 边界 | 4K HEVC 软解 CPU 会吃力（软解本身是 CPU 瓶颈，与 GPU 渲染无关）|

---

## 五、结论

**无硬解也能让 GPU 参与看视频**——靠 mpv `vo=gpu-next` 把渲染甩给 GPU。
但本质是"GPU 加速渲染"，不是"硬件解码"。解码仍 CPU 软解，这是 UVD 被
efuse 锁死的硬限制，软件绕不过。看 1080p H.264 完全够用；4K HEVC 受限于
CPU 软解能力，与 GPU 无关。

---

## 六、【重要】本方案对浏览器无用（已卸载）

> 实际使用反馈：主要用**浏览器**看视频，mpv 方案对此**完全无效**，已卸载 mpv 及依赖。

### 6.1 为什么对浏览器无用

mpv 配置**只对 mpv 生效**，浏览器(Firefox)用自己的解码器，**不读 mpv 配置**。

| | mpv | 浏览器 |
|---|---|---|
| 视频解码 | CPU 软解 | CPU 软解（一样）|
| 受 mpv 配置影响 | ✅ | ❌ 完全不受影响 |

**根因**：本卡 VAAPI 只有 **MPEG2** 解码，无 H.264/HEVC/VP9。现代网页视频
(YouTube/B站) 全是 H.264/VP9/HEVC → 浏览器想硬解也硬解不了，**只能 CPU 软解**。

### 6.2 浏览器视频的现实

```
网页视频(H.264/VP9) → 浏览器自带解码器 → CPU 软解（VAAPI 帮不上）
```

- mpv 开 VAAPI 硬解 → 没用（VAAPI 只有 MPEG2，网页视频用不到）
- 浏览器 GPU 合成(WebRender) → 只加速 UI/滚动，**不加速视频解码**

### 6.3 最终结论

- **浏览器看网页视频无法改进**——瓶颈是"解码必须 CPU"，而 VAAPI 没有现代
  编码的硬解能力，这是 UVD 被 efuse 锁死的硬伤，软件绕不过。
- mpv 只能加速"本地视频文件的渲染"，对浏览器看网页视频**零帮助**。
- **要真正改善浏览器视频，唯一出路是换一张没锁编解码的卡**（正常 RX580/590
  或任何带完整 UVD 的卡）。

> **处置**：因对实际用途（浏览器看视频）无效，已卸载 mpv 及其 5 个依赖
> (liblua5.2-0, libmujs3, libsixel1, libsndio7.0, libxpresent1)。
