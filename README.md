# Radxa Dragon Q8B · Ubuntu 26.04 驱动修复

在原版 Ubuntu ARM64 上补齐 Q8B 的双有线网口、Intel BE200 蓝牙和 Qualcomm Iris 视频硬件编解码。三个功能可单独构建和启用。保留原有内核、GRUB、启动内存盘及系统自带模块。

**实验性社区适配。** 仅在一块 Dragon Q8B、固件 `6.0.261015`、Ubuntu `7.3.0-23-generic` 上验证过。没有在 Radxa OS 上测试。若已有驱动工作，请跳过对应部分。

| 组件 | 板上结果 | 验证边界 |
| --- | --- | --- |
| [LAN](q8bnet/) · TC956x / QPS615 | 两个网口在重启后自动注册，第一口千兆全双工，SSH 往返 16 MiB 校验一致 | 第二口及 2.5 Gb/s 未实测，后续两端出现无载波，原因未确认 |
| [蓝牙](bt/) · Intel BE200 | USB `8087:0036` 枚举成功，固件加载完成，扫描发现附近设备 | 未验证配对及重启 |
| [视频](iris/) · Qualcomm Iris | H.264、H.265 各 60 帧实时输入，720p30 硬件编码再硬件解码，像素与独立软件解码一致 | 首轮曾有缓冲区告警，另一次非实时输入只得到 29/30 帧。未验证冷启动、长时间负载和浏览器 |

表中是开发期间使用这些模块的实测记录。公开版新增构建脚本和有线模块冲突检查，尚未在另一块板上从头安装验证。

## 先检查硬件

```bash
uname -mr
tr '\0' '\n' < /proc/device-tree/compatible
lspci -nnk -d 1179:0220
lspci -nnk -d 8086:272b
lsusb
ip -br link
```

- 板型应包含 `radxa,dragon-q8b`。已正常工作的功能无需再次加载。先准备可用的 Wi-Fi、串口或本地键盘，保留能启动的系统。
- **网口**要求 `0004:05:00.0` 和 `.1` 同时出现，且原来没有绑定驱动。板测时同时开启了 QPS615（PCIE_3A）和始终启用下游端口的兼容选项。对照[瑞莎 Ubuntu 安装说明](https://docs.radxa.com/dragon/q8b/other-system/ubuntu)。缺少 PCI 端点时，本仓库的模块无法使用。试验内核曾在扫描 PCIe 时触发 SError，遇到这种情况先恢复已知可启动的 BIOS 和内核组合。不要为安装驱动盲目切换固件选项。
- **蓝牙**针对 PCIe Wi-Fi 已工作、USB 蓝牙没有枚举的 BE200。检查 `/lib/firmware/intel/ibt-0291-0291.{sfi,ddc}` 或对应压缩文件。其它无线模组未验证。
- **视频**针对 `aa00000.video-codec` 的原驱动探测报 `-12`，设备树已有低 600 MiB IOVA 预留的板子。检查 `cat /sys/bus/platform/devices/aa00000.video-codec/iommu_group/reserved_regions` 是否包含 `0x0..0x257fffff reserved`，固件应与设备树的 `firmware-name` 一致。板测使用 `qcom/vpu/vpu20_p4_gen2_s6.mbn`。
- 不含固件、已编译模块或私有板级数据。请通过发行版或 [linux-firmware](https://gitlab.com/kernel-firmware/linux-firmware) 获取固件。模块未签名，在强制验签的系统上需按发行版流程签名。不要强制加载或绕过签名检查。

## 构建

在目标板上以普通用户运行。需有对应内核的完整头文件和 `Module.symvers`、GCC 15、make、binutils、kmod。LAN 另需 dtc 和 xxd。先确认软件源仍有当前版本的头文件，构建脚本不会升级内核。

```bash
git clone https://github.com/Wanzi030/radxa-q8b-ubuntu-fixes.git
cd radxa-q8b-ubuntu-fixes
sudo apt install --no-upgrade build-essential gcc-15 kmod device-tree-compiler xxd "linux-headers-$(uname -r)"
bash build.sh bt iris
# 需要修复有线网时再执行
bash build.sh lan
```

不带参数构建全部。输出位于 `out/lan`、`out/bt` 和 `out/iris`。请确认本次构建成功后再安装。所有服务使用固定内核版本，在其它内核上会跳过加载。请勿只改版本号。

## 只安装需要的功能

以下命令适用于首次安装。在仓库根目录分别执行。已有同名服务和目录时先核对来源并备份。先手动启动服务并检查结果，确认正常再启用开机加载。模块校验文件用于检测文件损坏。

### 有线网

若系统已有 `stmmac` 或 `pcs_xpcs` 模块正在使用，请勿强制卸载。此处需要成套使用回移版本。

```bash
(
  set -e
  dst=/opt/q8b-lan/7.3.0-23-generic
  sudo install -d -m 0755 "$dst"
  sudo install -m 0644 out/lan/*.ko out/lan/SHA256SUMS q8bnet/load.sh "$dst/"
  sudo install -m 0644 systemd/q8b-lan.service /etc/systemd/system/
  sudo systemctl daemon-reload
  sudo systemctl start q8b-lan
  ip -br link
  lspci -nnk -d 1179:0220
)
```

插线后确认链路、DHCP 和实际收发，再执行 `sudo systemctl enable q8b-lan`。此服务只加载驱动，不修改 IP、路由或 Wi-Fi 配置。

### 蓝牙与视频

可一次安装两个，也可只将循环中的 `bt iris` 换成其中一个。即使没有安装本仓库的网卡服务，也可以独立加载。

```bash
(
  set -e
  dst=/opt/q8b-media/7.3.0-23-generic
  sudo install -d -m 0755 "$dst"
  for part in bt iris; do
    sudo install -m 0644 "out/$part/q8b_$part.ko" "out/$part/q8b_$part.sha256" "$dst/"
    sudo install -m 0644 "systemd/q8b-$part.service" /etc/systemd/system/
    sudo systemctl daemon-reload
    sudo systemctl start "q8b-$part"
    systemctl is-active "q8b-$part"
  done
)
```

蓝牙检查 `bluetoothctl show` 和 `bluetoothctl --timeout 6 scan on`。视频检查 `cat /sys/class/video4linux/video*/name`，应该能看到 `qcom-iris-decoder` 和 `qcom-iris-encoder`。原驱动探测失败的早期日志可能还在，最终绑定以 `readlink /sys/bus/platform/devices/aa00000.video-codec/driver` 为准。

下面用 GStreamer 测试图验证硬件通路，不访问摄像头。需要 video4linux2 插件。将两处 h264 同时换为 h265 可验证 HEVC。

```bash
gst-launch-1.0 -e videotestsrc is-live=true num-buffers=60 pattern=ball ! \
  video/x-raw,format=NV12,width=1280,height=720,framerate=30/1 ! \
  v4l2h264enc output-io-mode=mmap capture-io-mode=mmap ! queue ! \
  v4l2h264dec output-io-mode=mmap capture-io-mode=mmap ! \
  video/x-raw,format=NV12 ! fakesink
```

确认通过后，按需执行 `sudo systemctl enable q8b-bt` 或 `sudo systemctl enable q8b-iris`。

## 回退

仅停用需要回退的服务，例如 `sudo systemctl disable q8b-iris`。下次正常重启后生效。已加载的模块会保留到关机，避免在网口、蓝牙或视频正在使用时强制卸载。

若开机加载时异常，在 GRUB 按 `e`，在 linux 行末临时追加对应参数，再按 Ctrl+X 启动。启动后停用故障服务。

```text
systemd.mask=q8b-lan.service systemd.mask=q8b-bt.service systemd.mask=q8b-iris.service
```

这只能跳过用户空间服务，不能解决进入 systemd 之前的 PCIe 扫描故障。

## 实现与来源

- [网卡适配](q8bnet/drivers/misc/tc956x_pci.c)将[设备树覆盖](q8bnet/q8b-lan.dtso)编入模块，为缺少固件节点的目标端点提供 MDIO、复位和 PHY 信息。通过 NVMEM 获取各自的出厂 MAC。
- [蓝牙](bt/q8b_bt.c)通过内核电源时序接口启用 M.2 的 W_DISABLE2#，该内核将此目标命名为 uart。数据走 USB，未直接操作 GPIO 寄存器。
- [视频适配](iris/iris_probe.c)识别 SC8280XP，复用 IOMMU 已完整保留的设备地址范围，避免重复申请。保留未命中时的原始预留逻辑。
- 基础源码取自 [Linux 7.3.10](https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.3.10.tar.xz)，结合 [Armbian SC8280XP 7.3 补丁集](https://github.com/armbian/build/tree/7a8e2b92fbd8b56de74d1486965e55eed6867cc8/patch/kernel/archive/sc8280xp-7.3)。本仓库已经包含所需源码，无需重复打补丁。感谢 Linux、Armbian、Radxa、RISCstar 及补丁作者。
- 2026-12-30 至 31 日的本地修改包括外部模块构建、Q8B 设备树与电源适配、Iris 地址预留检查及加载服务。社区维护，与瑞莎官方无隶属关系。
- 本项目按 [GPL-2.0-only](LICENSE) 发布。保留各源文件的版权和 SPDX 声明，原文件的其它可选授权以其声明为准。
