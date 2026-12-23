# OnePlus 15T (`fairlady` / `PLZ110`) GCP 编译 PixelOS 17 QPR2 实操方案（已核实版）

> 所有仓库地址、分支名、PixelOS 17 QPR2 构建规范、Ubuntu 24.04 `nsjail` 补丁、QPR2 `weaver2` 迁移项以及 2026-11-15 高刷闪屏提交均已于 **2026-12-20** 在 GitHub 与 [PixelOS 官方构建指南](https://blog.pixelos.net/docs/maintainers/guide/building-pixelos) 逐一核实并落盘。

---

## 0. 目标设备与已核实参考

- **目标机型**：OnePlus 15T
- **设备代号**：`fairlady`（**严禁与 OnePlus 15 的 `infiniti` 混淆**）
- **硬件型号**：`PLZ110`（`OP64DDL1`）
- **固件底包基线**：`PLZ110_17.0.1.200(CN01)`（见 `proprietary-firmware.txt`）
- **关键参考**：
  - PixelOS 官方构建指南：https://blog.pixelos.net/docs/maintainers/guide/building-pixelos
  - PixelOS 官方签名指南：https://blog.pixelos.net/docs/maintainers/guide/signing-build
  - XDA PixelOS 17 UNOFFICIAL 帖：https://xdaforums.com/t/rom-17-unofficial-pixelos-17-for-oneplus-15t.4802450/
  - 官方 PixelOS OnePlus 15 (`infiniti`) 设备树对照：https://github.com/PixelOS-Devices/android_device_oneplus_infiniti/tree/seventeen-qpr2
  - AERA Recovery (`fairlady`)：https://aera-recovery.com/devices/fairlady
  - LineageOS 高刷闪屏 Issue #1310：https://github.com/LineageOS/issues/issues/1310

---

## 1. 你的 GCP 实际环境与成本

- **GCP 账号**：个人 Google Cloud 账号（使用 Google Developer Program 赠金或按需计费）
- **项目 ID**：`<YOUR_GCP_PROJECT_ID>`（需全局唯一，可在本地通过 `export GCP_PROJECT=...` 传入脚本）
- **实例名称 / 区域**：`pixelos-fairlady-builder` / 新加坡 `asia-southeast1-b`
- **实例规格**：`n2-standard-32`（32 vCPU / 128 GiB RAM，Spot 抢占型，被抢占自动 `STOP`，删机自动删盘）+ `500GB pd-balanced`（受新加坡 `SSD_TOTAL_GB=500` 及全局 `CPUS_ALL_REGIONS=32` 配额约束，满额最优配置）
- **预估费用**：
  - 开机运行：约 **\$0.78 / 小时**（Spot CPU/RAM ~\$0.70/h + 500GB 磁盘 \$0.075/h + IP \$0.005/h）
  - 关机留盘（`STOP`）：仅磁盘费 **\$1.83 / 天**（\$55 / 月）
  - 删机后：**\$0**
- **已完成的环境初始化**（均已在 VM 内验收通过）：
  - Ubuntu 24.04 LTS 系统更新与全套 Android 编译依赖（含官方指南补齐的 `openjdk-21-jdk` 与 `protobuf-compiler`）
  - Ubuntu 24.04 `nsjail` 内核参数持久化：`/etc/sysctl.d/99-aosp-nsjail.conf`（`kernel.apparmor_restrict_unprivileged_userns = 0`）
  - `git` + `git-lfs`、`~/bin/repo`、`ccache`（50 GB）、32 GiB `/swapfile`
  - `~/pixelos` 已完成 `repo init`（`seventeen-qpr2`）并放置校验通过的 `.repo/local_manifests/fairlady.xml`

---

## 2. 已核实的源码清单（PixelOS 17 QPR2 + `fairlady`）

> 相比原 Notebook 方案的重大勘误：
> 1. PixelOS 17 已迁移至新仓库 `PixelOS-AOSP/android_manifest.git`，活跃分支为 **`seventeen-qpr2`**（`android-17.0.0_r2`，`aosp_target_release=cp4a`），旧仓库 `PixelOS-AOSP/manifest` 已停更在 Android 16。
> 2. 产品前缀是 **`custom_`**（`custom_fairlady.mk`，继承 `vendor/custom/config/common_full_phone.mk`），构建命令为 **`breakfast fairlady && m pixelos`**（不是 `aosp_fairlady` / `mka bacon`）。
> 3. 官方 LineageOS 24.0 与 PixelOS 17 `infiniti` 均采用 **Kleaf 6.12 内核源码内联编译**（`snippets/kernel-6.12.xml` + `LineageOS/android_kernel_oneplus_sm8850*`），不再依赖旧的预编译 `fairlady-kernel`。
> 4. `hardware/oplus` 必须使用 **`LineageOS/android_hardware_oplus` (`lineage-24.0`)**：它已内置 `CarrierConfigResCommon`（`sm8850-common` 必需）以及 QPR2 的 `subsys_imsrtp` Rust 变体修复（`2e94f98`）和 C++23 `fusionlight` 头文件修复（`0cfc90b`）。

完整清单见 [manifests/fairlady.xml](./manifests/fairlady.xml)：

| 本地路径 | 仓库 | 分支 |
|---|---|---|
| （主清单） | `PixelOS-AOSP/android_manifest.git` | `seventeen-qpr2` |
| `kernel/platform/kernel-6.12/*` | `<include name="manifests/snippets/kernel-6.12.xml" />` | （随主清单） |
| `device/oneplus/fairlady` | `LineageOS/android_device_oneplus_fairlady` | `lineage-24.0` |
| `device/oneplus/sm8850-common` | `LineageOS/android_device_oneplus_sm8850-common` | `lineage-24.0` |
| `hardware/oplus` | `LineageOS/android_hardware_oplus` | `lineage-24.0` |
| `kernel/platform/kernel-6.12/vendor/oneplus/sm8850` | `LineageOS/android_kernel_oneplus_sm8850` | `lineage-24.0` |
| `kernel/platform/kernel-6.12/vendor/oneplus/sm8850-devicetrees` | `LineageOS/android_kernel_oneplus_sm8850-devicetrees` | `lineage-24.0` |
| `kernel/platform/kernel-6.12/vendor/oneplus/sm8850-modules` | `LineageOS/android_kernel_oneplus_sm8850-modules` | `lineage-24.0` |
| `vendor/oneplus/fairlady` | `TheMuppets/proprietary_vendor_oneplus_fairlady` | `lineage-24.0` |
| `vendor/oneplus/sm8850-common` | `TheMuppets/proprietary_vendor_oneplus_sm8850-common` | `lineage-24.0` |

---

## 3. 一键开关机与启动编译

### 3.1 本机管理服务器（[scripts/vm_ctl.sh](./scripts/vm_ctl.sh)）
```bash
./scripts/vm_ctl.sh start     # 开机
./scripts/vm_ctl.sh ssh       # SSH 登录编译机
./scripts/vm_ctl.sh stop      # 关机（保留 500GB 硬盘，停扣 CPU/RAM）
./scripts/vm_ctl.sh pull      # 拉取刷机包和分区镜像到本地 ./out_fairlady/
./scripts/vm_ctl.sh delete    # 彻底删除实例和硬盘（账单归零）
```

### 3.2 在编译机内同步 + 自动适配 + 编译
登录后**务必先开 `tmux`**（防断线中断）：
```bash
tmux new -s build
# 同步源码 -> 自动跑 QPR2 适配 -> breakfast fairlady userdebug -> m pixelos
~/scripts/sync_and_build.sh
```
常用参数：
- **只同步并适配，先不编译**：`~/scripts/sync_and_build.sh --sync-only`
- **增量复编（跳过同步）**：`~/scripts/sync_and_build.sh --build-only`
- **顺手回退 2026-11-15 高刷闪屏提交编译验证**：`~/scripts/sync_and_build.sh --revert-flicker-commits`
- **编译 `user` 版本**（配合签名日用）：`~/scripts/sync_and_build.sh --user`

> **缓存策略（针对 500GB 磁盘优化）**：脚本默认启用 `USE_CCACHE=1`（50GB）和 `KERNEL_CACHE_DIR=~/.kernel-cache`（`KERNEL_CACHE_MAX_GB=35`）以加速 Kleaf 6.12 内核复编，**不启用**占 125 GiB 的本地 `bazel-remote`，避免 500GB 磁盘爆盘。

---

## 4. QPR2 适配脚本做的改动（[scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh)）

`sync_and_build.sh` 会在 `repo sync` 后自动执行以下改动：
1. 生成 `device/oneplus/fairlady/custom_fairlady.mk`（继承 `vendor/custom/config/common_full_phone.mk`、`PRODUCT_NAME := custom_fairlady`）并更新 `AndroidProducts.mk`。
2. **QPR2 NXP Weaver2 迁移**（官方 `infiniti` `a046bfe` + `sm8650-common` `e87d96b10ede`）：
   - `device/oneplus/fairlady/device.mk`：`android.hardware.weaver-service.nxp` → `android.hardware.weaver2-service.nxp`
   - `device/oneplus/sm8850-common/config.fs`：同步更新 `[vendor/bin/hw/android.hardware.weaver2-service.nxp]`
   - 新增 `device/oneplus/sm8850-common/sepolicy/vendor/file_contexts` 并在 `BoardConfigCommon.mk` 追加 `BOARD_VENDOR_SEPOLICY_DIRS += $(COMMON_PATH)/sepolicy/vendor`
3. **Overlay 清理**：把 `overlay-lineage` 复制为 `overlay-custom`，保留 `Aperture` / `Settings` / `SystemUI` 覆盖项，移除仅 LineageSDK 存在的 `lineage-sdk/` XML。
4. **其余 QPR2 可能遇到的细节**：
   - `CONFIG_PSI`：6.12 内核通常已开启，如首次启动黑屏需检查 defconfig。
   - 状态栏右侧 4dp padding 丢失：如需要可参照 `PixelOS-17/android_device_motorola_dubai@63a4a98e47a2` 在 `overlay-custom` 补回。
   - 签名日用（可选）：参照 [Signing Builds](https://blog.pixelos.net/docs/maintainers/guide/signing-build)，使用 `vendor/lineage-priv/keys` 生成私钥后再编 `--user`。

---

## 5. 高刷闪屏（LineageOS Issue #1310）已核实提交与验证方法

- **现象**：并非 144/165Hz 持续频闪，而是 **60Hz（静置降频）↔ 144/165Hz（触控升频）切换瞬间**在暗色/纯黑背景出现肉眼可见亮度跳变；120Hz ↔ 60Hz 几乎不可察觉；锁定 `min=max` 完全消失。`dmesg` 可见 `[PWM_SWITCH][ERR] oplus_set_pwm_turbo_debug:1015 Failed to set pwm turbo status, because it is unsupport`。
- **已核实的两个 2026-11-15 高嫌疑提交（均确认存在于当前 `lineage-24.0` HEAD 中）**：
  1. `device/oneplus/fairlady` — **`844937fe11ad4df5f5261b1ee9053093cb63c87d`**（`fairlady: Set the panel color effect for each color mode`）：新增 `init.oplus.fairlady.rc`，按 `persist.sys.sf.native_mode`（301/303/307）向 `/sys/kernel/oplus_display/seed` 写入 `101/102/100`。
  2. `device/oneplus/sm8850-common` — **`460a14098c432d41f77633292cd25415fda77a23`**（`sm8850-common: Use the wide color gamut calibration of color modes`）：在 `common.mk` 新增 `$(call soong_config_set_bool,qtidisplay,wcg_vendor_render_intents,true)`。
- **A/B 对比验证**：
  - 第一轮先按默认代码编一版确认能否复现；
  - 第二轮加 `--revert-flicker-commits` 回退上述两个提交（借助 `ccache` + `KERNEL_CACHE_DIR` 快速增量出包）刷机对比。

---

## 6. 刷机红线与安全 Clean Flash 路线（2026-12-22 实机复盘更新）

### 6.1 🚨 绝对红线（血泪踩坑 + `PLZ110` `abl.img` 反编译实锤）

1. **【红线 1 — 最致命】刷任何分区前必须先验证传统 Fastboot 是否秒退**：
   - 国行 `PLZ110` 的 `abl.img` 在进入传统 Bootloader Fastboot 前会强制调用 `fastboot_unlock_verify()`，校验**官方深度测试 APK** 写入 `oplusreserve1` 的 RSA 签名；未走完官方深度测试的机器（如第三方漏洞工具直接解锁 BL），一进传统 Fastboot 就会在 1 秒内报校验失败并强制重启。
   - **实操铁律**：动手刷机前先跑一次 `adb reboot bootloader`：
     - **能稳停在 Fastboot 界面** → 走下方 **6.2 路线 A（标准刷机）**；
     - **1 秒闪退重启** → **严禁在 `super` 还是旧 ColorOS 时刷完 `boot`/`recovery` 后执行 `fastboot reboot bootloader`**！否则会直接锁死在 `Orange State (1s) ↔ Fastboot 秒退 (1s)` 死循环（物理按键无法打断，只能 9008 救砖）。必须先走完官方 7 天深度测试，或严格改走 **6.3 路线 B（纯 `fastbootd` 一步到位全刷）**。
2. **【红线 2】严禁跨代号混刷**：仅刷 `fairlady`（`PLZ110`）专属包与固件，**绝不混用 OnePlus 15（`infiniti` / `PLK110`）的任何 `abl` / `efisp` / 固件 / ROM**。
3. **【红线 3】严禁擦除校准与基带分区**：**绝不执行** `fastboot erase persist` 或擦除 `modemst1`、`modemst2`、`fsg`、`ocdt`（屏下指纹校准与 IMEI 丢失不可逆）。
4. **【红线 4】严禁刷魔改/降级 `abl.img` 与回锁 BL**：SM8850 Secure Boot 对 `abl.img` 有硬件签名校验且有防回滚（ARB）熔丝；15T 没有无校验旧版 `abl` 可降，刷入类原生期间及之后**严禁 `fastboot flashing lock` 回锁 BL**。
5. **【红线 5】原厂 ColorOS `fastbootd` 的两个已知坑**：
   - `fastboot flash --slot=all modem modem.img` 在原厂 ColorOS `fastbootd` 会报 `Operation not permitted`（正常保护，跳过即可，`adb sideload` 完整包时 `update_engine` 会写入 `modem`）；
   - 原厂 ColorOS `fastbootd` 下执行 `fastboot reboot recovery` 只是切回内存里仍在运行的旧 Recovery，**不会冷重启加载新刷的 `recovery_a`**。
6. **【红线 6】误入高通 9008 的预防与退出**：
   - 插着 USB 线同时按住 **音量加 + 音量减** 会直接掉进高通 **9008（EDL）黑屏无字模式**（macOS 无驱动不可见，Windows 设备管理器显示 `Qualcomm HS-USB QDLoader 9008`）；
   - **退出 9008 唯一硬件组合键**：**先拔掉 USB 线**，长按 **「电源键 + 音量加」10～15 秒**直到震动（单按电源键或电源+音量减无法触发 PMIC 断电）。

---

### 6.2 路线 A：已通过官方深度测试（传统 Fastboot 稳定不秒退 — 最推荐）

前提：已在 ColorOS 走完官方 7 天深度测试、`adb reboot bootloader` 能稳定停在 Fastboot，电量 ≥ 60%，已备好数据。

```bash
# 1. Bootloader (fastboot) 留档原厂变量并刷入核心引导与 Recovery 分区
fastboot getvar all > fairlady_stock_fastboot_vars.txt 2>&1
fastboot flash boot out_fairlady/boot.img
fastboot flash init_boot out_fairlady/init_boot.img
fastboot flash vendor_boot out_fairlady/vendor_boot.img
fastboot flash dtbo out_fairlady/dtbo.img
fastboot flash vbmeta out_fairlady/vbmeta.img
fastboot flash recovery out_fairlady/recovery.img

# 2. 在 Bootloader 界面用音量键选择 "Recovery mode" -> 电源键确认，进入 PixelOS 17 Recovery
# 3. 手机进入 Advanced -> Enter fastboot（进入 PixelOS 17 fastbootd）
#    - 若原底包为 ColorOS 16，先将 41 个 Android 17 官方固件刷齐到双槽：
./scripts/flash_fw_17_slot_all.sh
#    - 清空 ColorOS 动态分区布局（必做）：
fastboot wipe-super out_fairlady/super_empty.img

# 4. 手机退回 PixelOS Recovery 主菜单：
#    Factory reset -> Format data/factory reset（确认清空）
#    Apply update -> Apply from ADB
adb -d sideload out_fairlady/PixelOS_fairlady-*.zip

# 5. 刷完（进度 ~47% / Total xfer: 1.00x）选 Reboot system now，等待 5–10 分钟首次开机
```

---

### 6.3 路线 B：BL 已解锁但传统 Fastboot 秒退（全程 `fastbootd` 一步到位法）

适用场景：BL 确认为 `unlocked: yes`，但未走官方深度测试导致 `adb reboot bootloader` 秒退重启。**核心原则：全程在同一次 `fastbootd` 会话里把所有分区一口气刷齐，绝不中途执行 `reboot bootloader`！**

```bash
# 0. 在 Mac 上提前从 out_fairlady/PixelOS_fairlady-*.zip 解包 payload.bin 全部镜像到 out_fairlady/unpacked/
#    （含 system / system_ext / vendor / product / odm / vendor_dlkm / system_dlkm / vbmeta_system / vbmeta_vendor 等）

# 1. 在 ColorOS 桌面打开 USB 调试，只进 fastbootd（绝不执行 adb reboot bootloader！）
adb reboot fastboot
fastboot getvar is-userspace   # 确认输出 yes
fastboot getvar unlocked       # 确认输出 yes

# 2. 若当前底包为 ColorOS 16，先刷 Android 17 固件（跳过报 Operation not permitted 的 modem）
#    若已是 ColorOS 17 (17.0.1.200) 底包，跳过此步

# 3. 清空 super 并一次性写入全部 PixelOS 17 动态分区（同一 fastbootd 会话，中途绝不重启！）
fastboot wipe-super out_fairlady/super_empty.img
for p in system system_ext vendor product odm vendor_dlkm system_dlkm; do
  fastboot create-logical-partition "${p}_a" 0 || true
  fastboot flash "$p" "out_fairlady/unpacked/${p}.img"
done

# 4. 刷齐全部引导、校验与 Recovery 分区
for p in boot init_boot vendor_boot dtbo vbmeta vbmeta_system vbmeta_vendor recovery; do
  fastboot flash "$p" "out_fairlady/unpacked/${p}.img"
done

# 5. 清空用户数据并直接重启进 PixelOS 17 桌面（严禁 reboot bootloader！）
fastboot -w
fastboot reboot
```

> **刷进 PixelOS 17 之后的后续更新（v2 / v3）**：无论你最初走的是路线 A 还是路线 B，进入 PixelOS 17 后后续所有升级都只需 `adb reboot recovery` → `adb sideload PixelOS_v2.zip`（或 `adb reboot fastboot` 进 PixelOS `fastbootd`），**不再需要传统 `reboot bootloader`**。

---

## 7. 刷机后回归测试与日志抓取命令

回归测试重点覆盖 9 大类：
1. **SYS-01~04**：首次开机（等待 5–10 分钟）、Setup Wizard、`adb shell getenforce`（`Enforcing`）、24 小时稳定性 / `logcat -b crash`。
2. **DISP-01~05（高刷闪屏专项）**：开启“显示刷新率”，对比 120↔60Hz、144/165↔60Hz、10%–25% 低亮度、以及 `min=max` 锁定表现。
3. **FP-01~03**：指纹图标对齐、灭屏/AOD 20 次解锁成功率、暗屏解锁瞬间是否闪白/跳亮。
4. **DT2W-01~02**：灭屏双击亮屏、遮挡距离传感器防误触、重启后配置保持。
5. **HA-01~04**：线性马达震感调校、双扬声器立体声、蓝牙音频（AAC/LDAC）、运营商/微信语音通话。
6. **NET-01~05**：双卡与 IMEI/基带、VoLTE、5G 切换、Wi-Fi 6/7、蓝牙与 GPS。
7. **CAM-01~03**：主摄/超广角/长焦/前摄切换、HDR/4K 录像、DRM Info 查看 Widevine L1。
8. **BAT-01~03**：原厂快充握手与温升、夜间 6–8 小时待机掉电（目标 ≤1–1.5%/h）、深色高刷 30 分钟发热对比。

故障排查日志抓取命令：
```bash
adb logcat -b all -d > logcat_all.txt
adb logcat -b crash -d > logcat_crash.txt
adb logcat -d | grep -iE "kGestureDoubleTap|fingerprint|haptics|avc:" > logcat_filtered.txt
adb shell dmesg | grep -i pwm > dmesg_pwm.txt
adb shell dmesg | grep -iE "drm|panel|dsi|oplus" > dmesg_display.txt
adb shell dumpsys SurfaceFlinger > surfaceflinger_dump.txt
adb shell dumpsys display | grep -iE "mRefreshRate|mDisplayMode|activeMode|colorMode"
adb shell getenforce
```
