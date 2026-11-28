# aic8800-linux — AIC8800D80 PCIe WiFi 驱动（Linux 7.0 适配）

Fenvi **FV-AX900Pro / AX900+BT5.4**（`a69c:8d80`）PCIe 无线网卡在 **Linux 7.0 内核**上的可用驱动。

## 为什么有这个仓库

芯片厂商 [AIC 爱科微](https://www.fenvi.cn) 不提供 Linux 支持，Fenvi 随卡附带的 `aic8800d_linux_260714` 驱动包**在 7.0 内核上编译不过**，且有两个致命缺陷。本仓库提供：

1. **内核 7.0 API 适配补丁**（30+ 处）
2. **修复厂商包的 2 个 Bug**（见下）
3. 可直接编译的完整源码 + 固件

已实测：Ubuntu 26.04 / kernel 7.0.0-44，X99 平台，WiFi 6 正常工作（HE-MCS 11，2.4G/5G 双频）。

## 快速开始

```bash
git clone <this-repo>
cd aic8800-linux

# 1. 装依赖
sudo ./scripts/build.sh deps

# 2. 编译 + 安装 + 加载（一条命令）
sudo ./scripts/build.sh install

# 3. 确认接口出现
ip -brief link | grep wlp
```

连上 WiFi：

```bash
sudo mkdir -p /etc/wpa_supplicant
sudo tee /etc/wpa_supplicant/wpa_supplicant-<IFACE>.conf >/dev/null <<EOF
ctrl_interface=/run/wpa_supplicant
update_config=1

network={
    ssid="你的SSID"
    psk="你的密码"
}
EOF
sudo chmod 600 /etc/wpa_supplicant/wpa_supplicant-<IFACE>.conf
sudo systemctl enable --now wpa_supplicant@<IFACE>.service

# DHCP（systemd-networkd）
sudo tee /etc/systemd/network/25-wlan.network >/dev/null <<EOF
[Match]
Name=<IFACE>

[Network]
DHCP=yes
IPv6AcceptRA=yes
EOF
sudo systemctl restart systemd-networkd
```

## 修复的两个厂商 Bug

### Bug 1：缺少 `MODULE_DEVICE_TABLE`

`aicwf_pcie.c` 里的 `pci_device_id` 表没有导出成模块 alias，导致 `insmod` 直接报 **No such device** —— 内核匹配不到设备，驱动根本不 probe。

```diff
 static const struct pci_device_id aic8820_pci_ids[] = {
     {PCI_DEVICE(AIC8800D80_PCI_VENDOR_ID,AIC8800D80_PCI_DEVICE_ID)},
     {PCI_DEVICE(AIC8800D80X2_PCI_VENDOR_ID,AIC8800D80X2_PCI_DEVICE_ID)},
+    { }
 };
+MODULE_DEVICE_TABLE(pci, aic8820_pci_ids);
```

### Bug 2：`bar0` 读取顺序错误

厂商代码里正确写法被 `#if 0` 禁用，实际走的路径**在 `pci_ioremap_bar()` 之后**才读 BAR0 寄存器 —— 此时读到的是 `pci_ioremap_bar` 探测大小时残留的掩码值（`ffff0000`），地址错误导致 PCIe 自检全 `0xffffffff`。

```diff
- pci_read_config_dword(adev->pdev, 0x10, &(adev->bar0));
+ adev->bar0 = pci_resource_start(adev->pdev, 0);
```

## 7.0 内核 API 适配

`patches/aic8800d80-linux-7.0.patch` 含全部改动（8 文件，+51/-47 行）：

| 原 API | 7.0 替代 | 数量 |
|---|---|---|
| `del_timer()` | `timer_delete()` | 6 |
| `del_timer_sync()` | `timer_shutdown_sync()` | 11 |
| `from_timer()` | `container_of()` | 7 |
| `in_irq()` | `in_hardirq()` | 4 |
| `cfg80211_rx_spurious_frame(dev, addr)` | `(dev, addr, -1, GFP_ATOMIC)` | 2 |
| `cfg80211_rx_unexpected_4addr_frame(dev, addr)` | `(dev, addr, -1, GFP_ATOMIC)` | 2 |
| `set_monitor_channel(wiphy, chandef)` | 增加 `struct net_device *dev` | 1 |
| `set_tx_power(wiphy, wdev, ...)` | 增加 `int link_id` | 1 |
| `set_wiphy_params(wiphy, changed)` | 增加 `int link_id` | 1 |
| `get_tx_power(wiphy, wdev, dbm)` | 增加 `int radio_idx, unsigned int link_id` | 1 |

## 局限

- **非 DKMS**：`install` 把 `.ko` 装到 `/lib/modules/<ver>/`，内核升级后失效，需重新 `make`。
  想自动化可自行改成 DKMS（源码就在 `src/`）。
- **PCIe 映射窗口**：芯片的 outbound 窗口 index 选择器在该平台上不工作（所有 index 共享一组寄存器）。
  驱动配置的 5 个窗口中只有最后一个生效，但实测**够用** —— 固件默认值恰好匹配 `share mem` 段。
- **仅测试了** `a69c:8d80`（D80 单频版），`8d90`（D80X2）未验证。
- 驱动代码源于 AIC 原厂 SDK，本仓库仅做兼容性修补。

## 许可

驱动源码为 AIC 原厂 SDK，其 `LICENSE` 与 GPL v2 兼容（Radxa 等下游厂商确认）。
本仓库的补丁与脚本按 GPL v2 发布。

## 参考

- [Linux 上游 AIC8800 补丁（v6.14，未合入）](https://lore-kernel.gnuweeb.org/linux-wireless/1B7E52A5DC7D1CFE+20251203101229.91783-1-cryolitia@uniontech.com/T/)
- [radxa-pkg/aic8800](https://github.com/radxa-pkg/aic8800) — 维护最活跃的下游版本
- [gahingwoo/kiln 的 7.1 补丁](https://github.com/gahingwoo/kiln/tree/main/aic8800-patches)
