# RX590 特殊矿卡显示问题 — 逆向研究档案

> AMD Radeon RX590 GME（特殊矿卡核心，用户补全显示接口）在 Windows / Linux 下的
> **Code 43 / 黑屏**问题完整逆向记录：从 Windows 探索 → Linux 定位根因 → 回归 Windows 尝试强制点亮（失败放弃）。

## 核心结论（一句话版）

RX590 矿卡 HDMI 的 **HPD 检测线（pin 19）未拉高**，导致显示驱动认为"无显示器"，不初始化显示引擎 → Windows Code 43 / Linux 黑屏。显示引擎本身健康（BIOS/GOP 能亮、DDC/EDID 读取正常），**软件强制点亮可行但 Windows 侧未能完整实现**。

## 目录结构（按研究阶段）

```
├── 1_windows探索解密/       阶段1：Windows Code 43 探索（11-04，交接 Linux 前）
├── 2_linux探索成功/         阶段2：Linux amdgpu 根因定位 + 点亮方案（11-05~11-06）
└── 3_回归windows探索失败/   阶段3：回归 Windows patch 驱动尝试 → 花屏死机 → 放弃
```

## 阶段说明

### 阶段1：Windows 探索解密（11-04）
- 现象收集：多台机器 Code 43、核显/独显引导差异、运行中热插拔无感知
- amdkmdag.sys 局部逆向（Python + capstone，94MB 二进制，Ghidra 全量分析超时）
- 关键文件：`逆向进展_20261104_amdkmdag局部逆向.md`、`追加发现_20261104_核显关闭重启后RX590恢复正常.md`

### 阶段2：Linux 探索成功（11-05~11-06）
- **根因决定性确认**：HPD pin 19 未拉高（`RX590_HPD根因_决定性结论.md`）
- 点亮方案：force=digital + 256B EDID override + trigger_hotplug + restart gdm3
- 核心文档：`RX590_点亮显示器_交接文档.md`、`Linux桌面研究文档_20261106/`

### 阶段3：回归 Windows 再探索（11-06，放弃）
- 找到驱动签名绕过方案：Secure Boot 关 + testsigning + 自签证书 + osslsigncode page-hash（52→43 验证通过）
- patch `QueryChildRelations` 连接器状态检查 → 驱动加载成功但**花屏死机**（显示引擎已启动，EDID/时序错误）
- 结论与恢复指引：`逆向结论_20261106_amdkmdag_HPD最终沉淀.md`

## 主要资产

| 资产 | 位置 |
|---|---|
| 主档案（完整索引） | `主档案.md` |
| Linux 点亮方案 | `2_linux探索成功/RX590_点亮显示器_交接文档.md` |
| HPD 根因分析 | `2_linux探索成功/Linux桌面研究文档_20261106/` |
| Windows 逆向终局 | `3_回归windows探索失败/逆向结论_20261106_amdkmdag_HPD最终沉淀.md` |
| VBIOS / EDID 素材 | `2_linux探索成功/590game.rom`、`edid_current.bin` |
| amdgpu 源码（v6.12） | `2_linux探索成功/v6.12_源码/` |

## 硬件背景

- **显卡**：AMD Radeon RX590 GME 8GB（Polaris 30，DEV_6FDF），矿卡核心、无原生显示接口，用户补焊 HDMI 接口与外围电路
- **VBIOS**：刷正规 RX590 VBIOS（UEFI/GOP 阶段正常点亮）
- **症状**：BIOS 能亮，进 Windows/PVE 黑屏 + Code 43
- **驱动**：amdkmdag.sys 31.0.12027.9001（2023-03-30）

## 免责

本仓库为个人逆向研究记录，含第三方代码片段（Linux amdgpu 源码，GPL），仅供学习参考。
驱动 patch 实验在隔离环境进行，未对系统造成永久性修改（已还原）。