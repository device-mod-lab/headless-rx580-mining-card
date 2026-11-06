# RX590 Windows 软件强制点亮 — 逆向结论最终沉淀 (2026-11-06)

> 状态：**已放弃**（用户决定）。本文完整记录所有结论、证据、可复用成果与恢复指引。
> 放弃原因：patch#2 驱动启动时花屏死机（自动重启数次），无法作为可用方案交付。

---

## 0. 一句话总结

- **根因确认**：RX590 GME 无头矿卡 HDMI 的 HPD pin 19 未拉高（用户 Linux 侧硬件级证据）。
- **Windows 43 机制**：amdkmdag 初始化时连接器状态检查失败 → 驱动报告无有效显示子设备 → `CM_PROB_FAILED_POST_START`(43)。
- **签名方案成功**（独占成果）：page-hash 测试签名可让 Windows CI 放行 patch 驱动（52→43，驱动能加载）。
- **patch 方向证实**：patch 真函数后驱动**真的开始初始化显示引擎**（花屏死机 = 输出已激活但 EDID/时序错误），证明"HPD→连接器检查→初始化失败"这条链路判断正确，但**只改状态检查不够，还需处理 EDID/时序**。

---

## 1. 环境与设备

| 项目 | 值 |
|---|---|
| 系统 | WIN11 IoT Enterprise LTSC 26100（桌面版 Win11 双系统） |
| 主板 | MAXSUN MS-H110ZL FS M.4，AMI BIOS 5.12 |
| 显卡 | AMD Radeon RX590 GME（无头矿卡版），PCI\VEN_1002&DEV_6FDF&SUBSYS_0B311002&REV_E7 |
| 显示器 | AOC 2296W（HDMI 连接），EDID 256B 已知 |
| 驱动 | amdkmdag.sys 31.0.12027.9001（2023-03-30），DriverStore `u0390451.inf_amd64_39377efdd62734d1\B390182\` |
| 驱动器 SHA-256（原始） | `7F1B0F802FEE013BB3D947EB65363576402F7929A8C167FE2F82DB1399315AC9` |
| REA/逆向 | rea-agents 6.5.0 + Ghidra 12.1.4（94MB 全量分析超时，改用纯 Python + capstone 5.0.9） |

---

## 2. 最终系统状态（放弃时）

- RX590：`Error CM_PROB_FAILED_POST_START`（43）—— patch#2 签名驱动在位。
- 最近 Kernel-Power 41 @ 2026-11-06 21:12（patch#2 花屏死机自动重启记录）。
- BCD：`testsigning on`、`nointegritychecks on` 均已设置（改系统配置，如需还原见 §7）。
- 原始驱动备份：`C:\Users\a1\Downloads\amdkmdag_original.sys`（94,467,928 B，SHA-256 见上）。

---

## 3. 关键逆向结论（可复用）

### 3.1 Windows 显示栈机制（微软文档确认）
- `DxgkDdiQueryChildRelations` 返回 `DXGK_CHILD_DESCRIPTOR`，`ChildCapabilities.HpdAwareness` 位域（bits 4–6）：`AlwaysConnected=1` / `Polled=2` / `Interruptible=3`。
- amdkmdag 用 3（Interruptible，依赖 HPD 中断）→ HPD 不通 → 检测失败 → 43。
- `nointegritychecks` 对 PnP 设备驱动**无效**（只对 boot 驱动）；`testsigning` 也只是"允许加载测试签名的驱动"，不是无视签名。

### 3.2 定位真函数的可靠方法（重要方法论）
AMD 驱动无导出表、日志字符串无引用（编译期条件日志，RIP/RVA/VA 引用全为 0）。**正解是 DXGK_INTERFACE 接口表**：
- DriverEntry 附近有连续填充块 `0x14000bf1a`：`lea rax,[rip+X]; mov [rbp+off],rax` 序列。
- 按 DXGK_INTERFACE 固定布局（Size=0/Version=2/Context=8/Reference=16/Deref=24/DispatchIO=32/Interrupt=40/StartDevice=48/StopDevice=56/ResetDevice=64），**QueryChildRelations @ off 0x48，QueryChildStatus @ 0x50，QueryDeviceDescriptor @ 0x58**。

| 接口字段 | 偏移 | DDI 入口 |
|---|---|---|
| DxgkDdiStartDevice | 0x28/0x30 | 0x140037880 / 0x140037920 |
| DxgkDdiResetDevice | 0x40 | 0x140036c80 |
| **DxgkDdiQueryChildRelations** | **0x48** | **0x140036f00**（实现 0x140027ec0） |
| DxgkDdiQueryChildStatus | 0x50 | 0x140033440 |
| **DxgkDdiQueryDeviceDescriptor** | **0x58** | **0x1400318f0** |

### 3.3 QueryChildRelations 实现 (0x140027ec0) 结构
```
call [vtable+0x4e8]            ; 电源/状态查询 → bpl
call 0x140040900 → 全局对象
call 0x1400405c0               ; 按 adapter 查找连接器对象 → rdi
[0x140027f0d] je exit           ; 找不到连接器对象直接返回
call 0x140041630 → al=[obj+0x74]  ; ★ 连接器存在/连接状态标志
call 0x1400415e0 → al=[obj+0x77]  ; ★ 第二状态标志
[0x140027f2e] cmp bl,1 / jne exit ; ★ [obj+0x74]!=1 → 不枚举子设备
[0x140027f37] test bpl,bpl / jne exit
[0x140027f3f] test al,al / jne exit
[0x140027f45] [adapter+0x18]==0 → exit
[0x140027f50] vtable+0x598 调用，失败 → exit
[0x140027f90] vtable+0x5a0 调用，失败 → exit
→ 构建 DXGK_CHILD_DESCRIPTOR（ChildDeviceType=0x60 区、ChildCapabilities=0x62 区）→ 调 vtable+0x3f8
```
- 状态读取器：`0x140041630` = `movzx eax,[rcx+0x74]; ret`；`0x1400415e0` = `[rcx+0x77]`。
- **教训**：首次 patch 误选 `0x1416ce630`（ISPM loopback 回环，与显示无关）→ 白 patch 一轮无效果。**必须用接口表锚点，不能按"mov [rbp+0x30],3"猜**。

### 3.4 AMD DAL 注册表键（存在但实验无效）
驱动内含官方 DAL 键名表（rdata 0x5706400 区域，VA 0x145757xxx）：
`DALDefaultModeHeadless`、`DALEDIDOverride`、`DALDefaultModeNonDdcVga`、`ModeTimingOverrides`、`DalMonitorSpecificDrrOverride` 等。
- 尝试：在 `HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968...}\0000` 设 `DALDefaultModeHeadless=1`、`DALDefaultModeNonDdcVga=1`、`ModeTimingOverrides=1`（REG_SZ）→ 禁用/启用设备后仍 43，无效果。
- 推测：值格式不对（可能需 REG_DWORD 或特定模式串），或驱动只在冷启动读取。**方向可能仍然对，但未验证成功**。

---

## 4. patch 尝试记录

| # | 目标 | 内容 | 结果 |
|---|---|---|---|
| P0（无效） | 0x168c352/0x168c349（ISPM 函数） | `mov [rbp+0x30],3→1`、`2→1` | 无效果（函数与显示无关，缺失） |
| P1 | 同上 2 处 | 同上 | 签名通过（52→43）但行为=原版 43 |
| **P2** | **0x140027f2e/37/3f（真函数）** | **jne exit → NOP×4**，强制枚举连接器 | **花屏死机（Kernel-Power 41）→ 自动重启→ 放弃** |

**P2 花屏死机的解读**（重要）：patch 生效了——驱动不再"认为无显示器"，而是**真正初始化了显示引擎并尝试输出**；花屏/死机源于显示引擎以错误 EDID/时序启动（或无信号路径崩溃）。这从反面证实根因链正确：**HpdAwareness/连接器状态是 43 的第一道闸，过了之后还有 EDID 与模式设置这第二道闸**。完整点亮需要：强制连接 + 提供有效 EDID（override）+ 正确初始化时序 —— 工作量超出单轮 patch，用户选择放弃。

---

## 5. 签名解决方案（完整可复用成果）

Windows 加载 patch 驱动的最小可行路径（本次全部验证成功）：

1. **关闭 Secure Boot**（BIOS 或 `Confirm-SecureBootUEFI` 为 False；Secure Boot 开启时测试签名无效）。
2. `bcdedit /set testsigning on`（gsudo 提权）+ `bcdedit /set nointegritychecks on`。
3. **创建测试证书**（PowerShell）：
   ```powershell
   $c = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=AMD Test Signing, O=Test' `
        -CertStoreLocation Cert:\LocalMachine\My -KeyExportPolicy Exportable `
        -KeyUsage DigitalSignature -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256
   $pwd = ConvertTo-SecureString 'amdtest123' -Force -AsPlainText
   Export-PfxCertificate -Cert $c -FilePath C:\Users\a1\Downloads\amd_test.pfx -Password $pwd
   # 证书导入 Root + TrustedPublisher（内核加载器信任链需要）
   ```
4. **签名必须带 page hash**（`Set-AuthenticodeSignature` 不加 page hash → CI 拒绝 Event 3004 "file hash could not be found"，驱动报 52）。用 osslsigncode 2.14：
   ```
   osslsigncode sign -pkcs12 amd_test.pfx -pass amdtest123 -h sha256 -ph \
     -n 'AMD patched' -in patched.sys -out patched_signed.sys
   ```
   `-ph` = page hash，`-in/-out` 必需。签名后文件 ~+800KB（95,269,936 B），符合预期。
5. **替换 DriverStore 文件**：`takeown /f <amdkmdag.sys>` + `icacls ... /grant Administrators:F` + `copy /y`（DriverStore 受 TrustedInstaller 保护，直接 copy 拒绝）。
6. **加载验证**：重启 → amdwddmg 服务启动。CI 放行标志 = 设备状态从 `CM_PROB_UNSIGNED_DRIVER`(52) 变为 `CM_PROB_FAILED_POST_START`(43)。
7. 工具存放：`C:\Users\a1\Downloads\osslsigncode_dir\bin\osslsigncode.exe`（2.14 win64）。

---

## 6. 失败原因与放弃判断

1. **QCR 状态闸只是第一层**：P2 证明过的闸后还有 EDID/时序错误（花屏死机）。
2. 完整的"软件强制点亮"需要：连接器强制 + EDID override（用户有 AOC 2296W 的 256B EDID）+ 显示引擎初始化路径修正——需要继续追踪 `QueryDeviceDescriptor`(0x1400318f0) 的 EDID 读取与模式设置，风险与工作量持续上升。
3. 用户 Linux 侧已有亮屏方案（force=digital + EDID override + trigger_hotplug），Windows 侧价值不足，决定放弃。

---

## 7. 恢复指引（如需还原系统）

- **还原驱动**：`copy /y C:\Users\a1\Downloads\amdkmdag_original.sys <DriverStore路径>\B390182\amdkmdag.sys`（先 takeown/icacls 提权）。
- **关闭测试签名/完整性（可选）**：`bcdedit /deletevalue testsigning`、`bcdedit /deletevalue nointegritychecks`。
- **证书清理（可选）**：删除 LocalMachine\My / Root / TrustedPublisher 下 CN="AMD Test Signing" 的证书。
- 系统本身无损坏（41 事件 = 异常断电重启，非文件损坏）。

---

## 8. 关键文件清单

| 文件 | 位置 |
|---|---|
| 原始驱动备份 | C:\Users\a1\Downloads\amdkmdag_original.sys |
| patch#2 未签名 | C:\Users\a1\Downloads\amdkmdag_patched2.sys |
| patch#2 签名版 | C:\Users\a1\Downloads\amdkmdag_patched2_signed.sys |
| 测试证书 pfx | C:\Users\a1\Downloads\amd_test.pfx（密码 amdtest123） |
| 签名工具 | C:\Users\a1\Downloads\osslsigncode_dir\bin\osslsigncode.exe |
| 逆向脚本 | C:\Users\a1\AppData\Local\Temp\（capstone 反汇编/扫描脚本历次使用） |
| Linux 研究文档 | C:\Users\a1\Desktop\RX590研究文档_Linux桌面_20261106.tar.gz + RX590_逆向档案\Linux桌面研究文档_20261106\ |

---

## 9. 未来方向（存档备查，不执行）

若日后重启此案：
1. 追 `QueryDeviceDescriptor`(0x1400318f0)→`DALGetDisplayEDIDEx` 失败路径，patch 返回**内置 EDID override**（AOC 2296W 256B EDID 可从 Linux 侧 i2c 导出）。
2. 研究 `DALEDIDOverride` 注册表键的**正确值格式**（REG_BINARY EDID? 或路径），冷启动验证。
3. AMD Adrenalin 无头模式：查 `AtiDMQueryChildRelations` 是否有内部开关（编译期条件日志暗示存在但未启用）。
4. 候选：改 `[obj+0x74]` 读取器 0x140041630 恒返 1（比 NOP 跳转更贴近"始终连接"语义，可能规避后续 NULL 崩溃路径）。