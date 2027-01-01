# OnePlus 15T (`fairlady` / `PLZ110`) PixelOS 17 QPR2 构建、刷机与通用排障指南

> 本仓库完整沉淀了在 **GCP 云端低成本从零编译 PixelOS 17 QPR2**（`seventeen-qpr2` / `cp4a` / Kleaf `Linux 6.12` / 独立私钥 `user + release-keys`）、**实机踩坑与 `abl.img` 底层反编译破案**、**绕过国行 Fastboot 秒退一次点亮** 以及 **KernelSU + Charles 抓包日用收尾** 的全部经验与自动化脚本。
>
> 无论你是 **OnePlus 15T 机主想直接安全刷机**，还是 **其他机型开发者想借鉴这套云端编译与排障方法论**，都可以直接按下面两大主线阅读。

---

## 目录

- [第一部分：如果你的手机是 OnePlus 15T（`fairlady`），应该怎么刷？](#第一部分如果你的手机是-oneplus-15tfairlady应该怎么刷)
  - [1.1 设备核对与刷前红线（必读）](#11-设备核对与刷前红线必读)
  - [1.2 两条 100% 安全的刷机路线（路线 A / 路线 B）](#12-两条-100-安全的刷机路线路线-a--路线-b)
  - [1.3 刷后必做：国内 Wi-Fi 修复、KernelSU、备份 EFS 与 Charles 抓包](#13-刷后必做国内-wi-fi-修复kernelsu备份-efs-与-charles-抓包)
  - [1.4 误入 9008 / 无限重启怎么救（实操复盘）](#14-误入-9008--无限重启怎么救实操复盘)
- [第二部分：如果你的手机不是 OnePlus 15T，怎么借鉴这套思路构建自己的 PixelOS 17 并做异常排查？](#第二部分如果你的手机不是-oneplus-15t怎么借鉴这套思路构建自己的-pixelos-17-并做异常排查)
  - [2.1 GCP 云端低成本编译架构（一次全编 ~\$2，复编 <\$0.75）](#21-gcp-云端低成本编译架构一次全编-2复编-075)
  - [2.2 PixelOS 17 QPR2 通用移植清单与典型编译报错解法](#22-pixelos-17-qpr2-通用移植清单与典型编译报错解法)
  - [2.3 官方独立私钥签名（`user + release-keys`）](#23-官方独立私钥签名user--release-keys)
  - [2.4 真机验收与底层排障方法论（`adb` / `dumpsys` / `abl.img` 反编译）](#24-真机验收与底层排障方法论adb--dumpsys--ablimg-反编译)
- [仓库文件索引](#仓库文件索引)

---

# 第一部分：如果你的手机是 OnePlus 15T（`fairlady`），应该怎么刷？

## 1.1 设备核对与刷前红线（必读）

- **目标机型**：OnePlus 15T（国行型号 `PLZ110` / `OP64DDL1`，代号 `fairlady`，SoC 高通 SM8850 骁龙 8 Elite Gen 5）
- **固件底包基线**：`PLZ110_17.0.1.200(CN01)`

### 📦 成品 ROM 下载（v9 最新版 · 已编译签名，开箱即刷）

| 项目 | 说明 |
|---|---|
| **下载链接（v9）** | [PixelOS_fairlady-17.2-Choe-20270101-1756-v9.zip（Google Drive，4.59 GiB）](https://drive.google.com/file/d/1uPhLyBF3gT2gYw1g94hK6jEigsmi3gGA/view?usp=sharing) |
| **构建属性** | PixelOS 17 QPR2 (`seventeen-qpr2` / `CP4A.261205.010`) · `user` + `release-keys` 独立签名 · `SELinux Enforcing` · `Linux 6.12.81` |
| **v9 新增独家根治与 PixelOS 上游同步** | ① **根治 Android 17「资讯一览（At a Glance）」开关闪退**：在 `frameworks/base/core/res/AndroidManifest.xml` 为 `WRITE_SECURE_SETTINGS` 补全 `allowedInPrivateComputeCore`，彻底修复 Google Play 将 Android System Intelligence 自动升级至 `C.10+`（PCC 沙盒 UID `30154`）后点击任意开关必现 `SecurityException` 闪退的问题；② **TrickyStore 防内存扫描强化**（PixelOS `8c017a401` + `61a59e5e`）：将 Xposed/目标包名静态列表移出普通 App 进程堆内存；③ **原生状态栏实时网速**（`NetworkTraffic [1/2]+[2/2]`）；④ **下拉「互联网 / 蓝牙」弹窗 Material 3 新开关**（`836326754`）与网络弹窗双层进度条修复（`9d9745e51`）；⑤ **关 AOD ColorFade 息屏动画修复**（`99a1e5ad5`）：隔离 `DozeParameters` 与 `ControlScreenOffInteractor` 竞态，恢复丝滑渐暗息屏动画并干净进入 `POLICY_OFF`；⑥ **锁屏超声波指纹防遮挡 & 充电控制动画圆角修复**（`d56521fa2` / `86a9dd4d` / `63e7adae`）及 `ro.product.marketname=OnePlus 15T` 移至 `system_ext.prop` 正常暴露 |
| **v8 已含上游对齐与体验打磨** | ① **根治暗光自动亮度震荡（LineageOS `#522653` / `4f345a64`）**：`FusionLight` 等待 lazy HAL `ISensorFeature` 就绪后再初始化（`isDeclared` + `waitForService`），消除开机/重启后永久回退单位校准导致的背光漏光震荡；② **开启高通子系统独立重启 SSR（LineageOS `#524585`）**：设置 `persist.vendor.ssr.restart_level=ALL_ENABLE`（与原厂一致），防止 ADSP/CDSP/Modem 偶发异常带崩整机重启；③ **修复开机 5G NR 模式（SA+NSA）设置失败（LineageOS `#524560`）**：将 `nrmodeswitcher` 推迟至 `sys.boot_completed=1` 启动，避免早于 `qcrild` 就绪返回 `errorCode=2`；④ **QTI 线性马达升级 AIDL HAL v2 + 组合原语 + 谐振斜坡合成（LineageOS `#518473` / `#518474` / `#518660`）**：叠加 v6 的 15T 原厂 `0809` 波形表，全面激活 Android 17 `COMPOSE_EFFECTS` / MSDL 及 `QUICK_RISE` / `SLOW_RISE` / `QUICK_FALL` 细腻触感；⑤ **状态栏精准贴齐前摄挖孔（crDroid `b2d72774`）**：竖屏状态栏高度从 `168px` 压齐至 `135px` 并通过 `33px` top padding 居中内容（横屏不变），消除应用顶部大留白；⑥ **日用微调与指纹对齐**：放行自带相机/一加相机/抖音/GCam 高帧率 HFR（`privapp.list`）、UFS 随机读 `read_ahead_kb=128`，并将 `BuildFingerprint` 对齐上游 `17.0.2.301` |
| **v7 已含修复** | ① **关闭 `OplusHMonitor` 看门狗误杀相机 HAL**（`AllowOplusHealthMoniterAbort = FALSE;`），根治 `vendor.qti.camera.provider` 偶发 `SIGABRT` 及 `Aperture` 60ms 秒退；② **修复一加相机自拍人像 `SIGSEGV`（`libAncSegmentSdk.so`）与 NPU FastRPC 权限**（`/odm/lib/rfsa/adsp` `same_process_hal_file` + `vendor_qdsp_device`/`vendor_xdsp_device`）；③ **一加相机拍完点缩略图跳相册 8s → 2s**（`/data/vendor/camera_process` `vendor_camera_data_file`）；④ **抑制 `APS_ALOG` 调试日志与高 CPU**（`ro.build.release_type=true` / `ro.version.confidential=false` / `persist.sys.assert.panic=false`） |
| **v6 已含旗舰打磨** | ① **户外强光 1210 nits 阳光屏激发（DBV `4094 → 4333`）+ 温控限亮保护**（`moderate → 799 nits`、`severe → 572 nits`）；② **Ultra HDR 真高光动态范围**（`<sdrHdrRatioMap>` `2 nits → 8×` 至 `800 nits → 1×`）；③ **15T 原厂 `0809` 线性马达振感表重构**（77 组原厂波形）；④ **15T 原厂 `boostCeiling` 温控调频阶梯**；⑤ **高通 GPS XTRA 离线星历走 QCC 通道**；⑥ **AOD 息屏壁纸支持 + `user` 版蓝牙 SELinux 规则** |
| **v5 已含修复** | ① **原生内置一加 15T 原厂相机（`一加相机` / `com.oplus.camera`，源自 `PLZ110_17.0.2.301`）**：完整编入 `/system_ext` + 820 个 15T `/odm` 算法库与标定配置、5 项编译期修补、Android 17 Treble 独立 `opluscamera_app` SELinux 域，与 `Aperture` 并存且缩略图直跳 Google 相册；② **户外 HBM 放宽**（`6000 lux / 1200s / 15s`）；③ **双卡切上网卡状态栏 `!` / 隐藏 `5G` 修复**（Legacy + Kairos 双管线） |
| **v4 已含修复** | ① 原生源码修复 Android 17 QPR2 `ImageReader` 漏传 `controlledByApp` 死锁（根治微信 8.0.80+ 软编 H.265 发视频卡“正在导出”，PR [PixelOS-AOSP/android_frameworks_base#4](https://github.com/PixelOS-AOSP/android_frameworks_base/pull/4)）；② 精简集成 15T 实机核验版 `OplusParts`（含简体中文）：左侧 Plus 键自定义、旁路供电、强制 OTG |
| **v3 已含修复** | ① 补齐原厂 `imsvtdaemon`（`PLZ110_17.0.2.301`），根治 VoLTE 彩铃/切卡挂不断死锁并原生启用 ViLTE；② BTI 安全版 50MP 相机补丁（原生暴露 `8192×6144`）；③ Miracast 无线投屏懒加载 P2P 死锁修复；④ 原生内置 60fps 全屏 `SINGULARITY + Google` 开机动画 |
| **v1–v2 已含修复** | 原厂 Oplus 自动亮度平滑曲线、AOD 壁纸、`horae` 温控（QPR2 protobuf SONAME 修复）、`weaver2` 安全服务、`OplusDoze` 抬手亮屏、`libwfdservice` V6 音频接口适配、屏下指纹暗光解锁、60↔120Hz 零闪屏、内置 Play Integrity Spoofing（配 keybox 实测 `STRONG` 三绿全过） |
| **SHA-256 校验** | `b02d7c44d2e9ea0ba22546274d2e48f0e4a52b06f2198a2d2135b8aa3742e133` |

> **v2 / v3 / v4 / v5 / v6 / v7 → v8 无损升级提示**：与 v2–v7 使用同一套独立 `releasekey` 签名。在 PixelOS Recovery 走 `Apply update` → `Apply from ADB` → `adb -d sideload PixelOS_fairlady-17.2-Choe-20270101-1135-v8.zip`（**绝不点 Format data**）即可 100% 保留微信与全部数据（已 Root 用户也可直接开机通过 `UpdateEngine` 无缝刷入闲置槽位 + `ksud boot-patch --ota --flash --kmi android16-6.12` 一键保留 Root）。
>
> **拆包提示**：如需单独提取包内的 `boot.img` / `init_boot.img` / `vendor_boot.img` / `dtbo.img` / `vbmeta.img` / `recovery.img` 或动态分区镜像，直接用本仓库的 `python3 scripts/unpack_payload.py` 拆包即可；刷入前请先核对 `shasum -a 256` 与上方 SHA-256 一致。

### 🚨 6 条绝对红线（血泪踩坑 + `abl.img` 反编译实锤）

1. **【红线 1 — 最致命】刷任何分区前，先跑一次 `adb reboot bootloader` 测传统 Fastboot 会不会秒退！**
   - 反编译 `PLZ110_17.0.1.200/abl.img` 证实：国行 `abl.img` 进入传统 Bootloader Fastboot 前会强制调用 `fastboot_unlock_verify()`，校验**官方深度测试 APK** 写入 `oplusreserve1` 的 RSA 签名；
   - 如果你的机器是用**第三方工具绕过官方 7 天深度测试解锁的 BL**，虽然 `unlocked: yes`，但 `oplusreserve1` 缺少官方签名，一进传统 Fastboot 就会在 **0.1～1 秒内报 `fastboot_unlock_verify error and reboot.` 强制重启**！
   - **铁律**：
     - ✅ `adb reboot bootloader` 能稳停在 Fastboot → 走 **路线 A**；
     - ❌ 一进就秒退重启 → **绝对禁止在 `super` 还是旧 ColorOS 时刷完 `boot`/`recovery` 后执行 `fastboot reboot bootloader`**（会直接锁死在 `Orange State (1s) ↔ Fastboot (1s)` 死循环，物理按键无法打断，只能 9008 救砖），必须严格走 **路线 B**！
2. **【红线 2】严禁跨代号混刷**：只刷 `fairlady`（`PLZ110`）专属包与固件，**绝不混用 OnePlus 15（`infiniti` / `PLK110`）的任何 `abl` / `efisp` / 固件 / ROM**。
3. **【红线 3】严禁擦除校准与基带分区**：绝不执行 `fastboot erase persist`、`modemst1`、`modemst2`、`fsg`、`ocdt`（屏下指纹校准与 IMEI 丢失不可逆）。
4. **【红线 4】严禁刷魔改/降级 `abl.img` 与回锁 BL**：SM8850 有高通硬件 Secure Boot 与 ARB 防回滚熔丝，刷类原生期间及之后**严禁 `fastboot flashing lock`**，也不要乱降老版本底层固件。
5. **【红线 5】刷大分区数据线直连电脑原生 Type-C 口**：严禁经过拓展坞/USB Hub（防止 `super` 传输断流半砖），电量 ≥ 60%，刷前确认 `fastboot getvar snapshot-update-status` 为 `none`。
6. **【红线 6】ColorOS 16 `fastbootd` 的 3 个已知坑**：
   - `fastboot flash --slot=all modem modem.img` 会报 `Operation not permitted`（正常保护，跳过，进 PixelOS Recovery 用 `adb sideload` 补齐即可）；
   - `fastboot wipe-super super_empty.img` 会报 `No such file or directory`（改用 `fastboot delete-logical-partition` 逐个删掉 `my_*` 与 `system_dlkm_oki` 逻辑分区即可）；
   - `fastboot reboot recovery` 不会冷重启（只会退回内存原厂旧 Recovery）。

---

## 1.2 两条 100% 安全的刷机路线（路线 A / 路线 B）

### 路线 A：已通过官方 7 天深度测试（传统 Fastboot 稳停不秒退 — 最推荐）

```bash
# 1. Bootloader (fastboot) 刷入核心引导与 Recovery 分区
fastboot flash boot boot.img
fastboot flash init_boot init_boot.img
fastboot flash vendor_boot vendor_boot.img
fastboot flash dtbo dtbo.img
fastboot flash vbmeta vbmeta.img
fastboot flash recovery recovery.img

# 2. 在 Bootloader 界面用音量键选择 "Recovery mode" -> 电源键确认，进入 PixelOS 17 Recovery
# 3. 手机进入 Advanced -> Enter fastboot (PixelOS fastbootd)
#    若当前底包是 ColorOS 16，先升齐 41 个 17.0.1.200 固件到双槽：
./scripts/flash_fw_17_slot_all.sh
fastboot wipe-super super_empty.img

# 4. 退回 PixelOS Recovery 主菜单：
#    Factory reset -> Format data/factory reset
#    Apply update -> Apply from ADB
adb -d sideload PixelOS_fairlady-*.zip

# 5. 刷完（进度 ~47% / Total xfer: 1.00x）选 No -> Reboot system now（首次开机约 2–5 分钟）
```

### 路线 B：BL 已解锁但传统 Fastboot 秒退（全程 `fastbootd` 一步到位法 — 实机验证一次点亮）

**核心原则**：全程在**同一次 `fastbootd` 会话**里把全部 56 个分区一口气刷齐，**绝不中途执行 `reboot bootloader`**！

```bash
# 0. 本地从完整 zip 拆包 payload.bin 的动态分区与 AVB 分区（自带全量 SHA256 校验）
python3 scripts/unpack_payload.py ./out_fairlady/PixelOS_fairlady-*.zip ./out_fairlady/unpacked

# 1. 在 ColorOS 桌面开 USB 调试，仅进入 fastbootd（绝不敲 adb reboot bootloader！）
adb reboot fastboot
fastboot getvar is-userspace            # 必须为 yes
fastboot getvar unlocked                # 必须为 yes
fastboot getvar snapshot-update-status  # 必须为 none

# 2. 若当前底包为 ColorOS 16，刷入 40 个 17.0.1.200 固件到双槽（自动跳过受保护的 modem）
for p in abl aop aop_config bluetooth cpucp cpucp_dtb dcp devcfg dsp \
         engineering_cdt featenabler hyp hyp_ac_config imagefv keymaster \
         multiimgoem multiimgqti oplus_sec pdp pdp_cdb qupfw \
         secretkeeper shrm soccp soccp_dcd soccp_debug splash spuservice \
         tme_config tme_fw tme_seq_patch tz tz_ac_config tz_qti_config \
         uefi uefisecapp xbl xbl_ac_config xbl_config xbl_ramdump; do
  fastboot flash --slot=all "$p" "./out_fairlady/firmware_17.0.1.200/${p}.img"
done

# 3. 删除 ColorOS 冗余逻辑分区腾出 super 空间，并一次性写入全部 7 个 PixelOS 17 动态分区
for p in my_product my_engineering my_stock my_heytap my_carrier \
         my_region my_company my_preload my_bigball my_manifest system_dlkm_oki; do
  fastboot delete-logical-partition "${p}_a" || true
  fastboot delete-logical-partition "${p}_b" || true
done
for p in system system_ext vendor product odm vendor_dlkm system_dlkm; do
  fastboot flash "$p" "./out_fairlady/unpacked/${p}.img"
done

# 4. 刷齐 9 个引导、校验与 Recovery 分区，并清空 userdata 与 metadata
for p in boot init_boot vendor_boot dtbo vbmeta recovery; do
  fastboot flash "$p" "./out_fairlady/${p}.img"
done
for p in vbmeta_system vbmeta_vendor pvmfw; do
  fastboot flash "$p" "./out_fairlady/unpacked/${p}.img"
done
fastboot erase userdata
fastboot erase metadata

# 5. 直接正常开机（绝不敲 reboot bootloader！）
fastboot reboot
```

> **补齐最后一个 `modem`（2 分钟，不清数据）**：首次进入 PixelOS 17 桌面并开启 USB 调试后，执行 `adb -d reboot recovery` 进入自编 PixelOS Recovery → `Apply update → Apply from ADB` → `adb -d sideload PixelOS_fairlady-*.zip`，由 `update_engine` 把含 `modem` 在内的全套 57 个分区齐平到 Android 17。**以后所有后续更新（v2 → v3）都只需 `adb reboot recovery` + `adb sideload`，再也不用碰 `fastboot`！**

---

## 1.3 刷后必做：国内 Wi-Fi 修复、KernelSU、备份 EFS 与 Charles 抓包

1. **修复国内直连 Wi-Fi 误报“无网络”（Captive Portal）**：运行 [scripts/post_flash_setup.sh](./scripts/post_flash_setup.sh)（免 Root，重启永久生效）：
   ```bash
   adb shell settings put global captive_portal_http_url http://connect.rom.miui.com/generate_204
   adb shell settings put global captive_portal_https_url https://connect.rom.miui.com/generate_204
   ```
2. **安装官方 KernelSU（GKI `android16-6.12` LKM 模式，10 秒可逆）**：
   - 下载官方 `KernelSU` Release 中的 `ksud`、`lkm-aarch64-android16-6.12_kernelsu.ko` 与 Manager APK；
   - 本地修补同版本 `init_boot.img`：`./ksud boot-patch -b init_boot.img -m lkm-aarch64-android16-6.12_kernelsu.ko -o ./out`；
   - 执行 `adb -d reboot fastboot` 进 PixelOS `fastbootd` → `fastboot flash init_boot kernelsu_patched_*.img && fastboot reboot`。
   - **⚠️ KernelSU Metamodule 避坑提示**：如搭配 `meta-overlayfs` 且安装了往 `/system` 写文件的模块（如 `box_for_root` 的 `/system/bin/sbfr`），`meta-overlayfs` 会整分区覆盖 `/system`，在开启 UMOUNT 后导致 Zygote 与 App 的 `/system/lib64/libEGL.so` 设备号（`st_dev`）分裂并重复加载两份 `libEGL.so`（典型症状：微信 8.0.81+ 视频号/聊天视频有声无画、报错 `checkAndUpdateEglState: invalid current EGLDisplay: mEglDisplay=0x0`）。**解法**：给不需要改 `/system` 的模块加空文件 `skip_mount`，或改用 Magic Mount 类 Metamodule。
3. **第一时间备份救命底层分区到电脑（永久留底）**：
   - 在 KernelSU 授权 `Shell` 后，用 `dd` 备份 `/dev/block/by-name/{persist,modemst1,modemst2,fsg,ocdt}` 拉回电脑加密保存（`chmod 600`），备份完关闭 `Shell` Root 权限。
4. **Android 14–17 Charles HTTPS 抓包**：
   - 在 KernelSU 安装 `AlwaysTrustUserCerts`（兼容 Conscrypt APEX `/apex/com.android.conscrypt/cacerts`），重启即可信任手动安装的 Charles 用户证书。

---

## 1.4 误入 9008 / 无限重启怎么救（实操复盘）

- **插线同时按「音量加 + 音量减」掉进高通 9008 黑屏（macOS 不可见、Windows 显示 `QDLoader 9008`）**：
  - **退出 9008 唯一硬件按键**：**彻底拔掉 USB 线**，同时长按 **「电源键 + 音量加」10～15 秒** 直到震动（单按电源键或电源+音量减退不出 9008）。
- **陷入 `Orange State (1s) ↔ Fastboot (1s)` 死循环且按键无法进 Recovery**：
  - 骁龙 8 Elite / SM8850 的 9008 在 Sahara 握手阶段强制校验官方云端动态鉴权，公开免费 Firehose 基本无法使用；
  - 最省心的解法是直接去 **一加/OPPO 官方线下服务中心**，如实说明“系统更新/刷机中断卡重启、只能进 9008，数据已备份直接线刷官方系统即可”（20～30 分钟现场搞定，且会保留 `persist`/`modemst1`/`modemst2` 校准分区）。

---

# 第二部分：如果你的手机不是 OnePlus 15T，怎么借鉴这套思路构建自己的 PixelOS 17 并做异常排查？

## 2.1 GCP 云端低成本编译架构（一次全编 ~\$2，复编 <\$0.75）

| 维度 | 实践经验与避坑要点 |
|---|---|
| **云主机选型** | 使用 **Spot 抢占型虚拟机**（`--provisioning-model=SPOT --instance-termination-action=STOP`）+ 32 vCPU / 128 GiB RAM（如 `n2-standard-32`），成本仅为按需价的 1/3（~\$0.78/h）。遇到区域 `N2D` 或 `SSD` 配额不足时，优先切 `n2-standard-32` + `pd-balanced`。 |
| **500 GB 磁盘控盘技巧** | ① `repo init --depth=1` 省去几十 GB 历史提交；② 启用 `USE_CCACHE=1`（25–50 GB）+ `KERNEL_CACHE_DIR`（35 GB，极大加速 Kleaf 6.12 内核复编）；③ **不要**在 500 GB 盘上开占 125 GiB 的 `bazel-remote`；④ 增量复编或切 `user` 变体前，先删旧 zip 与 `out/target/product/<dev>/obj/PACKAGING/target_files_intermediates` 可立刻腾出 15–30 GB。 |
| **Ubuntu 24.04 必改项** | ① 写入 `/etc/sysctl.d/99-aosp-nsjail.conf`：`kernel.apparmor_restrict_unprivileged_userns = 0`（防 `nsjail` 沙箱报错）；② 补装 `openjdk-21-jdk` 与 `protobuf-compiler`。 |
| **防忘关机烧钱** | 编译脚本在 `m pixelos` 外层包 `set +e ... RC=$? ... set -e`，无论成功还是报错退出，自动拉起 `nohup bash -c "sleep 1500 && sudo poweroff" &`（留 25 分钟供本地拉包，超时自动关机）。 |

---

## 2.2 PixelOS 17 QPR2 通用移植清单与典型编译报错解法

将任意设备的 **LineageOS 24.0 设备树** 移植到 **PixelOS 17 QPR2（`seventeen-qpr2` / `cp4a`）**，按下面 5 步走最顺畅（完整自动化模板见 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh)）：

1. **主清单与产品命名迁移**：
   - Manifest：`https://github.com/PixelOS-AOSP/android_manifest.git` 分支 `seventeen-qpr2`；
   - 新建 `custom_<device>.mk`（继承 `vendor/custom/config/common_full_phone.mk`、`PRODUCT_NAME := custom_<device>`），加入 `AndroidProducts.mk`；
   - 同步清理 `overlay-lineage` → `overlay-custom`（剔除仅 LineageSDK 存在的 `lineage-sdk/` XML）。
2. **QPR2 `weaver2` 迁移**：
   - 将 `android.hardware.weaver-service.nxp` 升级为 `android.hardware.weaver2-service.nxp`，并同步更新 `config.fs` 与 `sepolicy/vendor/file_contexts`。
3. **典型编译报错与通用修复套路**：
   - **闭源库 AIDL/HAL 版本冲突（如 `libwfdservice` 同时拉入 `android.media.audio.common.types` V5/V6）**：在 `vendor/.../Android.bp` 将依赖统一升到 V6（并切 `libaudiofoundation_system`），再用 AOSP 自带的 `prebuilts/extract-tools/linux-x86/bin/patchelf-0_18 --replace-needed` 修补 `.so` 的 `DT_NEEDED`。
   - **LineageOS 私有框架 API 缺失（如 `OplusDoze/PickupSensor.kt` 的 `wakeUpWithProximityCheck`）**：替换为标准 AOSP API（如 4 参数 `powerManager.wakeUp(...)`）。
   - **闭源可执行文件 Protobuf/Abseil SONAME 变更（如 `horae` 缺少 `libprotobuf-cpp-lite-6.33.5.so`）**：**先用 `nm -D <bin> | grep absl` 确认零 `absl::lts_*` 符号引用**（确保 ABI 安全），再用 `patchelf-0_18 --replace-needed` 指向 QPR2 带日期后缀的 SONAME。
   - **Soong `prebuilt_media` 覆盖目标冲突（如替换 `bootanimation.zip`）**：`overrides:` 对同名路径的 `prebuilt_media` 不生效，应直接修改原模块 `Android.bp` 的 `src`（或仅保留单一模块）。
   - **Android 17 QPR2 上游运行时死锁（`ImageReader` 漏传 `controlledByApp`）**：QPR2 开启 `WB_MEDIA_MIGRATION` 后，`frameworks/base/core/jni/android_media_ImageReader.cpp` 第 480 行 `ctx->setSurface(sp<Surface>::make(gbProducer));` 漏传了第 2 参数 `controlledByApp`（默认 `false`），导致 `BufferQueueProducer` 关闭非阻塞/丢帧保护并减少 1 个 slot，触发微信 8.0.80+ 软编 H.265 发视频在 `BufferQueueProducer::waitForBufferRelease` 永久死锁。改为 `sp<Surface>::make(gbProducer, controlledByApp)` 即可彻底根治（已内置于适配脚本 `[3.11/5]`）。

---

## 2.3 官方独立私钥签名（`user + release-keys`）

从 `userdebug/test-keys` 升级为真正的 **`user + release-keys`** 正式日用包（兼容银行/支付/Passkey 基础风控）：
1. 克隆 PixelOS 官方推荐模板 `ItsVixano/android_vendor_lineage-priv_keys` 到 `vendor/lineage-priv/keys`；
2. 修改 `gen_keys_py/config.py` 中的 `SUBJECTS_PARAMS`，运行 `python3 ./gen_keys.py`；
3. PixelOS 17 的 `vendor/lineage/config/common.mk` 已自动 `-include vendor/lineage-priv/keys/keys.mk`，并由 `build/soong/scripts/gen_build_prop.py` 自动标记为 `release-keys`；
4. 切换 `lunch custom_<device>-cp4a-user && m pixelos`；
5. **务必第一时间将 `~/.android-certs` 与 `vendor/lineage-priv/keys` 打包加密备份到本地，绝不上传公开仓库、也绝不丢失**。

---

## 2.4 真机验收与底层排障方法论（`adb` / `dumpsys` / `abl.img` 反编译）

刷入自编译 ROM 后，不要靠肉眼猜问题，按下面 4 类命令快速定位根因：

| 现象 / 排查目标 | 精准定位命令与排障思路 |
|---|---|
| **开机 P0 体检** | `adb shell "getenforce; uname -r; ps -ef \| grep -iE 'horae\|weaver\|fingerprint\|gatekeeper'; logcat -b crash -d"` — 确认 SELinux `Enforcing`、核心 HAL 存活、无崩溃循环。 |
| **自动亮度迟钝** | `adb shell "dumpsys display \| grep -iE 'BrightnessEvent\|mAmbientLux\|Debounce'; dumpsys sensorservice \| grep -i light"` — 若传感器读数正常但亮度不动，检查 `OPlusFrameworksResTarget/res/values/config.xml` 中的 `config_ambientBrighteningThresholds`（默认 5000 即 500% 滞回过于迟钝）与防抖时间（调优为 `800ms / 1200ms`）。 |
| **高刷 / 切频闪屏** | `adb shell "dumpsys display \| grep -E 'supportedModes\|mDisplayModeSpecs\|mActiveMode'"` — 确认面板支持档位与当前上限（可用 `settings put system peak_refresh_rate 165.0` 临时切档做 A/B 对比）。 |
| **面部解锁黑框 / 相机异常** | `adb shell "logcat -d -s OpenCameraCallable:V FaceEnrollController:V CameraService:W"` — 定位是权限/SELinux 拦截，还是 Camera1 预览流与厂商相机 HAL 不兼容（可检查 `vendor.camera.aux.packageexcludelist`）。 |
| **快充协议核验** | `adb shell dumpsys battery` — 无线 ADB 下直插原厂快充头，核验 `AC powered: true` 与 `Max charging voltage`（如 `10000000` 即 10V 高压握手）。 |
| **Bootloader 行为黑盒排查（终极杀器）** | 高通 `abl.img` 内部是 LZMA 压缩的 UEFI ARM64 PE32+（`LinuxLoader.efi`）。在本地用 Python `lzma` 解压 + `objdump -d` 搜关键字符串（如 `Orange State`、`Launching fastboot`、`boot-recovery`），3 分钟即可直接读出厂商 Bootloader 的真实拦截逻辑与按键检测时机，彻底告别盲猜！ |

---

## 仓库文件索引

| 文件 | 用途 |
|---|---|
| [README.md](./README.md) | 完整构建、刷机红线与通用排障指南（本文档） |
| [rom_build_architecture.html](./rom_build_architecture.html) | 可交互的四大核心元素协作全景图与 GCP 500 GB 磁盘空间分布 |
| [QUICK_REFERENCE.md](./QUICK_REFERENCE.md) | 精简版 GCP 环境配置与命令速查 |
| [BUILD_REPORT_v1.md](./BUILD_REPORT_v1.md) | v1 首次编译时间线、3 处 QPR2 报错修复与静态体检报告 |
| [DAILY_TUNING_NOTES_20261224.md](./DAILY_TUNING_NOTES_20261224.md) | 刷机后日用深度调优与排障总结（纯系统 CA、FCM 推送、Gemini 1060、ClashMi/OpenClash 分流与 DNS 坑、`monkey` 自动旋转、Miracast 死锁、Wi-Fi 联动与刷前 Passkey 备份） |
| [DAILY_TUNING_NOTES_20261225.md](./DAILY_TUNING_NOTES_20261225.md) | v3 构建与无损保数据升级实录、独家 ARM64 BTI 50MP 相机修复、Play Integrity 三绿验证、抖音/TikTok 误杀破案、双软路由统一与国内来电标记方案 |
| [DAILY_TUNING_NOTES_20261231.md](./DAILY_TUNING_NOTES_20261231.md) | v4–v6 深度排障与硬件打磨实录（微信视频号 `EGLDisplay=0x0` 双份 `libEGL.so` 终极破案、Android 17 `ImageReader` 死锁 PR `#4`、原生一加相机 SELinux 177 条标签、双卡 `!`/`5G` 修复、15T 1210 nits/Ultra HDR/`0809` 马达/温控/GPS XTRA、无线 `UpdateEngine` 无缝 OTA 与 NFC 缓存破案） |
| [DAILY_TUNING_NOTES_20270101.md](./DAILY_TUNING_NOTES_20270101.md) | v7 相机全链路、NFC SN220 与日用排障踩坑实录（`OplusHMonitor` 看门狗误杀与 Aperture 秒退、一加相机自拍 `SIGSEGV` 与 Treble NPU FastRPC `neverallow` 避坑 + 满血画质核验、缩略图 8s→2s 破案、SN220 固定 NFC UID `CORE_RESET` 与模块挂载三连坑、Google Play 视频 `errorCode 152` 破案、GCP 配额与高速发版流水线） |
| [TODO.md](./TODO.md) | 分阶段实操清单与进阶优化项 |
| [manifests/fairlady.xml](./manifests/fairlady.xml) | PixelOS 17 QPR2 + LineageOS 24 `fairlady` 本地清单 |
| [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh) | 幂等 QPR2 自动适配脚本（含 QPR2 编译修复、Miracast `[3.8/5]` 死锁补丁、BTI 安全版 50MP `[3.9/5]` 补丁、`imsvtdaemon` `[3.10/5]` 注入、`ImageReader controlledByApp` `[3.11/5]` 死锁补丁、`OplusParts` `[3.12/5]`、户外 HBM 放宽 `[3.13/5]`、双卡 `!`/`5G` 修复 `[3.14/5]`、原生 `OplusCamera` 接入 `[3.15/5]`、v6 15T 硬件打磨 `[3.16/5]`、v7 相机稳定性与一加相机 NPU/SELinux 修复 `[3.17/5]`、v8 上游同步与体感/打孔/SSR/I/O 打磨 `[3.18/5]`、v9 Android 17 PCC 资讯一览根治与 `system_ext` 机型名 `[3.19/5]` 与 `--revert-flicker-commits`） |
| [patches/v6/](./patches/v6/) | v6 一加 15T 原厂参数补丁集（4333 DBV / 1210 nits + Ultra HDR `displayconfig_4333.xml`、15T `0809` 马达波形表 `standard_effect.h` / `primitive_effect.h`、`boostCeiling` 温控表 `thermal-engine.conf`） |
| [scripts/sync_and_build.sh](./scripts/sync_and_build.sh) | 云主机 `tmux` 同步与编译封装脚本 |
| [scripts/vm_ctl.sh](./scripts/vm_ctl.sh) | 本地 GCP 虚拟机一键启停/拉包/删机脚本（需先 `export GCP_PROJECT=<your-project-id>`） |
| [scripts/unpack_payload.py](./scripts/unpack_payload.py) | 零依赖纯 Python `payload.bin` 拆包与 SHA256 校验脚本（路线 B 必备） |
| [scripts/flash_fw_17_slot_all.sh](./scripts/flash_fw_17_slot_all.sh) | 41 个 `PLZ110_17.0.1.200` 固件双槽刷写脚本 |
| [scripts/post_flash_setup.sh](./scripts/post_flash_setup.sh) | 刷后一键修正国内 Wi-Fi `generate_204` 检测节点脚本 |

---

## 关联代码仓库与开源致谢（GPL 合规）

本固件构建所依赖的全部上游源码仓库如下：

- **ROM 主源码（Android 17 QPR2）**
  - https://github.com/PixelOS-AOSP/android_manifest （分支：`seventeen-qpr2`）
- **内核源码（Linux 6.12 / Kleaf，GPLv2）**
  - https://github.com/LineageOS/android_kernel_oneplus_sm8850 （分支：`lineage-24.0`）
  - https://github.com/LineageOS/android_kernel_oneplus_sm8850-devicetrees （分支：`lineage-24.0`）
  - https://github.com/LineageOS/android_kernel_oneplus_sm8850-modules （分支：`lineage-24.0`）
- **设备树与 Oplus 硬件抽象层**
  - https://github.com/LineageOS/android_device_oneplus_fairlady （分支：`lineage-24.0`）
  - https://github.com/LineageOS/android_device_oneplus_sm8850-common （分支：`lineage-24.0`）
  - https://github.com/LineageOS/android_hardware_oplus （分支：`lineage-24.0`）
  - https://github.com/PixelOS-AOSP/android_packages_apps_OplusParts （分支：`seventeen-qpr2`，v4 精简保留 Plus 键 / 旁路供电 / 强制 OTG）
  - v2 自动亮度与 AOD 壁纸参考：https://github.com/LineageOS/android_device_oneplus_infiniti （`37145de` / `3a97e4a`）
- **闭源驱动 Blobs（对应 `PLZ110_17.0.1.200(CN01)`）**
  - https://github.com/TheMuppets/proprietary_vendor_oneplus_fairlady （分支：`lineage-24.0`）
  - https://github.com/TheMuppets/proprietary_vendor_oneplus_sm8850-common （分支：`lineage-24.0`）
- **独立签名密钥生成工具**
  - https://github.com/ItsVixano/android_vendor_lineage-priv_keys

感谢 PixelOS 团队、LineageOS SM8850 / OnePlus 15 系列设备与内核维护者、TheMuppets 以及开源安卓社区的贡献！
