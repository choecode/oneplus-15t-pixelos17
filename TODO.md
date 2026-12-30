# OnePlus 15T (`fairlady` / `PLZ110`) PixelOS 17 实操待办清单

> 配合文档：[README.md](./README.md) ｜ 构建报告：[BUILD_REPORT_v1.md](./BUILD_REPORT_v1.md) ｜ 最后更新：2026-12-30

---

## 🚨 刷机红线速查（动手前必看）
- **红线 1（最致命）**：刷任何分区前必须先测 `adb reboot bootloader` 能否稳停！如果 1 秒秒退（未走官方深度测试写 `oplusreserve1` 签名），**严禁在旧 `super` 未清时执行 `fastboot reboot bootloader`**，必须走官方深度测试（路线 A）或纯 `fastbootd` 一步全刷（路线 B），详见 [README.md](./README.md) 第 6 节。
- **红线 2**：严禁混用 OnePlus 15（`infiniti` / `PLK110`）任何文件；严禁 `erase persist` / `modemst1` / `modemst2` / `ocdt`。
- **红线 3**：严禁刷魔改/降级 `abl.img`；刷入类原生期间及之后严禁回锁 BL（`flashing lock`）。
- **红线 4**：插线按 `音量加+减` 会掉进高通 9008 黑屏；**退出 9008 必须拔线长按「电源键 + 音量加」10–15 秒直到震动**。

---

## 阶段一：编译与刷前准备（已完成）
- [x] **准备 Mac 刷机工具**：本机 `/opt/homebrew/bin/adb` 与 `fastboot` 均为最新 `37.0.1`，支持 `fastboot wipe-super`。
- [x] **确认首版编译产出**：已完成编译并拉回 `./out_fairlady/`（`PixelOS_fairlady-17.2-20261220-1556.zip`、7 个分区 `.img`、41 个 `PLZ110_17.0.1.200` 固件，49/49 SHA256 `OK`），编译机已自动关机（见 [BUILD_REPORT_v1.md](./BUILD_REPORT_v1.md)）。
- [x] **核对产物与静态体检**：已完成 Mac 刷前静态体检（`pre-device=OP64DDL1`、`vbmeta flags=3`、`Linux 6.12.81` 内核头完整、49/49 文件 SHA256 `OK`）。
- [ ] **设好 GCP 预算告警**：在 GCP 控制台 **结算 → 预算和提醒** 设置 \$20 / \$50 / \$90 邮件提醒。

---

## 阶段二：救砖恢复、解锁核验 & 首版刷机（已完成 ✅）
> **2026-12-22 里程碑**：已通过 **路线 B（Mac 本地拆包 `payload.bin` 10/10 SHA256 校验 + 单次 `fastbootd` 一步刷齐 40 个 `17.0.1.200` 固件 + 7 个动态分区 + 9 个引导/AVB/Recovery 分区 + 清空 `userdata`/`metadata` + 直接 `fastboot reboot`）**，全程零次碰 `reboot bootloader`，**一次成功点亮 PixelOS 17 QPR2！**

- [x] **9008 / 官方售后救回手机**：已恢复纯净 `PLZ110_16.0.10.500(CN01)` 且保留 `flash_locked=0` / `unlocked: yes`。
- [x] **按路线 B 完成首版 Clean Flash（`userdebug`）**：56 个分区全 `OKAY` 写入，零报错。
- [x] **首次开机点亮**：成功进入 PixelOS 17 开机设置向导。
- [x] **顺手补升 `modem` 至 Android 17**：已通过 `adb reboot recovery` 进自编 PixelOS 17 Recovery 完成 `adb sideload PixelOS_fairlady-17.2-20261220-1556.zip`（`Step 1/2` + `Step 2/2` 全过），全 57 分区含 `modem` 已 100% 齐平 `17.0.1.200` 且验收 Recovery 正常。

---

## 阶段三：P0 硬件验收 & 高刷闪屏专项测试
- [ ] **系统底线检查**：`adb shell getenforce`（确认 `Enforcing`）、`adb logcat -b crash -d`（确认无核心服务循环崩溃）。
- [ ] **通信与定位**：插双卡验证 IMEI / 基带版本、VoLTE 实际通话、5G 切换、Wi-Fi、蓝牙、室外 GPS。
- [ ] **交互与多媒体**：屏下指纹图标对齐与灭屏/AOD 解锁、暗光解锁是否白闪、双击亮屏（DT2W）及防误触、主摄/长焦/前摄拍照录像（15T 无超广角）、线性马达震感、双扬声器、原厂快充握手、Widevine L1 状态。
- [ ] **验收首版 3 个 QPR2 运行时补丁**：`adb shell ps -ef | grep horae` 确认温控进程存活未崩溃（protobuf SONAME 补丁），实测抬手亮屏（`OplusDoze/PickupSensor` 补丁）与无线投屏（`libwfdservice` V6 补丁）。
- [ ] **高刷闪屏专项（Issue #1310）**：
  - 开发者选项开“显示刷新率” + 深色模式 + 10%–25% 低亮度；
  - 依次对比 **120↔60Hz**、**144/165↔60Hz** 切频瞬间以及 **`min=max` 锁定** 的暗灰画面表现；
  - 抓取 `dmesg`（`pwm|drm|panel|dsi|oplus`）和 `dumpsys SurfaceFlinger` 留档。
- [ ] **A/B 对比修复（若复现闪屏）**：启动编译机 → 用 `--revert-flicker-commits` 回退 2026-11-15 那两个色彩模式提交 → 增量编译第二版 → **脏刷**（只 `adb sideload` 不清数据）复测对比。

---

## 阶段四：抓包环境（方案 C）、进阶优化与转正日用
- [ ] **24 小时稳定性观察**：确认无随机重启、无异常发热、夜间 6–8 小时待机掉电合理（目标 ≤ 1%–1.5%/h）。
- [x] **配置 Charles / HTTPS 抓包环境（方案 C：KernelSU + Conscrypt 证书映射）**：
  - [x] **集成 KernelSU / KernelSU-Next**：已通过官方 GKI LKM 修补 `init_boot.img` 安装 KernelSU `v3.3.2` + `meta-overlayfs` + ReZygisk + Vector；
  - [x] **第一时间备份救命底层分区**：已使用 `dd` 完整备份 `persist`、`modemst1`、`modemst2`、`fsg`、`ocdt` 等分区并加密归档本地备份包；
  - [x] **安装 Android 14–17 Conscrypt 证书模块**：已将 Charles 证书移出用户目录、通过 `trustusercerts` 纯系统根证书挂载注入 Conscrypt，零“网络可能受到监控”警告；
  - [x] **实测 Charles 抓包**：已完成抓包验证。
- [x] **第二版精准吸纳调优与 Gerrit 补丁（参考官方 `infiniti` 配方 & LineageOS Gerrit）**：
  - [x] **直接吸纳（安全通用，v2 已内置）**：
    - AOD 息屏壁纸（参考 `infiniti@3a97e4a`）；
    - 自动亮度平滑曲线与防抖 800/1200ms（参考 `infiniti@37145de`）；
  - [ ] **抄方法不抄表（15T 专属校准，按需）**：
    - 线性马达原厂震感重做（参考 `infiniti@7d1e585` 的 `generate_effects.py`：若实测 HA-01 发现 CLICK/TICK/DOUBLE_CLICK 串味，用 15T 自己的原厂 `odm/etc/vibrator` 重新生成 15T 波形表，**严禁直接抄 15 的 816 马达表**）；
    - 阳光激发高亮 / `fusionlight` 滞回（`infiniti@5603b98` / `eda2384` **严禁直接照抄**，强依赖面板最大背光 dts 与 `hardware/oplus` 配套改动，后续仅在核实 15T 面板上限后按需适配）。
  - [ ] **LineageOS Gerrit 未合并修复评估**：
    - `#504300`（`kernel-sm8850-modules`）：`drm/msm: oplus: drive standard adfr from qsync`（高刷 ADFR 切频相关，风险偏高暂不合入）；
    - `#507346`（`kernel-sm8850-modules`）：`oplus: tp: hbp: Emulate double tap when single tap is also enabled`（DT2W 与单击共存，按需）；
    - `#509163` + `#509164`（`kernel-sm8850-modules`）：WLAN MAC 传播/反转修复（低优先级）；
    - [x] `#515645`（`fairlady`）：`Keep UHR sensor metadata in oemlayer camera HAL`（50MP 高像素元数据，已合入 v3 `[3.9/5]`）。
  - [ ] **拍照方案**：先用内置 `Aperture`（已配 15T `1.0x / 3.5x / 7.0x` 焦段）+ GCam + 15T `.xml`；一加原厂相机（`vendor/oplus/camera`）需针对 15T 单独从 `PLZ110` 官包提取并补 `hardware/oplus` 框架桩（`c6d92a0`），留作独立进阶项。
- [x] **打上专属 `Choe` ROM 个人标识（v2 已集成，v3 升级为 60fps 全屏 `SINGULARITY + Google`）**：
  - [x] **定制开机动画**：v2 已集成 `bootanimation_choe`；v3 升级内置 `760×1650` 60fps 全屏 `SINGULARITY + Google` 动画；
  - [x] **关于本机 `Choe` 署名**：已集成 `Choe` 版本署名，不改动 `BuildFingerprint` 和 `PLZ110` 机型名。
- [x] **配置 PixelOS 17 内置 Play Integrity Spoofing（已实测三绿全过 ✅）**：
  - [x] 已通过 **设置 → 系统 → Spoofing** 配置 `keybox.xml`，在 Google Play 开发者选项「检查完整性」实测 **`MEETS_BASIC_INTEGRITY` + `MEETS_DEVICE_INTEGRITY` + `MEETS_STRONG_INTEGRITY` 三绿全过**（保留原生 `OnePlus/PLZ110/OP64DDL1:17/...:user/release-keys` 指纹）；
  - [x] **严禁双重伪装冲突**：不安装外置 `PlayIntegrityFork` / `TrickyStore`。
- [x] **编译签名 `user + release-keys` 正式日用包（v2 已完成 ✅）**：
  - [x] 已生成独立签名私钥 `vendor/lineage-priv/keys`（本地已加密备份），完成 `--user + release-keys` 正式日用包编译与刷入；
  - [ ] **底层伪回锁备忘（最后备选，非必要勿碰）**：仅当常规方案无法满足极严苛硬件 Key Attestation 场景、且已完成 `persist` 备份并核实 `PLZ110` 存在不触发 ARB 的可用漏洞 `abl` 时，再评估 `gbl_root_canoe`（Mode 2）；**严禁混用 OnePlus 15 (`PLK110`) 的任何 `abl`/`efisp` 文件**。
- [ ] **彻底删机归零账单**：确认短期不再编译后，执行 `./scripts/vm_ctl.sh delete` 删除 GCP 虚拟机与 500GB 磁盘，并确认 `gcloud compute disks list` 无残留磁盘（后续月费 $0）。

---

## 阶段五：第三版（v3）固件待办清单
> 基于 v2（`PixelOS_fairlady-17.2-Choe-20261222-1233.zip`）实机日用排查新增，编译 v3 时按项合入；继续使用原独立私钥编 `--user` 签名包，通过 `adb reboot recovery` → `adb sideload` 保留数据平滑升级（严禁触碰传统 `fastboot`）。

### 1. 【P0】修复 PixelOS 17 QPR2 无线投屏（Miracast / WFD）懒加载 P2P 死锁 Bug
- **现象（2026-12-23 实机复现）**：重启手机后，即使「启用无线显示」已打开，直接进入 **设置 → 已连接的设备 → 连接偏好设置 → 投射** 也搜不到支持 Miracast 的电视（如华为智慧屏 S 系列）；必须停留在「投射」页内取消勾选再重新勾选一次「启用无线显示」才会立刻扫出设备。
- **根因定位（`logcat` + `PixelOS-AOSP/android_frameworks_base@seventeen-qpr2` 实锤）**：
  - 实机报错：`E WifiDisplayController: Failed to enable WFD, Invalid mWifiP2pManager`；
  - 源码位置：`frameworks/base/services/core/java/com/android/server/display/WifiDisplayController.java`；
  - **死锁链**：开机阶段未打开投射页（`mScanRequested == false`）时，`retrieveWifiP2pManagerAndChannel()` 在开头因 `!mScanRequested` 直接 `return`，导致连轻量的 `mWifiP2pManager` 句柄都未获取；上层 `updateWfdEnableState()` 判空直接报错退出，跳过设置 `mWfdInfoSetOnChannelReady = true`；后续打开投射页时 `updateScanState()` 要求 `mWfdEnabled || mWfdInfoSetOnChannelReady`，两者均为 `false`，永远不启动扫描。
  - **二次进入隐患**：`requestStopScan()` 在退出投射页销毁 `mWifiP2pChannel` 后未重置 `mWfdEnabled` / `mWfdInfoSetOnChannelReady`，下次重进投射页重建通道时不会重新下发 `setWfdInfo(enabled=true)`。
- **待合入修复项（已合入 `scripts/adapt_fairlady_pixelos17.sh` 的 `[3.8/5]` 幂等补丁，编译 v3 时自动生效）**：
  - [x] **修复 1（解除开机死锁）**：在 `WifiDisplayController.java` 的 `retrieveWifiP2pManagerAndChannel()` 中，将获取 `mWifiP2pManager` 的代码块移到 `if (!mScanRequested || mWifiP2pChannel != null) return;` **之前**（保留 P2P Channel 懒加载省电逻辑，同时确保开机阶段正常置位 `mWfdInfoSetOnChannelReady = true`）。
  - [x] **修复 2（闭环二次进入）**：在 `requestStopScan()` 调用 `destroyWifiP2pChannel()` 后补入状态复位（`if (mWfdEnabled) { mWfdEnabled = false; mWfdInfoSetOnChannelReady = true; }`）。
  - [x] **属性兜底（可选）**：在 `device/oneplus/sm8850-common/properties/system_ext.prop` 追加 `persist.debug.wfd.enable=1`。
  - [ ] **编前真机握手验收**：在当前 v2 上点击连接「智慧屏S系列」完成实际 Miracast 音画投屏测试，检查 `adb logcat -d | grep -iE "wfd|avc:"` 是否存在 SELinux 拒权或 `libwfdservice` 运行时异常，如有则一并修进 v3。
  - [ ] **v3 刷后回归验证**：重启手机后不切换任何开关，直接进入「投射」页验证是否秒扫出 Miracast 电视，并反复退出/再进入投射页确认第 2 次扫描正常。

### 2. 【P1】合入 LineageOS Gerrit `#515645`（BTI 安全版：恢复第三方相机 50MP 高像素模式）
- **根因**：一加闭源 `odm/lib64/hw/camera.oemlayer.v2.so` 中的 `OStaticMetadataUtil::InitHiResSensorCapabilities` 默认抹掉了 `camera.qcom` 上报的 `ULTRA_HIGH_RESOLUTION_SENSOR` 元数据，导致 GCam / Aperture 等第三方 Camera2 应用无法拍摄 50MP。
- **修复**：已作为 `[3.9/5]` 幂等二进制补丁合入 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh)（针对 SM8850 ARMv8.5-A BTI + PAC 保护页改为写入 8 字节 `bti c; ret`，避免上游直接写 `ret` 触发的 `SIGILL` 崩溃循环），v3 实机验证 4 镜头 + `8192×6144` 零崩溃 ✅。

### 3. 【P1】内置全屏 60fps `SINGULARITY + Google` 开机动画
- 已将 `760×1650` 无裁切全屏 60fps 动画（40 MB）原生编译进 v3 的 `/product/media/bootanimation.zip`，移除 `restore_pixelos_bootanim` KernelSU 模块 ✅。

### 4. 【P0】补齐一加 15T 原厂 `imsvtdaemon`（修复 VoLTE / 视频彩铃 / 切卡挂不断死锁 & 启用 ViLTE）
- **根因**：`LineageOS/android_device_oneplus_sm8850-common` 漏提 `imsvtdaemon` 4 个文件，导致 `com.qti.phone` 在 VoLTE 媒体类型变更（视频彩铃/ViLTE 协商）时于主线程永久阻塞在 `waitForService("vendor.qti.ImsVtService.IImsVtRequest/ImsVtService")`，拖死 `com.android.phone` 挂断流程。
- **修复**：从一加 15T 原厂 `PLZ110_17.0.2.301(CN01)` 提取 4 个文件集成进 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh) `[3.10/5]`（含 `ignore_max_page_size: true`），v3 最终版实机验证 `init` 懒加载 `vendor.imsvtdaemon`（`u:r:vendor_imsvtdaemon:s0`）注册 `ImsVtService` 成功、0 AVC 拒绝、0 崩溃 ✅。
- [ ] 可选：向 LineageOS Gerrit `LineageOS/android_device_oneplus_sm8850-common` 提交 4 行 `proprietary-files-phone.txt` 补丁反哺上游。

<details>
<summary>点击展开：可直接加入 <code>scripts/adapt_fairlady_pixelos17.sh</code> 的 <code>[3.8/5]</code> 幂等补丁代码</summary>

```bash
echo "=== [3.8/5] Fixing PixelOS 17 QPR2 WifiDisplayController lazy-P2P deadlock ==="
WFD_CTRL="$ROOT_DIR/frameworks/base/services/core/java/com/android/server/display/WifiDisplayController.java"
if [ -f "$WFD_CTRL" ]; then
  python3 - "$WFD_CTRL" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()

old_1 = """        // Channel is created lazily - only when a scan is requested (user opens Cast screen).
        // Return early if scan is not requested or channel already exists.
        if (!mScanRequested || mWifiP2pChannel != null) {
            return;
        }

        // Lazily retrieve the P2P manager service if not already available
        if (mWifiP2pManager == null) {
            mWifiP2pManager = (WifiP2pManager)mContext.getSystemService(Context.WIFI_P2P_SERVICE);
            if (mWifiP2pManager == null) {
                Slog.e(TAG, "Failed to retrieve WifiP2pManager service.");
                return;
            }
        }"""

new_1 = """        // Lazily retrieve the P2P manager service before early-return so updateWfdEnableState()
        // can set mWfdInfoSetOnChannelReady=true without initializing the P2P channel at boot.
        if (mWifiP2pManager == null) {
            mWifiP2pManager = (WifiP2pManager)mContext.getSystemService(Context.WIFI_P2P_SERVICE);
            if (mWifiP2pManager == null) {
                Slog.e(TAG, "Failed to retrieve WifiP2pManager service.");
                return;
            }
        }

        // Channel is created lazily - only when a scan is requested (user opens Cast screen).
        // Return early if scan is not requested or channel already exists.
        if (!mScanRequested || mWifiP2pChannel != null) {
            return;
        }"""

old_2 = """                if (mWifiP2pChannel != null
                        && (mNetworkInfo == null || !mNetworkInfo.isConnectedOrConnecting())) {
                    destroyWifiP2pChannel();
                }"""

new_2 = """                if (mWifiP2pChannel != null
                        && (mNetworkInfo == null || !mNetworkInfo.isConnectedOrConnecting())) {
                    destroyWifiP2pChannel();
                    if (mWfdEnabled) {
                        mWfdEnabled = false;
                        mWfdInfoSetOnChannelReady = true;
                    }
                }"""

changed = False
if old_1 in s:
    s = s.replace(old_1, new_1, 1)
    changed = True
elif new_1 not in s:
    raise SystemExit("ERROR: WifiDisplayController patch 1 anchor not found")

if old_2 in s:
    s = s.replace(old_2, new_2, 1)
    changed = True
elif new_2 not in s:
    raise SystemExit("ERROR: WifiDisplayController patch 2 anchor not found")

if changed:
    open(p, "w", encoding="utf-8").write(s)
    print("Patched WifiDisplayController.java successfully.")
else:
    print("WifiDisplayController.java already patched.")
PY
fi
```

</details>

---

## 阶段六：第四版（v4）固件候选待办清单
> 基于 v3 最终版（`PixelOS_fairlady-17.2-Choe-20261225-1014.zip`）实机日用排查持续收集，待后续统一合入 v4 构建。

### 1. 【P0】修复 Android 17 QPR2 `ImageReader` 漏传 `controlledByApp` 导致微信发视频卡死“正在导出”
- **现象（2026-12-29~30 实机复现）**：
  - 微信 8.0.80/8.0.81 发送 1080p 视频（走内置软件 H.265 编码器 `libwxVcodec2.so` 时）必卡在“正在导出”，`/data/data/com.tencent.mm/cache/mux/tempVideoFile_*.h265` 恒为 0 字节，`tempAudioFile_*.aac` 正常（24 KB），微信每 30 秒重试并泄漏卡死线程；走 H.264 硬件编码 `c2.qti.avc.encoder` 的少量短视频正常。
- **根因定位（`logcat` + `/data/anr/trace_13~15` + `PixelOS frameworks/base` + `/system/lib64/libandroid_runtime.so` 反汇编 100% 实锤）**：
  - 微信软编 H.265 链路通过 OpenGL ES 将帧渲染到 `maxImages=1` 的 `ImageReader`（`ImageReader-540x960f1m1` / `ImageReader-135x1440f1m1`）再回读给 `libwxVcodec2.so`。
  - Android 17 QPR2 开启 `com.android.graphics.libgui.flags.wb_media_migration` 后，`frameworks/base/core/jni/android_media_ImageReader.cpp:480` 的新路径写成了 `ctx->setSurface(sp<Surface>::make(gbProducer));`，**漏传第 2 参数 `controlledByApp`**（默认 `false`），与旧路径 `android_view_Surface_createFromIGraphicBufferProducer` 显式传 `true` 行为不一致；反汇编实机 `/system/lib64/libandroid_runtime.so` 在 `0x19f30c` 实锤为 `mov w2, wzr`（传 `0`）。
  - 导致 `BufferQueueProducer::connectCommonLocked()` 中 `mConsumerControlledByApp && producerControlledByApp` 为假：`mDequeueBufferCannotBlock` 和 `mQueueBufferCanDrop` 全部退化为 `false`，`maxImages=1` 槽位从 3 个缩水为 2 个，微信 `VideoWriter` 在 `GLES20.glClear -> eglSubDriverAndroid -> BufferQueueProducer::waitForBufferRelease` 永久死锁。
- **v3 实机热修与 v4 原生合入清单**：
  - [x] **v3 临时热修（已实机验证根治 ✅）**：通过可逆 KernelSU Overlay 模块 `fix_imagereader_cba` 将 `/system/lib64/libandroid_runtime.so` 偏移 `0x19f30c`（全库唯一调用点 `ImageReader_init`）的 4 字节指令由 `mov w2, wzr`（`e2 03 1f 2a`）改为 `mov w2, #0x1`（`22 00 80 52`），设 `u:object_r:system_lib_file:s0` 重启后，微信视频导出秒过。
  - [x] **v4 源码补丁已集成**：已作为 `[3.11/5]` 幂等补丁合入 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh)（将 `sp<Surface>::make(gbProducer)` 修正为 `sp<Surface>::make(gbProducer, controlledByApp)`）。
  - [ ] **刷入 v4 后清理**：升级 v4 后在 KernelSU 管理器卸载 `fix_imagereader_cba` 临时模块，并复测微信发 1080p 视频正常。
  - [ ] **可选反哺上游**：向 PixelOS / LineageOS（`frameworks/base` `seventeen-qpr2` / `lineage-24.2`）提交该 1 行上游 Bug 修复。

### 2. 【P2】修复双卡切换上网卡后状态栏误报 `!` 感叹号且隐藏 `5G` 图标（`PhoneSwitcher` / `StackedMobileIcon`）
- **现象（2026-12-26 实机复现）**：
  - 双卡场景下手动将默认上网卡从卡 1（中国电信）切换至卡 2（中国移动 5G）并关闭卡 1 移动数据后，卡 2 实际已正常连通 5G 且 `NetworkMonitor` 检测为 `VALIDATED`（外网/国内均正常），但状态栏双卡叠层信号图标右下角持续显示 `!` 感叹号，且不显示 `5G` 标识。
  - 临时规避：手动开关一次移动数据（或飞行模式 2 秒）即可触发恢复。
- **根因定位（`dumpsys activity service com.android.systemui` + `dumpsys telephony.registry` + `PhoneSwitcher` 实锤）**：
  - **底层漏发回调**：切换默认上网卡后 `multi_sim_data_call=2`、`mobile_data2=1`、`mobile_data1=0`、`mobile_data=0`，但 `PhoneSwitcher` 未及时触发 `notifyPreferredDataSubIdChanged(2)`（直到后续重新开关数据才补发 `onDdsSwitchResponse: DDS switch success on phoneId = 1` → `notifyPreferredDataSubIdChanged to 2`）。
  - **上层状态不同步**：SystemUI `MobileSummaryLog` 中 `Repo.defaultSubId` 已更新为 `2`，但 `Repo.activeSubId` 仍卡在旧值 `1`；Android 17 原生双卡叠层图标 `StackedMobileIcon` 据此将已关数据的卡 1 当作主卡，给整个信号图标置位 `primary.showExclamation=true` / `secondary.showExclamation=true` 并隐藏 `5G` 图标。
- **v4 拟定排查与修复方向**：
  - [ ] **复现抓日志**：下次复现切卡时同步抓取 `adb logcat -b radio -b main` 中 `PhoneSwitcher` / `QtiPhoneSwitcher` 评估路径，定位手动切 `defaultDataSubId` 时漏发 DDS 回调的具体分支。
  - [ ] **Telephony 层修复**：核查 `frameworks/opt/telephony` 中 `PhoneSwitcher.onEvaluate()`（并比对 LineageOS Gerrit 高通 `PhoneSwitcher` / `QtiPhoneSwitcher` DDS 切换补丁），确保用户切换默认数据卡后必然下发并广播 `notifyPreferredDataSubIdChanged`。
  - [ ] **SystemUI 层兜底**：在 `packages/SystemUI` 的 `MobileConnectionsRepositoryImpl` / `StackedMobileIconViewModel` 中增加校验兜底——当 `activeSubId` 对应 SIM 已关闭移动数据、而 `defaultDataSubId` 处于 `CONNECTED` + `VALIDATED` 时，自动以 `defaultDataSubId` 为主卡渲染，避免误报 `!` 感叹号。
