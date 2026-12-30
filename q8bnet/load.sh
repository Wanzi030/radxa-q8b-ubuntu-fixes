#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
[[ $(uname -r) == 7.3.0-23-generic ]]
grep -aq 'radxa,dragon-q8b' /proc/device-tree/compatible
for fn in 0 1; do
    port=/sys/bus/pci/devices/0004:05:00.$fn
    [[ $(<"$port/vendor") == 0x1179 && $(<"$port/device") == 0x0220 ]]
done
sha256sum -c SHA256SUMS
# 原版 stmmac 与回移版的内部结构可能不一致，禁止混用或强卸现有驱动。
if [[ ! -d /sys/module/tc956x_pci && ( -d /sys/module/stmmac || -d /sys/module/pcs_xpcs ) ]]; then
    echo '已有 stmmac 或 pcs_xpcs 在用，跳过加载。' >&2
    exit 1
fi
modprobe qca808x
for m in pcs_xpcs stmmac gpio-tc956x tc956x_pci dwmac-tc956x; do
    if [[ ! -d /sys/module/${m//-/_} ]]; then
        insmod "./$m.ko"
    fi
done
for fn in 0 1; do
    port=/sys/bus/pci/devices/0004:05:00.$fn
    for _ in {1..50}; do
        if compgen -G "$port/tc956x_pci.dwmac-tc956x.*/net/*" >/dev/null; then break; fi
        sleep 0.2
    done
    compgen -G "$port/tc956x_pci.dwmac-tc956x.*/net/*" || { echo "端口 $fn 未注册"; exit 1; }
done
