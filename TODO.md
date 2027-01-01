# OnePlus 15T (`fairlady` / `PLZ110`) PixelOS 17 实操待办清单

> 配合文档：[README.md](./README.md) ｜ 构建报告：[BUILD_REPORT_v1.md](./BUILD_REPORT_v1.md) ｜ 最后更新：2027-01-01

---

## 🎯 当前待办（上游长期盯防 + 整机备份 & 运维 · 共 4 项）

### 1. 【P1 · 后续版本观察】上游对齐与全网重点盯防仓库（已封装为工作区 Skill `fairlady-upstream-watch`，强制「先复现取证、再合入」）
- [ ] **【观望 · 上游对齐】`LineageOS/android_hardware_oplus` `#514990`（`extract-utils-ext` 按 SystemUI 策略生成温控表）**：待官方合并并由 TheMuppets 重生新版 `thermal-engine.conf` 后，评估直接切回官方生成版、移除本地 `patches/v6/thermal-engine.conf` 覆盖；另 `#523627` / `#523629`（源码编高通 PAL 音频栈）改动面极大，待上游合并并经社区验证稳定后再评估。
- [ ] **【观望 · 底包齐平】`TheMuppets` `17.0.2.301` 完整闭源驱动 + 41 分区底包升级**：v8 已先行对齐 `17.0.2.301` `BuildFingerprint`（并保持与机内 `17.0.1.200` 固件 100% 兼容）；待后续有较大底包更新时再统一做一次 41 分区固件 + `vendor` blobs 齐平。
- [ ] **【按需可选】crDroid / adi8900 附加生态组件**：原生红外遥控 App（`ConsumerIR`）、杜比全景声（`Dolby Atmos`）。
- [ ] **全网重点盯防仓库清单**：
  - `LineageOS/android_hardware_oplus`（`lineage-24.0` — 传感器 FusionLight、马达、nrmodeswitcher、Oplus HAL）
  - `LineageOS/android_device_oneplus_fairlady` & `LineageOS/android_device_oneplus_sm8850-common`（`lineage-24.0` — 15T 与 SM8850 官方维护主线）
  - `LineageOS/android_device_oneplus_infiniti`（`lineage-24.0` — 同代 OnePlus 15 借鉴项，需逐项核对 15T 硬件差异）
  - `LineageOS/android_kernel_oneplus_sm8850` / `devicetrees` / `modules`（`lineage-24.0` — 内核与显示/温控驱动）
  - `crdroidandroid/android_device_oneplus_fairlady` & `sm8850-common` & `hardware_oplus`（`17.0` — neobuddy89 维护，紧跟 15T 细节打磨）
  - `adi8900/device_oneplus_sm8850-common` & `beet-stuffs/device_oneplus_infiniti`（SM8850 进阶调校、Dolby/IR 参考）
  - `PixelOS-AOSP/android_packages_apps_OplusParts` & `PixelOS-AOSP/android_frameworks_base`（`seventeen-qpr2` — PR `#4` 状态与月度安全补丁）

### 2. 【P1 · 运维避坑备忘】NXP SN220 固定 NFC UID 模块（`nfc_uid_clone`）持久化铁律
- [x] **已根治随机 `08:xx` 回退并加上 OTA 首启自愈 `service.sh`（2027-01-01 实机验收通过）**：
  - **根因**：SN220 的 `LA_NFCID1 (0x33)` 为易失寄存器；在 `phNxpNciHal.cc` 中，`NXP_CORE_RF_FIELD` 在第 2060 行下发，而第 2181–2189 行只要遇到 `isNxpRFConfigModified()` / `isNxpConfigModified()` / `fw_dwnld_flag` / `setConfigAlways`（包括每次 OTA 切槽首次开机）就会下发 `CORE_RESET (20 00 01 00)` 把 `0x33` 清回随机 `08:xx:xx:xx`。
  - **永久生效配置**：写到 `NXP_CORE_RF_FIELD={ 20, 02, 07, 01, 33, 04, <4字节UID> }`，保持 `NXP_SET_CONFIG_ALWAYS=0x00`，**绝不删除** `libnfc-nxpConfigState.bin`；保留 `skip_mount` + `post-fs-data.sh` 单文件 `mount -o bind`；并配套 `service.sh` 在 `sys.boot_completed=1` 后延后 8 秒自动对开启中的 NFC 执行一次 `svc nfc disable && sleep 2 && svc nfc enable` 无感自愈（Android 17 `libnfc-nci` 已移除 `NFA_DM_START_UP_CFG`）。
  - **日后维护注意**：(1) `nfc_uid_clone` 位于 `/data/adb/modules/`，OTA 保数据升级后自动保留并重新挂载 + 自动自愈；(2) 修改挂载文件禁止原地 `sed -i`（换 inode 需 `umount` + `chcon` + 重新 `mount -o bind`）；(3) 每次升级底包 `vendor` 固件后，如 `/vendor/etc/libnfc-nxp.conf` 上游有新增字段，可基于新版文件重新应用上述 2 处修改。

### 3. 【P1 · 运维】基于 v7 做整机流式备份到局域网 Windows 备份机（`D:\OnePlus15T_Backup_v7\`）
- [ ] **底层非系统分区只读备份（~300 MB 压缩）**：`oplusreserve1/2/3/5`、`persist`、`modemst1/2`、`fsg`、`fs_bkup`、`ocdt`、`efisp`、`ompdt`、`qmcs`、`spunvm`、`mdm1oemnvbktmp`、`oplus_sec`、`keymaster`、`secretkeeper`、`vm-persist`、`splash`、`DRIVER` 及当前 v7 `boot`/`init_boot`/`vendor_boot`/`recovery`/`dtbo`/`vbmeta` + `SHA256SUMS.txt`；
- [ ] **用户环境与非游戏应用全量流式备份**（排除 9 个大型游戏，直写 `Administrator@192.168.34.136` `D:` 盘，0 占用 Mac 硬盘）：`/data/adb`、`settings_ssaid.xml`、Wi-Fi/蓝牙/短信/联系人/桌面布局、`/sdcard` 及含 25.7 GB 微信在内的全部 64 个非游戏应用（另建议用 Windows PC 微信官方“备份与恢复”额外留一份跨机通用备份）。

### 4. 【运维】GCP 编译机账单、发版规范与预算管理
- [x] **固定发版上传规范（严禁走家用宽带上行）**：每次编译完 ROM，直接在 **GCP 编译机内通过 `rclone copyto ... gdrive:OnePlus15T-PixelOS17/<zip> --drive-chunk-size 128M`** 机房直传 Google Drive，传完再关停编译机；手机刷机包单独走临时 GCS 高速拉到 Mac 后 USB/无线推送。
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
- **国内 A-GPS / SUPL 冷启动加速**：默认 `carrier_config` 使用 `supl.google.com:7275`，按需评估给 `box_for_root` 放行或调整国内友好 SUPL。
- **LineageOS Gerrit 备选观察项**：`#504300`（ADFR/qsync，风险偏高暂不合入）、`#507346`（DT2W 与单击共存，按需）、`#509163` + `#509164`（WLAN MAC 传播/反转，低优先级）。
- **底层伪回锁备忘（最后备选，非必要勿碰）**：仅当极严苛硬件 Key Attestation 场景必需、且已备份 `persist` 并核实 `PLZ110` 存在不触发 ARB 的可用 `abl` 时再评估；**严禁混用 `PLK110` 任何 `abl`/`efisp` 文件**。

</details>

---

## 📦 已归档历史里程碑（v1 → v9，全部完成 ✅）

<details>
<summary>✅ 阶段十一：v9 Android 17 PCC 资讯一览根治 + PixelOS 上游框架/设置全套同步（2027-01-02，<code>PixelOS_fairlady-17.2-Choe-20270101-1756-v9.zip</code>）</summary>

- [x] **【P0 · 独家根治】修复 Android 17 QPR2 资讯一览（At a Glance）开关闪退（`[3.19/5]`）**：在 `frameworks/base/core/res/AndroidManifest.xml` 为 `WRITE_SECURE_SETTINGS` 补上 `android:permissionFlags="allowedInPrivateComputeCore"`，解决 Google Play 将 ASI 自动升级到 `C.10+`（PCC 沙盒 UID `30154`）后点击任意开关必现 `SecurityException` 闪退的问题。
- [x] **【P1】同步 PixelOS `frameworks/base`（`9d9745e51`）与 `packages/apps/Settings`（`16448b76`）**：
  - TrickyStore 包名列表移出普通 App 进程堆内存（`8c017a401` + `61a59e5e`），降低防作弊/银行 App 扫内存风险；
  - 新增原生状态栏实时网速显示（`NetworkTraffic [1/2]+[2/2]`）；
  - 下拉「互联网 / 蓝牙」弹窗 4 枚开关升级为 Material 3 `MaterialSwitch`（`836326754`），修复 QS 网络弹窗双层进度条（`9d9745e51`）；
  - 修复关 AOD 场景下 `DozeParameters` 与 `ControlScreenOffInteractor` 竞态导致的 ColorFade 息屏渐暗动画消失（`99a1e5ad5`）；
  - 修复锁屏提示词被超声波指纹图标遮挡（`d56521fa2`）及充电控制设置页圆角/动画（`86a9dd4d` / `63e7adae`）。
- [x] **【P2】修正 `ro.product.marketname=OnePlus 15T` 至 `system_ext.prop`**（避开 Treble `vendor.prop` 过滤，静态验证 `system_ext/etc/build.prop:92` 生效）。
- [x] **建立工作区 Skill `fairlady-upstream-watch`**：15 个 GitHub 仓库（含一加 15 `infiniti` 兄弟仓）+ 7 个 LineageOS Gerrit 项目自动巡检，强制执行「先复现取证，再合入」门禁。
- [x] **一键流水线发版**：30 核零报错编译出包（SHA-256 `b02d7c44d2e9ea0ba22546274d2e48f0e4a52b06f2198a2d2135b8aa3742e133`），GCP 机房内网 `rclone` 直传 Google Drive（`29.4 MiB/s`）+ 临时 GCS（`1.3 GiB/s`）并立即关停编译机。

</details>

<details>
<summary>✅ 阶段十：v8 上游 LineageOS + crDroid 深度对齐与全套触感/显示/稳定性升级（2027-01-01，<code>PixelOS_fairlady-17.2-Choe-20270101-1135-v8.zip</code>）</summary>

- [x] **【P1】根治暗光自动亮度震荡（LineageOS `#522653` / `4f345a64`）**：`FusionLightUtils.h` 改为 `AServiceManager_isDeclared` + `AServiceManager_waitForService`，确保 lazy HAL `ISensorFeature` 按需唤醒。
- [x] **【P1】开启高通子系统独立重启 SSR（LineageOS `#524585`）**：在 `sm8850-common/properties/vendor.prop` 写入 `persist.vendor.ssr.restart_level=ALL_ENABLE`，防止 ADSP/CDSP/Modem 崩溃带崩整机。
- [x] **【P1】修复开机 5G NR（SA+NSA）设置失败（LineageOS `#524560`）**：`nrmodeswitcher.rc` 推迟至 `on property:sys.boot_completed=1` 启动。
- [x] **【P1】QTI 线性马达升级 AIDL HAL v2 + 组合原语 + 谐振斜坡合成（LineageOS `#518473` / `#518474` / `#518660`）**：与 v6 15T `0809` 原厂波形表无缝兼容，启用 Android 17 `COMPOSE_EFFECTS` / MSDL 及 `QUICK_RISE` / `SLOW_RISE` / `QUICK_FALL`。
- [x] **【P1】状态栏精准贴齐前摄挖孔（crDroid `b2d72774`）**：竖屏状态栏高度 `168px → 135px` + `33px` top padding 居中内容、横屏保持不变。
- [x] **【P2】日用微调与指纹对齐**：补齐 `ro.product.marketname=OnePlus 15T`、扩展 `privapp.list`（Aperture/OplusCamera/抖音/GCam HFR）、UFS `read_ahead_kb=128`，并将 `BuildFingerprint` 对齐 `17.0.2.301`（`acab0695`）。
- [x] **一键流水线发版**：30 核增量编译 18m43s 零报错出包（SHA-256 `121ecb67e5da7e4a86ccdf1b7cf744bd5a11a452f44512be4df246f222afc912`），GCP 机房内网 `rclone` 直传 Google Drive 公开分享后立即关停编译机。

</details>

<details>
<summary>✅ 阶段九：v7 相机 HAL 稳定性与一加相机全链路深度修复构建、直传 Drive 与无缝 OTA 验收（2027-01-01，<code>PixelOS_fairlady-17.2-Choe-20261231-1647-v7.zip</code>）</summary>

- [x] **【P0】关闭 `OplusHMonitor` 误杀相机 HAL（根治原生 Aperture 60ms 秒退与相机 HAL `SIGABRT`）**：在 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh) `[3.17/5]` 编译期修改 `odm/etc/camera/CameraHWConfiguration.config` 第 32 行 `AllowOplusHealthMoniterAbort = FALSE;`，实机无挂载原生生效。
- [x] **【P0】修复一加相机自拍人像 `SIGSEGV`（`libAncSegmentSdk.so`）与 NPU FastRPC 权限**：将 `/odm/lib/rfsa/adsp`、`/odm/lib64/aiframe/cdsp` 标注为 `same_process_hal_file`，并在 `opluscamera_app.te` 与 `sm8850` `domain.te` 原生放行 `vendor_qdsp_device` / `vendor_xdsp_device`（`/dev/fastrpc-nsp1000`），`sepolicy_neverallows` 100% 通过。
- [x] **【P1】修复一加相机拍完点左下角缩略图跳相册耗时 8s → 2s**：补齐 `/data/vendor/camera_process`、`/data/vendor/camera_rus`、`/data/vendor/cam_alog` 的 `vendor_camera_data_file` SELinux 标签。
- [x] **【P1】抑制 `APS_ALOG` (`libalog.so`) 调试刷日志与高 CPU**：内置零售属性 `ro.build.release_type=true`、`ro.version.confidential=false`、`persist.sys.assert.panic=false`。
- [x] **GCP 机房直传 Drive + 原生 A/B 无缝 OTA 升级验收**：GCP 编译机内 `rclone` 直传 Google Drive 公开分享后关停编译机（SHA-256 `c0ae37ea9e4c9b890007d2225869f4a0e0052c90eeadb0db358fa56790750477`）；USB 推包经原生 `UpdateEngine` 无缝写入 `_a` 槽 + `ksud boot-patch --ota --flash --kmi android16-6.12` 原地保 Root + 卸载临时相机热修模块 `fix_oplus_cam_hmonitor`，开机 20s 一次点亮，`SELinux Enforcing`、零相机挂载、零 `/system` OverlayFS、`nfc_uid_clone` 自动挂载全项通过。

</details>

<details>
<summary>✅ 阶段八：v6 旗舰硬件打磨构建、无线无缝 OTA 升级与全项验收（2026-12-31，<code>PixelOS_fairlady-17.2-Choe-20261230-1634-v6.zip</code>）</summary>

- [x] **【P1】15T 原厂强光 1210 nits 阳光屏激发（DBV `4094 → 4333`）+ 温控限亮保护**：核验 15T 原厂 `display_brightness_config_P_7.xml` 及内核 `oplus_display_bl.c` / `oplus_display_pwm.c` 后，在内核 DTSI（`AA616-P-7-A0020` / `AC285-P-7-A0020`）解锁最大背光至 `4333`（`1210.25 nits`），按实测亮度表重缩放 `displayconfig.xml` 与 `OPlusFrameworksResTarget` 曲线，并加入防烧屏温控封顶（`moderate → 799 nits`、`severe → 572 nits`）。
- [x] **【P1】Ultra HDR 真高光动态范围（`<sdrHdrRatioMap>`）**：补齐 `2 nits → 8×` 至 `800 nits → 1×` 映射，实机验证 `mSdrToHdrRatioSpline` 激活，一加相机拍摄的 Ultra HDR 照片在相册呈现真实高光。
- [x] **【P1】15T 原厂 `0809` 线性马达振感波形表重构**：基于 15T 原厂 `odm/etc/vibrator/809/def/` 77 组真实波形生成全新 `standard_effect.h` / `primitive_effect.h` 并编译进 `libqtivibratoreffect.oplus.fairlady.so`，实机验证 `CLICK 15ms` / `THUD 16ms` / `LIGHT_TICK 11ms` / `LOW_TICK 8ms` 全原语无报错。
- [x] **【P1】15T 原厂 `boostCeiling` 温控调频阶梯**：基于 15T 原厂 `sys_thermal_control_config.xml` 重生 `thermal-engine.conf`（35°C 超大核 `2438 → 2880 MHz`，37–40°C `1632 → 2112 MHz`，保留 49–53°C 高温保护）。
- [x] **【P2】高通 GPS XTRA 离线星历走 QCC + AOD 壁纸 + `user` 版蓝牙 SELinux**：内置 `persist.vendor.sys.location.xtra.native_download=false`、`config_dozeSupportsAodWallpaper` 及 `hal_bluetooth_default` `vendor_ramdump_vendor_data_file` 权限，全项 0 AVC 拒绝。
- [x] **无线无缝 A/B OTA 升级 + 破案微信视频号定格元凶**：经原生 `UpdateEngine` 无缝写入 `_b` 槽 + `ksud boot-patch --ota --flash` 原地保留 Root（SHA-256 `587aa0ec2f1a87f007ce9a486f278bb36ca3811b1d26ae80133334db05d87149`）；深挖实锤微信 8.0.81 视频号 `EGLDisplay=0x0` 为 KernelSU `meta-overlayfs`（因 `box_for_root` 携带 `/system/bin/sbfr` 整分区覆盖 `/system`）+ `UMOUNT` 引发 Bionic 重复加载两份 `libEGL.so`（`00:2a` vs `fe:08`），给 `box_for_root` 加 `skip_mount` 重启后彻底根治，与 ROM 无关；GCP 编译机已关停且临时 GCS 桶已删。

</details>

<details>
<summary>✅ 阶段七：v5 构建与无线无缝 OTA 升级（2026-12-30，<code>PixelOS_fairlady-17.2-Choe-20261230-1007-v5.zip</code>）</summary>

- [x] **【P1】原生内置一加 15T 原厂相机（`一加相机` / `com.oplus.camera`，源自 `PLZ110_17.0.2.301`）**：完整集成 172 MB 独立平台签名 `OplusCamera.apk`（含 38 个未压缩 `arm64-v8a` `.so`）、820 个 15T `/odm` 算法库与配置、5 项编译期 HAL/config 修补（保留 BTI 50MP 补丁）及 Android 17 Treble 独立 `opluscamera_app` `coredomain` + 177 条 `same_process_hal_file` 标签（覆盖全部 `/odm/lib64/*.so`、`/odm/lib64/camera/*.so` 及 33 个 `/vendor/lib64/` 相机/图形/编解码依赖）；实机验证 **零 Root 热补、零 KernelSU 相机模块、`SELinux Enforcing` 原生冷启动秒开、0 AVC 拒绝**，与自带 `Aperture` 共存且缩略图直跳 Google 相册。
- [x] **【P2】户外强光 HBM 放宽**：在 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh) `[3.13/5]` 修改 `displayconfig.xml`（`minimumLux: 10000→6000`、`timeMaxSecs: 300→1200`、`timeMinSecs: 60→15`），`dumpsys display` 实机核验生效。
- [x] **【P2】双卡切上网卡状态栏 `!` / 隐藏 `5G` 修复**：在 `[3.14/5]` 同步修复 SystemUI Legacy（`MobileConnectionsRepositoryImpl.kt`）与 Kairos（`MobileConnectionsRepositoryKairosImpl.kt`）双管线，当 `rawActiveSubId` 无数据而 `defaultDataSubId` 已连通时自动回退至 `defaultDataSubId`。
- [x] **无线无缝 A/B OTA 升级 + NFC 模块加固**：通过自编原生 `UpdateEngine` Binder 触发器无线将 v5 最终正式版（SHA-256 `152865c420eb2548fdcde9939618212b814dd747f28fac4abdbffa643772109c`）写入闲置 `_a` 槽 + `ksud boot-patch --ota --flash` 原地保留 Root；同步查明并根治 `nfc_uid_clone` 升级后失灵根因（将 `NXP_SET_CONFIG_ALWAYS=0x01` + 启动清理 `libnfc-nxpConfigState.bin` 写入模块，NCI 总线实测 `33 04 43 9F B1 3E` 下发返回 `STATUS_OK`）；GCP 编译机已关停且临时 GCS 桶已删。

</details>

<details>
<summary>✅ 阶段六：v4 构建与无损保数据升级（2026-12-30，<code>PixelOS_fairlady-17.2-Choe-20261230-0311.zip</code>）</summary>

- [x] **【P0】源码原生修复 Android 17 QPR2 `ImageReader` 漏传 `controlledByApp` 死锁（微信发视频卡“正在导出”）**：在 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh) `[3.11/5]` 将 `android_media_ImageReader.cpp:480` 改为 `sp<Surface>::make(gbProducer, controlledByApp)`，已提交上游 PR [PixelOS-AOSP/android_frameworks_base#4](https://github.com/PixelOS-AOSP/android_frameworks_base/pull/4)；刷前卸载临时热修模块 `fix_imagereader_cba`，v4 原生 `libandroid_runtime.so`（`d6870841...`）实测微信发 1080p 视频正常。
- [x] **【P1】精简适配 `OplusParts`（15T 实机节点核验 3/5 匹配，带简体中文）**：在 [manifests/fairlady.xml](./manifests/fairlady.xml) 与 `[3.12/5]` 集成并裁剪 `PixelOS-AOSP/android_packages_apps_OplusParts`，保留并实机验收通过 **左侧 Plus 键自定义**（`event0` scancode `735`）、**旁路供电**（`mmi_charging_enable` + `lineagehealth`）与 **强制 OTG**（`otg_switch`），自动剔除 15T 不兼容的 LTPO 与 Pixel `IPowerExt` 性能模式，SELinux `Enforcing` 下 0 AVC 拒绝。
- [x] **无损保数据升级 + 完整保留 v2/v3 调优**：同独立私钥 `adb sideload` 从 v3 平滑升级至 v4（SHA-256 `8e7f62b185b2b805ed34dfa3138f8408188fdca1c762af3b0b6406ebb840808b`），随后 `fastbootd` 刷入预修补 KernelSU LKM `init_boot` 恢复 Root 与全部 7 个模块，数据与微信 100% 完好；并清理 `/data/adb/service.d/wifi_box.sh.bak` 旧备份，GCP 编译机已关停且临时 GCS 桶已删。

</details>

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
