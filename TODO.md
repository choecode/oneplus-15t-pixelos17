# OnePlus 15T (`fairlady` / `PLZ110`) PixelOS 17 实操待办清单

> 配合文档：[README.md](./README.md) ｜ 构建报告：[BUILD_REPORT_v1.md](./BUILD_REPORT_v1.md) ｜ 最后更新：2026-12-30

---

## 🎯 当前待办（v4 固件 & 运维 · 共 4 项）

### 1. 【P0 · v4 固件】ImageReader 漏传 `controlledByApp` 死锁修复收尾（微信发视频卡“正在导出”）
- **根因（已 100% 实锤）**：Android 17 QPR2 开启 `wb_media_migration` 后，AOSP `ace2e33d96` 在 `frameworks/base/core/jni/android_media_ImageReader.cpp:480` 漏传第 2 参数 `controlledByApp`（默认 `false`），导致 `BufferQueueProducer` 关闭非阻塞/丢帧保护并减少 1 个 slot，触发微信 8.0.80/8.0.81 软编 H.265（`libwxVcodec2.so` + `ImageReader(maxImages=1)` + EGL）在 `BufferQueueProducer::waitForBufferRelease` 永久死锁。
- **已完成**：
  - [x] **v3 实机热修验证通过**：通过可逆 KernelSU Overlay 模块 `fix_imagereader_cba` 将 `/system/lib64/libandroid_runtime.so` `0x19f30c` 从 `mov w2, wzr` 改为 `mov w2, #0x1`（`u:object_r:system_lib_file:s0`），重启后微信 1080p 视频秒发成功；
  - [x] **v4 源码补丁已集成**：已作为 `[3.11/5]` 幂等补丁合入 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh)（`sp<Surface>::make(gbProducer, controlledByApp)`）；
  - [x] **已反哺上游 PixelOS**：提交 PR [PixelOS-AOSP/android_frameworks_base#4](https://github.com/PixelOS-AOSP/android_frameworks_base/pull/4)。
- **待执行**：
  - [ ] **刷入 v4 后清理与回归**：升级 v4 后在 KernelSU 管理器卸载 `fix_imagereader_cba` 临时模块，并实测微信发送 1080p 视频正常。

### 2. 【P1 · v4 固件】`OplusParts` 精简适配验收（左侧 Plus 键自定义 + 旁路供电 + 强制 OTG）
- **15T 实机内核节点核验（2026-12-30 已实测）**：
  - ✅ **左侧 Plus 键**：`/dev/input/event0`（`gpio-keys`，scancode `0x02df` = `735`，`gpio-keys.kl` 已有 `key 735 ASSIST`）→ 100% 匹配；
  - ✅ **旁路供电**：`/sys/class/oplus_chg/battery/mmi_charging_enable`（`system:system`，`vendor_sysfs_usb_supply`）+ `lineagehealth` `IChargingControl` → 100% 匹配；
  - ✅ **强制 OTG**：`/sys/class/oplus_chg/usb/otg_switch`（`vendor_sysfs_usb_supply`）→ 100% 匹配；
  - ❌ **LTPO 开关 / 性能模式**：15T 无 `ltpo_enable` 节点且高通 Power HAL 无 Pixel `IPowerExt` → 已自动剔除。
- **已完成**：
  - [x] 在 [manifests/fairlady.xml](./manifests/fairlady.xml) 新增 `PixelOS-AOSP/android_packages_apps_OplusParts`（`seventeen-qpr2`）；
  - [x] 在 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh) 新增 `[3.12/5]` 幂等裁剪与接线逻辑（删 `ltpo`/`power` 模块、精简 `init.oplusparts.rc` 与 `sepolicy`、补简体中文翻译、注册 `OPlusFrameworksResTarget` `DeviceKeyHandler`）。
- **待执行**：
  - [ ] **编 v4 前同步清单与脚本至 GCP 编译机**：更新 `.repo/local_manifests/fairlady.xml` 与 `~/scripts/adapt_fairlady_pixelos17.sh` 后执行 `repo sync`；
  - [ ] **刷入 v4 后实机验收**：验证「设置 → 系统 → 手势 → 快捷键 (Plus 键)」单击/长按生效、「设置 → 电池 → 旁路供电」与磁贴生效、强制 OTG 磁贴生效且零 SELinux AVC 拒绝。

### 3. 【P2 · v4 固件】修复双卡切换上网卡后状态栏误报 `!` 感叹号且隐藏 `5G` 图标（`PhoneSwitcher` / `StackedMobileIcon`）
- **现象（2026-12-26 实机复现）**：双卡场景下手动将默认上网卡从卡 1（电信）切至卡 2（移动 5G）并关闭卡 1 数据后，卡 2 实际已连通 5G 且 `VALIDATED`，但状态栏叠层信号图标右下角持续显示 `!` 且不显示 `5G`（临时规避：开关一次移动数据或飞行模式 2 秒即恢复）。
- **根因**：切换默认上网卡后 `PhoneSwitcher` 漏发 `notifyPreferredDataSubIdChanged(2)`，导致 SystemUI `Repo.defaultSubId=2` 但 `Repo.activeSubId` 仍卡在旧值 `1`，`StackedMobileIcon` 据此将已关数据的卡 1 当主卡置位 `showExclamation=true`。
- **待执行**：
  - [ ] **复现抓日志**：切卡时同步抓 `adb logcat -b radio -b main` 中 `PhoneSwitcher` / `QtiPhoneSwitcher` 评估路径；
  - [ ] **Telephony / SystemUI 层修复**：核查 `frameworks/opt/telephony` 的 `PhoneSwitcher.onEvaluate()`（确保下发 DDS 回调），并在 `packages/SystemUI` `MobileConnectionsRepositoryImpl` / `StackedMobileIconViewModel` 增加兜底（`activeSubId` 已关数据而 `defaultDataSubId` 已 `VALIDATED` 时以 `defaultDataSubId` 为主卡渲染）。

### 4. 【运维】GCP 编译机账单与预算管理
- [ ] **设好 GCP 预算告警**：在 GCP 控制台 **结算 → 预算和提醒** 设置 \$20 / \$50 / \$90 邮件提醒；
- [ ] **长期不编译时删机归零账单**：确认短期不再编译后，执行 `./scripts/vm_ctl.sh delete` 删除虚拟机与 500GB 磁盘，并核对 `gcloud compute disks list` 无残留磁盘（月费归 \$0）。

---

## 🚨 刷机红线速查（动手前必看）
- **红线 1（最致命）**：刷任何分区前必须先测 `adb reboot bootloader` 能否稳停！如果 1 秒秒退（未走官方深度测试写 `oplusreserve1` 签名），**严禁在旧 `super` 未清时执行 `fastboot reboot bootloader`**，必须走路线 A 或纯 `fastbootd` 一步全刷（路线 B），详见 [README.md](./README.md)。
- **红线 2**：严禁混用 OnePlus 15（`infiniti` / `PLK110`）任何文件；严禁 `erase persist` / `modemst1` / `modemst2` / `ocdt`。
- **红线 3**：严禁刷魔改/降级 `abl.img`；刷入类原生期间及之后严禁回锁 BL（`flashing lock`）。
- **红线 4**：插线按 `音量加+减` 会掉进高通 9008 黑屏；**退出 9008 必须拔线长按「电源键 + 音量加」10–15 秒直到震动**。

---

<details>
<summary>📌 可选进阶研究项（非欠账 Bug，按需自取）</summary>

- **线性马达原厂震感重做（15T 专属）**：参考 `infiniti@7d1e585` 的 `generate_effects.py` 方法，如发现 CLICK/TICK/DOUBLE_CLICK 串味，从 15T 原厂 `odm/etc/vibrator` 重新生成波形表（**严禁直接抄 OnePlus 15 的 816 马达表**）。
- **阳光激发高亮 / `fusionlight` 滞回**：强依赖面板最大背光 dts 与 `hardware/oplus` 配套改动，核实 15T 面板上限后再按需适配。
- **一加原厂相机（`vendor/oplus/camera`）**：当前内置 `Aperture`（已配 15T `1.0x / 3.5x / 7.0x` + 50MP BTI 安全补丁）+ GCam 已满足日用；原厂相机留作独立进阶项。
- **LineageOS Gerrit 备选观察项**：`#504300`（ADFR/qsync，风险偏高暂不合入）、`#507346`（DT2W 与单击共存，按需）、`#509163` + `#509164`（WLAN MAC 传播/反转，低优先级）。
- **底层伪回锁备忘（最后备选，非必要勿碰）**：仅当极严苛硬件 Key Attestation 场景必需、且已备份 `persist` 并核实 `PLZ110` 存在不触发 ARB 的可用 `abl` 时再评估；**严禁混用 `PLK110` 任何 `abl`/`efisp` 文件**。

</details>

---

## 📦 已归档历史里程碑（v1 → v3，全部完成 ✅）

<details>
<summary>✅ 阶段一 & 阶段二：首版编译、救砖恢复 & 路线 B 首次点亮（2026-12-20 ~ 12-22）</summary>

- [x] **Mac 刷机工具准备**：`/opt/homebrew/bin/adb` 与 `fastboot` 升级至 `37.0.1`（注：macOS USB ADB 需带 `ADB_LIBUSB=1`）。
- [x] **v1 首版编译与静态体检**：完成 `PixelOS_fairlady-17.2-20261220-1556.zip`、7 个分区 `.img`、41 个 `PLZ110_17.0.1.200` 固件编译与 49/49 SHA256 校验（见 [BUILD_REPORT_v1.md](./BUILD_REPORT_v1.md)）。
- [x] **9008 / 官方售后救回手机**：恢复纯净底包并保留 `unlocked: yes`。
- [x] **路线 B Clean Flash 一次点亮**：Mac 本地拆包 `payload.bin` + 单次 `fastbootd` 一步刷齐 56 分区，零次碰 `reboot bootloader`，一次进入 PixelOS 17 桌面。
- [x] **补升 `modem` 至 Android 17**：通过自编 PixelOS 17 Recovery 完成 `adb sideload`，全 57 分区齐平 `17.0.1.200`。

</details>

<details>
<summary>✅ 阶段三 & 阶段四：P0 硬件验收、高刷验屏、KernelSU 抓包、v2 独立签名转正日用（2026-12-22 ~ 12-24）</summary>

- [x] **P0 系统与硬件全项验收**：SELinux `Enforcing`、零核心服务崩溃循环；双卡 5G/VoLTE/Wi-Fi/蓝牙/GPS、屏下指纹暗光解锁、DT2W、主摄/长焦/前摄、线性马达、双扬声器、原厂高压快充握手、Widevine L1 全部通过。
- [x] **首版 3 个 QPR2 补丁验收**：`horae` 温控存活（protobuf SONAME 补丁）、`OplusDoze` 抬手亮屏、无线投屏 `libwfdservice` V6 补丁全部正常。
- [x] **高刷闪屏专项（Issue #1310）验收**：60↔120Hz 零闪屏，无需 `--revert-flicker-commits`。
- [x] **稳定性观察**：连续多日主力日用稳定无随机重启（2026-12-29 额外完成电池健康体检：SOH 100%，并部署通用静音音轨守护脚本 `audio_guard.sh`）。
- [x] **KernelSU + 底层备份 + Charles 抓包环境**：安装官方 GKI `android16-6.12` KernelSU LKM + `meta-overlayfs` + ReZygisk + Vector；`dd` 加密备份 `persist` / `modemst1` / `modemst2` / `fsg` / `ocdt`；通过 `trustusercerts` 注入纯系统 Conscrypt 证书完成抓包验证。
- [x] **v2 调优与独立私钥签名（`user + release-keys`）**：吸纳 AOD 息屏壁纸与自动亮度平滑曲线（800/1200ms 防抖）；集成 `Choe` 个人署名与定制开机动画；配置独立私钥 `vendor/lineage-priv/keys` 并加密备份；启用 PixelOS 内置 Play Integrity Spoofing 实测 **BASIC / DEVICE / STRONG 三绿全过**。

</details>

<details>
<summary>✅ 阶段五：v3 最终版构建与无损保数据升级（2026-12-25，<code>PixelOS_fairlady-17.2-Choe-20261225-1014.zip</code>）</summary>

- [x] **【P0】修复 PixelOS 17 QPR2 无线投屏（Miracast / WFD）懒加载 P2P 死锁**：在 `adapt_fairlady_pixelos17.sh` `[3.8/5]` 修复 `WifiDisplayController.java`（提前获取 `mWifiP2pManager` + `requestStopScan` 状态复位），并追加 `persist.debug.wfd.enable=1`。
- [x] **【P1】BTI 安全版 50MP 相机补丁（LineageOS `#515645`）**：在 `[3.9/5]` 针对 SM8850 ARMv8.5-A BTI + PAC 改为写入 8 字节 `bti c; ret`，实机验证 4 镜头 + `8192×6144` 零 `SIGILL` 崩溃。
- [x] **【P1】原生内置 60fps 全屏 `SINGULARITY + Google` 开机动画**：编入 `/product/media/bootanimation.zip`，移除临时开机动画模块。
- [x] **【P0】补齐原厂 `imsvtdaemon`（根治 VoLTE / 视频彩铃 / 切卡挂不断死锁 & 启用 ViLTE）**：从 `PLZ110_17.0.2.301(CN01)` 提取 4 文件集成至 `[3.10/5]`，实机验证 `vendor.imsvtdaemon` 正常注册 `ImsVtService`、0 AVC 拒绝、0 崩溃（注：上游 LineageOS 已于 2026-12-27 合入 `025f3da91a: sm8850-common: Add imsvtdaemon`，后续 sync 后 `[3.10/5]` 将自动跳过注入）。
- [x] **无损保数据升级**：同私钥 `adb sideload` 从 v2 平滑升级至 v3，数据与微信完整保留。

</details>
