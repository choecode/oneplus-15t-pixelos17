# PixelOS 17 QPR2 v4–v6 深度排障与硬件打磨实录（2026-12-31）

> 本文档完整沉淀 2026-12-26 ~ 12-31 在 OnePlus 15T（`fairlady` / `PLZ110`）上从 **v4 → v5 → v6** 迭代过程中的 6 场核心底层排障与工程实战：
> 1. **Android 17 QPR2 `ImageReader` 死锁破案**（微信 8.0.80+ 导出视频卡死，已提上游 PR）；
> 2. **微信 8.0.81 视频号/聊天视频有声无画（`EGLDisplay=0x0`）终极破案**（KernelSU `meta-overlayfs` + `UMOUNT` 触发 Bionic 双份加载 `libEGL.so`）；
> 3. **原生免 Root 集成一加 15T 原厂相机**（Android 17 Treble `opluscamera_app` + 177 条 `same_process_hal_file` 踩坑）；
> 4. **双卡切上网卡状态栏 `!` / 隐藏 `5G` 图标修复**（SystemUI Legacy + Kairos 双管线）；
> 5. **v6 全套 15T 专属硬件调校**（1210 nits 阳光屏、Ultra HDR、`0809` 马达、`boostCeiling` 温控、GPS XTRA）；
> 6. **无线无缝 A/B OTA（`UpdateEngine`）与 NFC 固定 UID 升级失灵破案**。

---

## 目录

1. [微信 8.0.81 视频号有声无画（`EGLDisplay=0x0`）终极破案：KernelSU `meta-overlayfs` 双份 `libEGL.so`](#1-微信-8081-视频号有声无画egldisplay0x0终极破案kernelsu-meta-overlayfs-双份-libeglso)
2. [Android 17 QPR2 `ImageReader` 漏传 `controlledByApp` 死锁破案（微信导出视频卡死，PR `#4`）](#2-android-17-qpr2-imagereader-漏传-controlledbyapp-死锁破案微信导出视频卡死pr-4)
3. [原生集成一加 15T 原厂相机（`OplusCamera`）与 Android 17 SELinux 踩坑（v5）](#3-原生集成一加-15t-原厂相机opluscamera与-android-17-selinux-踩坑v5)
4. [双卡切上网卡状态栏误报 `!` / 隐藏 `5G` 修复（SystemUI Legacy + Kairos，v5）](#4-双卡切上网卡状态栏误报--隐藏-5g-修复systemui-legacy--kairos-v5)
5. [v6 硬件打磨实录：严守 15T 原厂参数，绝不盲抄 OnePlus 15（`infiniti`）](#5-v6-硬件打磨实录严守-15t-原厂参数绝不盲抄-oneplus-15infiniti)
6. [无线 ADB 原生 `UpdateEngine` 无缝 OTA 与 NFC 升级失灵破案](#6-无线-adb-原生-updateengine-无缝-ota-与-nfc-升级失灵破案)

---

## 1. 微信 8.0.81 视频号有声无画（`EGLDisplay=0x0`）终极破案：KernelSU `meta-overlayfs` 双份 `libEGL.so`

### 现象（极具迷惑性）
- 微信更新至 8.0.81 后，刷视频号、朋友圈与聊天里的视频约 **10 条有 9 条定格在封面图**（声音流畅、高通 `c2.qti.hevc.decoder` 后台满帧 30fps 硬解，但 SurfaceFlinger 帧号死锁不动）；
- 同一部手机上 **系统相册、YouTube、浏览器视频全部正常**，甚至微信里 **分辨率 > 1280px 的视频也能正常播放**；
- `logcat` 在后处理线程 `FinderThumbPlayerPostProcessor` 上持续报：
  ```text
  E libEGL  : eglSetBlobCacheFuncsANDROID resulted in an error: 0x300c
  E com.tencent.mm: [SurfaceTexture-12837-1] checkAndUpdateEglState: invalid current EGLDisplay: mEglDisplay=0x0, dpy=0x0
  ```

### 排查悖论与一锤定音的铁证
1. **代码与对照实验全部正常**：反编译微信 `FinderThumbPlayerPostProcessor`（`i73.c8` / `d8` / `g8`）、`libMMPostProcessingJNI.so`、`libXNet.so`、`libEGL.so` 与 `libnativedisplay.so`，并直接用 `app_process64` 加载微信原版 `libXNet.so` + `libMMPostProcessingJNI.so` + 真实 HEVC 硬解在真机实测——**100% 流畅渲染、`dpy != 0x0`**。
2. **微信进程内却出现“薛定谔的 EGL 上下文”**：同一线程上 `createInputTexture()` 调 `glGenTextures()` 连续成功返回 `texId = 1, 2, 3`（证明 OpenGL 上下文存在），几十毫秒后 `SurfaceTexture.updateTexImage()` 调 `eglGetCurrentDisplay()` 却返回 `0x0`！
3. **检查 `/proc/<pid>/maps` 瞬间真相大白**：微信进程中竟然存在**两份设备号（`st_dev`）不同、但 inode 完全相同的 `/system/lib64/libEGL.so`**：
   ```text
   746eb4f000-746eb6c000 r-xp 00018000 fe:08 1941  /system/lib64/libEGL.so   # 副本 B：原生 /system (dm-8)
   7865a8d000-7865aaa000 r-xp 00018000 00:2a 1941  /system/lib64/libEGL.so   # 副本 A：OverlayFS (0:42)
   ```
   同期被双份加载的共有 **8 个系统核心库**：`libEGL.so`、`libGLESv2.so`、`libGLESv1_CM.so`、`libc++.so`、`libandroid.so`、`libbase.so`、`libcrypto.so`、`libwebviewchromium_plat_support.so`。

### 完整因果链
1. 某 KernelSU 模块（实机为 `box_for_root`）仅为了提供一个未被引用的终端快捷脚本 `/system/bin/sbfr` 而未设 `skip_mount`，导致 KernelSU 的 **`meta-overlayfs`** 把**整个 `/system` 分区**套上了一层 OverlayFS（`st_dev = 00:2a`）；
2. **Zygote** 启动时在 OverlayFS 下预加载了 **副本 A**（`00:2a, ino=1941`）的 `libEGL.so` 与 `libnativedisplay.so`；
3. 启动微信时，KernelSU 的 **UMOUNT** 卸载了微信命名空间里的 `/system` OverlayFS，`/system/lib64/libEGL.so` 变回底层块设备 `dm-8`（`st_dev = fe:08, ino=1941`）；
4. 微信 8.0.81 对 `<= 1280px` 视频启用 `libXNet.so` 后处理，其内部使用**绝对路径**调用 `dlopen("/system/lib64/libEGL.so")`。Android Bionic 动态链接器按 `(st_dev, st_ino)` 判重：`00:2a != fe:08`，于是加载出**独立的副本 B**（拥有独立的 `pthread_key_t` 和 `sDisplayMap`）；
5. `libXNet.so` 向**副本 B** 注册了 EGL 上下文（并因副本 A 已向 Adreno 注册过 Blob Cache 而触发 `0x300c` 报错），随后 Java `SurfaceTexture.updateTexImage()` 通过 `libnativedisplay.so` 查询**副本 A** 的 TLS，拿到 `0x0` 报错丢帧，画面永远定格！
6. 大于 `1280px` 的视频、相册、YouTube 与浏览器不走 `libXNet.so` 的绝对路径 `dlopen`，故不受影响；普通非 Root / 未用 `meta-overlayfs` 覆盖 `/system` 的用户也**完全不受影响**。

### 根治方法（零副作用）
- 给无需挂载 `/system` 的模块补上空文件 `skip_mount`（如 `touch /data/adb/modules/box_for_root/skip_mount`，不影响代理内核、iptables 与 WebUI）；
- 如确实需要挂载 `/system` 文件，建议将 `meta-overlayfs` 替换为 **Magic Mount** 类 Metamodule（仅挂载具体修改的叶子文件/子目录，不覆盖整个 `/system` 与 `/system/lib64`）；
- 重启验证 `/proc/1/mountinfo` 无 `/system` OverlayFS，微信视频号、朋友圈与聊天视频全部恢复丝滑播放。

---

## 2. Android 17 QPR2 `ImageReader` 漏传 `controlledByApp` 死锁破案（微信导出视频卡死，PR `#4`）

### 现象
- 微信 8.0.80+ 发送视频触发软件 H.265 压缩（`VideoWriter` / `libwxVcodec2`）时，进度条永久停留在「正在导出」。

### 根因
- Android 17 QPR2（`cp4a`）默认开启 `com.android.graphics.libgui.flags.wb_media_migration` 后，`frameworks/base/core/jni/android_media_ImageReader.cpp` 第 480 行在创建 `BufferItemConsumer(..., controlledByApp=true)` 后，包装生产者 Surface 时写成了：
  ```cpp
  ctx->setSurface(sp<Surface>::make(gbProducer));
  ```
  漏传了第 2 参数 `controlledByApp`（默认 `false`），导致 `BufferQueueProducer::connectCommonLocked()` 关闭非阻塞/丢帧保护并少分配 1 个 buffer slot，令 `ImageReader(maxImages=1) + EGL` 写入方永久死锁在 `BufferQueueProducer::waitForBufferRelease()`。

### 修复（已合入 v4–v6，并提上游 PR）
- 源码一行根治（见 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh) `[3.11/5]`）：
  ```cpp
  ctx->setSurface(sp<Surface>::make(gbProducer, controlledByApp));
  ```
- 上游 PR：[PixelOS-AOSP/android_frameworks_base#4](https://github.com/PixelOS-AOSP/android_frameworks_base/pull/4)。

---

## 3. 原生集成一加 15T 原厂相机（`OplusCamera`）与 Android 17 SELinux 踩坑（v5）

### 目标
- 放弃容易冲突的 KernelSU 相机挂载模块，将一加 15T 原厂相机（`PLZ110_17.0.2.301` `com.oplus.camera`，172 MB APK + 820 个 `/odm` 算法库与标定配置）直接编译进 ROM，做到 **免 Root、`SELinux Enforcing` 零 AVC 拒绝秒开**，并与原生 `Aperture` 并存。

### 关键踩坑与解法
1. **Android 17 Treble 命名空间拦截（`sphal`）**：
   - 初版集成在 `SELinux Enforcing` 下直接闪退，实机抓 `/proc/<pid>/maps` 与 `dmesg` 发现 `opluscamera_app` 属于 `coredomain`，访问 `/odm/lib64/*.so`、`/odm/lib64/camera/*.so` 及 33 个 `/vendor/lib64/` 相机/图形依赖库（如 `vendor.qti.hardware.camera.offlinecamera-V3-ndk.so`）时，因为文件仍为默认 `vendor_file` 标签而非 `same_process_hal_file` 被拒绝加载。
   - **解法**：实机遍历普通拍照、2x、人像、夜景、录像、前置自拍全模式抓取完整依赖清单，在 `device/oneplus/fairlady/sepolicy/vendor/file_contexts` 为全部 177 项精确打标 `same_process_hal_file`，重编后实测全模式秒开、**0 条 AVC 拒绝**。
2. **保留 BTI 安全版 50MP 补丁与缩略图跳转**：
   - 保留 `camera.oemlayer.v2.so` 的 `bti c; ret` 8 字节补丁，同时确保一加相机左下角缩略图可直跳 Google 相册；并配置 `ro.vendor.camera.res.fmq.size=8388608` 与 `persist.vendor.camera.privapp.list=com.oplus.camera`。

---

## 4. 双卡切上网卡状态栏误报 `!` / 隐藏 `5G` 修复（SystemUI Legacy + Kairos，v5）

### 现象
- 双卡（DSDS）切换移动数据卡后，虽然网络已连通且能正常上网，状态栏信号格却持续显示无网络感叹号 `!` 且不显示 `5G` 图标。

### 根因与修复
- 高通 DSDS 基带通过 `TelephonyCallback.onActiveDataSubscriptionIdChanged()` 上报的 `activeSubId` 可能滞后/停留在非默认上网卡（其移动数据为关闭/未连接状态），而真正的 `defaultDataSubId` 已启用且处于 `DataConnectionState.Connected`。
- 在 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh) `[3.14/5]` 同时修补 SystemUI **Legacy**（`MobileConnectionsRepositoryImpl.kt`）与 **Kairos**（`MobileConnectionsRepositoryKairosImpl.kt`）两条数据管线：当 `activeSubId != defaultDataSubId` 且 `activeSubId` 未启用/未连接、同时 `defaultDataSubId` 已启用且已连接时，自动回退至 `defaultDataSubId`。

---

## 5. v6 硬件打磨实录：严守 15T 原厂参数，绝不盲抄 OnePlus 15（`infiniti`）

参考 PixelOS 官方 `infiniti`（OnePlus 15）与上游 `sm8850-common` 的调优思路时，**严格遵守“方法论可借鉴、硬件参数 100% 取自 15T 原厂”的铁律**（OnePlus 15 屏幕面板、816 马达、温控策略均与 15T 不同）：

| 优化项 | 15T 核验依据 | v6 落地改动（已归档至 [patches/v6/](./patches/v6/) 与 `[3.16/5]`） |
|---|---|---|
| **1210 nits 阳光屏 + 温控保护** | 核验 15T 原厂 `display_brightness_config_P_7.xml`（屏厂标定直达 `4674 = 1798 nits`）及内核 `oplus_display_bl.c` / `oplus_display_pwm.c`（无 4094 截断、无 demura/PWM 越界） | 内核 DTSI（`AA616` / `AC285`）解锁 `bl-max-level` `4094 → 4333`（`1210.25 nits`）；按 15T 实测亮度表重缩放 `displayconfig.xml` 与自动亮度曲线，新增 `<thermalThrottling>` 防烧屏限亮（`moderate → 799 nits`、`severe → 572 nits`） |
| **Ultra HDR 真高光** | 实机 `dumpsys display` 发现 `mSdrToHdrRatioSpline=null`，导致一加相机拍的 Ultra HDR 照片在相册被压成普通 SDR | 在 `displayconfig.xml` 补齐 `<sdrHdrRatioMap>`（`2 nits → 8.0×` 至 `500 nits → 1.5×`、`800 nits → 1.0×`），实机验证 `mSdrToHdrRatioSpline` 激活 |
| **`0809` 线性马达振感重做** | LineageOS 默认通用正弦波在 15T 的 `0809` 马达上存在 `CLICK` / `TICK` / `DOUBLE_CLICK` 串味 | 直接从 15T 原厂 `odm/etc/vibrator/809/def/` 77 组真实波形生成全新 `standard_effect.h` & `primitive_effect.h`，实测 `CLICK 15ms` / `THUD 16ms` / `LIGHT_TICK 11ms` / `LOW_TICK 8ms` 全部正常 |
| **`boostCeiling` 温控调频** | 默认温控在 35–40°C 即把超大核锁死至 1632 MHz，日常轻载发粘 | 基于 15T 原厂 `sys_thermal_control_config.xml` 重做 `thermal-engine.conf`：35°C 超大核 `2438 → 2880 MHz`，37–40°C `1632 → 2112 MHz`，49–53°C 高温保护原样保留 |
| **GPS XTRA 走 QCC 通道** | 排查国内地图定位时发现高通 `xtra-daemon` 反复报 QCC-V 注册失败（注：高德定位正常，百度偏属网络辅助定位与缓存问题，与海外 ROM 本身无关） | 在 `system_ext.prop` 内置 `persist.vendor.sys.location.xtra.native_download=false`（参考 `LineageOS/sm8850-common@8df7efa2`），彻底消除报错并加快冷启动定位 |
| **AOD 壁纸 + 蓝牙 SELinux** | `user` 版蓝牙日志偶见 `vendor_ramdump_vendor_data_file` 权限缺失 | 开启 `config_dozeSupportsAodWallpaper`（不强开用户 AOD 开关），补齐 `hal_bluetooth_default.te` 规则，全系统 0 AVC 拒绝 |

---

## 6. 无线 ADB 原生 `UpdateEngine` 无缝 OTA 与 NFC 升级失灵破案

### 6.1 免插线、免进 Recovery 的无线无缝 A/B OTA 流程（v5 & v6 实机验证）
正式 `user` 版 ROM 不包含 `update_engine_client` 命令行，但系统原生 `android.os.UpdateEngine` Binder 服务始终可用：
1. 无线推送 OTA zip 至 `/data/ota_package/`，修正 `ota_package_file` SELinux 标签并校验 SHA-256；
2. 通过 `app_process64` 调用 `android.os.UpdateEngine.applyPayload()` 将全套分区安全写入当前**非活跃 A/B 槽位**（如从 `_a` 写进 `_b`），等待校验返回 `COMPLETE (errorCode=0)`；
3. 重启前原地运行 `ksud boot-patch --ota --flash --kmi android16-6.12`，自动修补新槽位 `init_boot` 无缝保留 Root；
4. 清理 `/data/ota_package/` 临时包后直接重启——一次进入新版本，全部应用数据、开关设置与 Root 100% 完好，旧槽位天然兜底。

### 6.2 `nfc_uid_clone` 模块在系统升级后失效破案
- **现象**：`/vendor/etc/libnfc-nxp.conf` 确实已 bind mount 并包含目标 UID（TLV `33, 04, <4-byte UID>`），SELinux 无拒绝，但刷卡模拟无效。
- **根因**：NXP NFC HAL 在 `/data/vendor/nfc/libnfc-nxpConfigState.bin` 缓存了配置状态；未启用强制重下发开关时，驱动认为配置未变更而跳过向 NFC 芯片发送自定义 Listen TLV。
- **解法**：在模块的 `libnfc-nxp.conf` 中设置 `NXP_SET_CONFIG_ALWAYS=0x01`，并在 `post-fs-data.sh` 中启动时清理 `libnfc-nxpConfigState.bin`，重启后 NCI 总线日志确认自定义 UID TLV 下发返回 `STATUS_OK`。
