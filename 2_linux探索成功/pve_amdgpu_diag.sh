#!/bin/bash
# PVE/Linux amdgpu 诊断脚本 —— RX590 GME 矿卡显示问题
# 用法: 在 PVE/Linux 系统上运行 (RX590 直通给 VM 或主机加载驱动后)
# 目的: 采集 amdgpu DC 初始化失败日志, 定位失败点 (dc_create / resource_parse_asic_id / link 初始化)
# 保存: 所有输出到当前目录 rx590_amdgpu_diag_<日期>.log

OUT="rx590_amdgpu_diag_$(date +%Y%m%d_%H%M%S).log"
exec > >(tee "$OUT") 2>&1

echo "========== RX590 amdgpu 诊断 $(date) =========="

echo ""
echo "===== 1. amdgpu 相关 dmesg 日志 (最近 500 行) ====="
dmesg | grep -iE 'amdgpu|drm|dc|polaris|display|6FDF' | tail -200

echo ""
echo "===== 2. DC 初始化相关 (dc_create / DCE 版本) ====="
dmesg | grep -iE 'amdgpu.*(dc|dce|display|asic|rev)|Display Core|DCE version|external_rev'

echo ""
echo "===== 3. 失败/错误/不支持 相关 ====="
dmesg | grep -iE 'fail|error|unsupported|no display|cannot|unable|not supported|invalid' | grep -iE 'amdgpu|drm|dc|dce|link|encoder|hdmi' | tail -100

echo ""
echo "===== 4. 驱动是否加载 ====="
lsmod | grep -iE 'amdgpu|drm' || echo "amdgpu 未加载"

echo ""
echo "===== 5. DRM 设备 ====="
ls -la /sys/class/drm/ 2>/dev/null || echo "无 /sys/class/drm"

echo ""
echo "===== 6. 显卡 PCI 设备 ====="
lspci -nn | grep -iE '1002|VGA|Display' || echo "无"

echo ""
echo "===== 7. GPU 硬件信息 ====="
for d in /sys/class/drm/card*/device; do
  [ -d "$d" ] || continue
  echo "--- $d ---"
  echo "vendor: $(cat $d/vendor 2>/dev/null)"
  echo "device: $(cat $d/device 2>/dev/null)"
  echo "revision: $(cat $d/revision 2>/dev/null)"
  echo "uevent: $(cat $d/uevent 2>/dev/null)"
done

echo ""
echo "===== 8. amdgpu debugfs (驱动加载时) ====="
ls /sys/kernel/debug/dri/ 2>/dev/null || echo "无 debugfs (需 mount -t debugfs none /sys/kernel/debug)"

echo ""
echo "===== 9. firmware 版本 ====="
cat /sys/module/amdgpu/parameters/* 2>/dev/null | head -20
dmesg | grep -iE 'firmware|fw' | grep -i amdgpu | tail -20

echo ""
echo "========== 完成, 输出已保存: $OUT =========="
