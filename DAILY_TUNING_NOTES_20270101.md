# PixelOS 17 QPR2 v7 相机全链路、NFC SN220 与日用排障踩坑实录（2027-01-01）

> 本文档完整沉淀 2026-12-31 晚 ~ 2027-01-01 在 OnePlus 15T（`fairlady` / `PLZ110`）从 **v6 → v7** 迭代及日常深度使用过程中遇到的 **7 场典型硬核排障与避坑实录**：
> 1. **相机 HAL `OplusHMonitor` 看门狗误杀导致 `SIGABRT` 与原生 `Aperture` 60ms 秒退**；
> 2. **一加相机自拍人像 `SIGSEGV`（`libAncSegmentSdk.so`）与 Android 17 Treble SELinux / NPU FastRPC 避坑（含满血画质验货）**；
> 3. **一加相机拍完点左下角缩略图跳相册耗时 8s → 2s 破案**；
> 4. **NXP SN220 固定 NFC UID 退回随机 `08:xx` 终极破案 & KernelSU 模块挂载三连坑**；
> 5. **Google Play 商店应用介绍视频报「无法播放视频」（`Finsky Got errorCode 152`）破案**；
> 6. **有线 CarLife 拔线后驻留后台自动清理思路**；
> 7. **GCP 全局 vCPU 配额冲突与高速发版流水线避坑**。

---

## 目录

1. [相机 HAL `OplusHMonitor` 看门狗误杀导致 `SIGABRT` 与 `Aperture` 60ms 秒退](#1-相机-hal-oplushmonitor-看门狗误杀导致-sigabrt-与-aperture-60ms-秒退)
2. [一加相机自拍人像 `SIGSEGV`、NPU FastRPC 与 Android 17 Treble SELinux 踩坑（含画质核验）](#2-一加相机自拍人像-sigsegvnpu-fastrpc-与-android-17-treble-selinux-踩坑含画质核验)
3. [一加相机拍完点左下角缩略图跳相册耗时 8s → 2s 破案](#3-一加相机拍完点左下角缩略图跳相册耗时-8s--2s-破案)
4. [NXP SN220 固定 NFC UID 退回随机 `08:xx` 终极破案 & 模块挂载三连坑](#4-nxp-sn220-固定-nfc-uid-退回随机-08xx-终极破案--模块挂载三连坑)
5. [Google Play 应用介绍视频提示「无法播放视频」（`errorCode 152`）破案](#5-google-play-应用介绍视频提示无法播放视频errorcode-152破案)
6. [有线 CarLife 拔线后后台自动回收策略](#6-有线-carlife-拔线后后台自动回收策略)
7. [GCP 全局 32 vCPU 配额冲突与高速发版流水线经验](#7-gcp-全局-32-vcpu-配额冲突与高速发版流水线经验)

---

## 1. 相机 HAL `OplusHMonitor` 看门狗误杀导致 `SIGABRT` 与 `Aperture` 60ms 秒退

### 现象
- 日用偶发自带相机 `org.lineageos.aperture` 打开 60ms 内直接自我退出（`wm_finish_activity: app-request`），手动强制停止两个相机 App 后恢复；
- `tombstone` 与日志显示 `vendor.qti.camera.provider-service_64` 被 Oplus 内部看门狗 **`OplusHMonitor`** 触发 `SIGABRT` 主动自杀，进而导致常驻的 `Aperture` 进程持有失效的相机 Binder 句柄而打开秒退。

### 根因与安全评估
- `/odm/etc/camera/CameraHWConfiguration.config` 第 32 行默认开启：
  ```text
  AllowOplusHealthMoniterAbort = TRUE;
  ```
- Oplus 原厂看门狗在 ColorOS 上用来兜底异常卡死的会话；但在类原生 AOSP 环境下，多相机 App（`Aperture` / `OplusCamera` / 扫码应用）交替切换或短暂超时时极易误触发 `SIGABRT` 拉爆整个 Camera HAL；
- **关闭它会不会导致微信/扫码锁屏后摄像头一直开着漏电？不会**——Android 原生 `cameraserver` + `ActivityManager` 在锁屏、退后台或客户端进程冻结时会强制 `disconnect()` 释放摄像头硬件电源；同时高通 CamX 框架自身也有会话超时与错误恢复机制，不需要 `OplusHMonitor` 暴力 `SIGABRT`。

### v7 源码根治
- 在 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh) `[3.17/5]` 编译期直接将 `vendor/oneplus/fairlady/proprietary/odm/etc/camera/CameraHWConfiguration.config` 第 32 行改为：
  ```text
  AllowOplusHealthMoniterAbort = FALSE;
  ```
- 实机连续多小时及重启验收：零 `OplusHMonitor` HAL `SIGABRT`，零 `Aperture` 秒退。

---

## 2. 一加相机自拍人像 `SIGSEGV`、NPU FastRPC 与 Android 17 Treble SELinux 踩坑（含画质核验）

### 现象
- v5/v6 原生内置一加相机（`com.oplus.camera`）后置主摄拍照正常，但切到**前置自拍连拍 2 张即直接闪退**；
- 崩溃栈落在 `/odm/lib64/libAncSegmentSdk.so` 的 `OcamFaceRectifyV3::segmentInit` 空指针解引用（`SIGSEGV`）；
- 同时发现一加相机运行时 `libalog.so`（`APS_ALOG`）疯狂打印调试日志并抬高 CPU 占用。

### 根因分析（三条链同时命中）
1. **NPU 骨骼库被 SELinux 拦截**：`libAncSegmentSdk.so` 初始化人像分割/畸变矫正时，需要通过高通 QNN/FastRPC 加载 `/odm/lib/rfsa/adsp/libQnnHtpV81Skel.so` 与 `libarc_htp_driver_skel.so`，但这些文件默认标签是 `vendor_file`，Android 17 Treble `coredomain`（`opluscamera_app`）无权读取；
2. **NPU 设备节点 `/dev/fastrpc-nsp1000` 被拦截**：`opluscamera_app` 直接 `open` `/dev/fastrpc-nsp1000`（`vendor_qdsp_device`）被拒，初始化失败返回空句柄，未判空即解引用引发 `SIGSEGV`；
3. **非 MP 零售构建标识导致 `APS_ALOG` 刷屏**：`libalog.so` 检测不到 `ro.build.release_type=true` / `ro.version.confidential=false`，且旧持久属性里残留 `persist.sys.assert.panic=true`，触发调试日志风暴。

### Android 17 Treble 编译期 `neverallow` 避坑（关键！）
合入 v7 源码时，直接抄 Root 热修的 `allow opluscamera_app vendor_file` 会撞穿 Treble `neverallow`，正确解法如下：
1. **用 `same_process_hal_file` 代替放行 `vendor_file`**（`device/oneplus/fairlady/sepolicy/vendor/file_contexts`）：
   ```text
   /odm/lib/rfsa/adsp(/.*)?         u:object_r:same_process_hal_file:s0
   /odm/lib64/aiframe/cdsp(/.*)?    u:object_r:same_process_hal_file:s0
   ```
   并在 `opluscamera_app.te` 补齐 `same_process_hal_file:dir r_dir_perms;` 与 `lnk_file r_file_perms;`。
2. **高通 `sm8850` 专属 `domain.te` 两条 `neverallow` 豁免**：
   - `device/qcom/sepolicy_vndr/sm8850/generic/vendor/common/domain.te`（注意 SM8850 走 `sm8850` 目录而非 `sm8750`）默认禁止 `appdomain` 对 `vendor_qdsp_device:chr_file` 执行 `~{ioctl read}`，且禁止访问 `vendor_xdsp_device:chr_file`；
   - 在这两条 `neverallow` 中豁免 `- opluscamera_app` 后，即可在 `opluscamera_app.te` 合法写入：
     ```te
     allow opluscamera_app vendor_qdsp_device:chr_file r_file_perms;
     allow opluscamera_app vendor_xdsp_device:chr_file r_file_perms;
     ```
3. **`adsprpcd_file:file` 绝不能 `allow`**：`system/sepolicy/private/domain.te:2223`（`full_treble_only`）严格禁止 `coredomain` 直接读取 `vendor_file_type`（包括 `adsprpcd_file`）。实际 `libcdsprpc` 会自动经 `cdsprpcd` 完成加载，因此在 `opluscamera_app.te` 中改为 `dontaudit opluscamera_app adsprpcd_file:file r_file_perms;` 即可 100% 通过 `sepolicy_neverallows` 且无日志噪音。
4. **零售属性写入 `device/oneplus/fairlady/properties/system_ext.prop`**：
   ```properties
   ro.build.release_type=true
   ro.version.confidential=false
   persist.sys.assert.panic=false
   ```

### v7 实机画质与算法管线核验
刷入 v7 并卸载全部临时相机热修模块后，实机拍摄并检查日志与样张 EXIF 证实**一加相机原厂算法链 100% 满血运行、无降级**：
- **高通 NPU 硬件加速生效**：FastRPC `domain 100000`（CDSP/NSP）成功加载并运行 `libQnnHtpV81Skel.so`、`libarc_htp_driver_skel.so`、`libdspqueue_rpc_skel.so`，零权限拒绝、零崩溃；
- **完整 9 级 Oplus APS 后处理链路执行**：样张 EXIF 私有字段记录 `"cA": ["65,67,26,31,87,68,72,16,19"]`，多帧融合/降噪/人像/色彩后处理全部命中；
- **Ultra HDR GainMap 正常写入**：`hdrgm:Version="1.0"`, `Item:Semantic="GainMap"`, `hdrgm:GainMapMax="2.398"`，JPEG 文件体积 4.2–4.8 MB 无画质压缩劣化。
- *说明*：日志里偶见的 `Access denied finding property "vendor.arcsoft.turbo_hdr_*"` 是 ArcSoft 工程师调试覆盖开关（默认本就未定义，读不到即走内置正式参数）；`local.hdr.linear.mask, size: 0` 是 ColorOS 私有 ProXDR 块，标准 Ultra HDR 已完整写入 `hdrgm` GainMap，Google 相册显示偏自然原片（相比 ColorOS 相册默认偏锐/高饱和）。

---

## 3. 一加相机拍完点左下角缩略图跳相册耗时 8s → 2s 破案

### 现象
- 不拍新照直接点一加相机左下角缩略图秒开 Google 相册；但**刚拍完照立刻点左下角缩略图要卡 7–8 秒**才跳转。

### 根因
- `vendor/oplus/fairlady-camera/init.oplus.camera.rc` 里其实已经写了 `restorecon_recursive /data/vendor/camera_process`，但 **`device/oneplus/fairlady/sepolicy/vendor/file_contexts` 里漏掉了 `/data/vendor/camera_process(/.*)?`**！
- 结果 `restorecon_recursive` 反而把 `/data/vendor/camera_process` 及其子目录 `0` 刷成了默认的 `vendor_data_file`；
- 每次拍照落盘后，`CameraUnitContr` 在读写/清理 `job_0_0_*` 任务目录时被 SELinux 拒绝，一直等到约 6–7 秒超时才放行缩略图跳转。

### v7 源码根治
在 `device/oneplus/fairlady/sepolicy/vendor/file_contexts` 补齐 3 条标签（配合 `init.oplus.camera.rc` 开机自动 `restorecon_recursive`）：
```text
/data/vendor/camera_process(/.*)?    u:object_r:vendor_camera_data_file:s0
/data/vendor/camera_rus(/.*)?        u:object_r:vendor_camera_data_file:s0
/data/vendor/cam_alog(/.*)?          u:object_r:vendor_camera_data_file:s0
```
实机验证：拍完即点左下角缩略图耗时直接从 **8 秒降到 2 秒**。

---

## 4. NXP SN220 固定 NFC UID 退回随机 `08:xx` 终极破案 & 模块挂载三连坑

### 现象
- v5 时在 `nfc_uid_clone` 模块把固定 4 字节 UID 写进 `NXP_CORE_CONF` 并设置了 `NXP_SET_CONFIG_ALWAYS=0x01` + 启动删 `libnfc-nxpConfigState.bin`，日志里看到 `SET_CONFIG 33 04 ...` 返回 `STATUS_OK` 以为成功了；
- 实际去刷门禁依然失败，拿第二台手机读卡发现空口发出的仍是随机 UID（`08:xx:xx:xx`）。

### 实锤根因（抓 NCI `CORE_GET_CONFIG(0x33)` 真相大白）
- 在 NXP SN220 芯片上，`LA_NFCID1 (0x33)` 属于**易失寄存器**；
- `NXP_CORE_CONF` 虽然成功写入了目标 UID（回读确认 `40030800013304...`），但因为设了 `NXP_SET_CONFIG_ALWAYS=0x01` 且删了 `libnfc-nxpConfigState.bin`，`NxpHal` 在 **9ms 后** 触发了 RF/Core 配置重应用并下发 **`20 00 01 00` (`CORE_RESET_CMD`)**，瞬间把刚写进去的 `0x33` 清零回 `33 04 08 00 00 00`（芯片随即生成随机 `08:xx:xx:xx`）！

### 永久生效的正确配置 + 4 个工程避坑
1. **改写到 `NXP_CORE_RF_FIELD`**（它在普通开机路径下于初始复位之后下发）：
   ```ini
   NXP_CORE_RF_FIELD={ 20, 02, 07, 01, 33, 04, <UID_B0>, <UID_B1>, <UID_B2>, <UID_B3> }
   NXP_SET_CONFIG_ALWAYS=0x00
   ```
   并且 `post-fs-data.sh` **绝不要删除 `libnfc-nxpConfigState.bin`**。
2. **OTA 首次开机仍会退回随机 `08:xx` 的源码根因 & `service.sh` 终极自愈**：
   - 翻阅 NXP SNxxx HAL 源码 `phNxpNciHal.cc` 发现：`NXP_CORE_RF_FIELD` 在 **第 2060 行**下发，但 **第 2181–2189 行**还有一条兜底判断：
     ```cpp
     if (isNxpRFConfigModified() || isNxpConfigModified() || fw_dwnld_flag || setConfigAlways) {
       phNxpNciHal_send_ext_cmd(sizeof(cmd_reset_nci), cmd_reset_nci); // 20 00 01 00 CORE_RESET
     }
     ```
   - 每次 **OTA 升级切槽后首次开机**，新版 `vendor` 分区时间戳变更导致 `isNxpRFConfigModified() == true`，于是第 2189 行在首启时发一次 `CORE_RESET` 把刚下发的 `0x33` 清回 `08:xx`（同时将新时间戳记入 `libnfc-nxpConfigState.bin`）；之后只需开关一次 NFC，第二轮初始化就不会再进第 2181 行。
   - **注意**：Android 17 上层 `libnfc-nci`（`android_packages_modules_Nfc`）已移除早期 `NFA_DM_START_UP_CFG`，不能指望写 `libnfc-nci.conf` 覆盖。
   - **终极解法**：在模块内增加 `service.sh`（`late_start` 阶段执行）：等待 `sys.boot_completed=1` 再延后 8 秒（等 HAL 首轮初始化更新完 `libnfc-nxpConfigState.bin`），若 `dumpsys nfc` 为 `mState=on`，则自动无感执行一次 `svc nfc disable && sleep 2 && svc nfc enable`（若用户本就关闭 NFC 则直接退出），彻底免疫任何 OTA 首启或冷启复位。
3. **必须 `skip_mount` + 单文件 `mount -o bind`**：避免 `meta-overlayfs` 整分区覆盖（参考 `DAILY_TUNING_NOTES_20261231.md` 微信视频号双份 `libEGL.so` 惨案）。
4. **坑 A（bind-mount 文件禁直接 `sed -i`）**：`sed -i` 会创建新文件再 `rename` 替换 inode，导致原已 bind-mount 到 `/vendor/etc/libnfc-nxp.conf` 的旧 inode 脱节；修改模块文件后必须 `chmod 0644` + `chcon u:object_r:vendor_configs_file:s0` + `umount` + 重新 `mount -o bind`。
5. **坑 B（双引号内 `cat << EOF` 提前展开变量）**：通过 `adb shell 'su -c "cat << EOF ..."'` 写脚本时，如果没对 `$SRC`/`$DST` 转义，外层双引号会把变量提前展开为空，导致脚本语法变成 `if [ -f ] && [ -f ]; then mount -o bind`，平时热修看不出来，**一重启就全失效**！写完脚本务必 `cat` 回读并跑 `sh -n` 校验。

*实机结果*：v7 OTA 重启验证自动 bind-mount + 手切一次 NFC 恢复固定 UID，随后补齐 `service.sh` 开机自愈脚本并通过 `sh -n` 校验。

---

## 5. Google Play 应用介绍视频提示「无法播放视频」（`errorCode 152`）破案

### 现象
- YouTube App 和浏览器播放一切正常，但点击 Google Play 商店应用详情页里的宣传视频，反复弹出 Toast「无法播放视频」；
- 抓干净的 `main` logcat 捕获精确报错：
  ```text
  E Finsky : [2] Got errorCode 152, while trying to play video with URL 9VEOBmqVzN0
  ```

### 根因（与 ROM / 解码器 / SELinux 完全无关）
1. **Google Play 用的是未登录的匿名 WebView 播 YouTube IFrame**：查 `/data/user/0/com.android.vending/app_webview/Default/Cookies`，里面只有 `https://android.vending` 下的匿名访客 Cookie（`VISITOR_INFO1_LIVE` / `__Secure-YNID`），并未登录 Google 账号；
2. **路由器分流导致出口分裂 + 机房 IP 匿名风控**：
   - OpenClash 原配置把 `play.google.com` / `Google`（含 `jnn-pa.googleapis.com` PoToken/BotGuard 校验）分流到**美国纯净节点**，却把 `RuleSet YouTube` 分流到了**香港机房节点**；
   - 手机在该香港机房 IP 下匿名请求 YouTube 直接返回 `"status":"LOGIN_REQUIRED"`（“请登录以确认你并非机器人”）；
   - YouTube App 因为登录了账号所以不受影响，而 Play 商店的匿名内嵌 WebView 叠加**美/港双 IP 校验不一致 + 匿名反爬拦截**，直接触发 YouTube IFrame **`errorCode 152`**。

### 解决方法
- 将路由器 OpenClash 的 `RULE-SET,YouTube` 统一指向与 `Google / Play` 相同的干净美国流媒体解锁节点（不影响游戏组走香港低延迟），并清理一次「Google Play 商店」缓存（不动 GMS）；
- 实机验证：清理后立刻恢复 `c2.qti.avc.decoder` 720p 硬解与音频播放，`errorCode 152` 彻底消失。

---

## 6. 有线 CarLife 拔线后后台自动回收策略

### 痛点
- 车机仅支持有线 CarLife，拔掉数据线后 CarLife 进程常在后台继续驻留占内存/唤醒。

### 方案
- 部署轻量后台守护脚本 `/data/adb/service.d/carlife_guard.sh`（PID 记录在 `/data/adb/carlife_guard.pid`）：监测 USB 断开连接状态，在拔线稳定超过设定缓冲时间且未重新插回时自动 `am force-stop` 回收 CarLife 后台，插线使用期间零干扰。

---

## 7. GCP 全局 32 vCPU 配额冲突与高速发版流水线经验

### 踩坑 1：开机编译机报 `Quota 'CPUS_ALL_REGIONS' exceeded`
- **原因**：GCP 项目的 `CPUS_ALL_REGIONS` 配额是**全区域共享 32 vCPU**；如果在东京区常驻了一台 `e2-micro`（占 **2 vCPU**），新加坡的 `n2-standard-32`（32 vCPU）就会因 `32 + 2 = 34 > 32` 无法开机。
- **解法**：无需关停东京节点，直接将关机态编译机调整为 **`n2-custom-30-122880`（30 vCPU / 120 GB RAM）**，`30 + 2 = 32` 刚好满配额，编译速度几乎无损且略微省费。

### 踩坑 2：发版上传 Google Drive 严禁走家用宽带上行
- **最佳实践**：每次构建完 4.6 GB ROM 后，**先在 GCP 编译机内直接用机房高速内网执行 `rclone`** 上传 Google Drive（~35–40 MiB/s，约 2 分钟传完），同时传一份到同区临时 GCS（~1.2 GiB/s，约 5 秒）后**立即关停 30 核编译机止费**；
  ```bash
  rclone copyto /home/choe/pixelos/out/target/product/fairlady/<ZIP_NAME> \
    gdrive:OnePlus15T-PixelOS17/<ZIP_NAME> \
    --drive-chunk-size 128M --stats-one-line --stats 15s -v
  ```
- Mac 本地从临时 GCS 多线程拉包校验 SHA-256 后立刻删临时桶，再通过 USB/无线 ADB 推入手机用原生 `UpdateEngine` 无缝刷入闲置槽位 + `ksud boot-patch --ota --flash --kmi android16-6.12` 原地保留 Root。
