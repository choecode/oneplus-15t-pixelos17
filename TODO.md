# OnePlus 15T (`fairlady` / `PLZ110`) PixelOS 17 实操待办清单

> 配合文档：[README.md](./README.md) ｜ 构建报告：[BUILD_REPORT_v1.md](./BUILD_REPORT_v1.md) ｜ 最后更新：2026-12-23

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
- [ ] **配置 Charles / HTTPS 抓包环境（方案 C：KernelSU + Conscrypt 证书映射）**：
  - [ ] **集成 KernelSU / KernelSU-Next**：在第二版编译 6.12 内核时直接集成 KernelSU（或通过官方 GKI 方式修补 `boot.img` / `init_boot.img`），安装管理器并确认对非授权 App 默认隐身；
  - [ ] **第一时间备份救命底层分区**：获得 Root 后立刻用 `dd` 备份 `/dev/block/by-name/persist`、`modemst1`、`modemst2` 拉回 Mac 永久妥善保存（存有指纹校准与 IMEI，后续任何底层折腾的前提）；
  - [ ] **安装 Android 14–17 Conscrypt 证书模块**：安装兼容 Android 14+ APEX 的 `TrustUserCerts` / `ConscryptTrustUserCerts` 模块，将手动安装的 Charles 用户证书自动挂载映射进 `/apex/com.android.conscrypt/cacerts`；
  - [ ] **实测 Charles 抓包**：手机安装 Charles 证书并挂代理，验证普通 HTTPS App 抓包正常；
  - [ ] **进阶过 SSL Pinning（按需）**：针对带证书锁定的商业/大厂 App，加装 LSPosed（Zygisk Next / ReZygisk）+ `TrustMeAlready` / `JustTrustMe` 或 Frida，也可利用 6.12 内核尝试 `eCapture`（eBPF 免证书抓包）。
- [ ] **第二版精准吸纳调优与 Gerrit 补丁（参考官方 `infiniti` 配方 & LineageOS Gerrit，按周二实测按需合入）**：
  - [ ] **直接吸纳（安全通用）**：
    - AOD 息屏壁纸（参考 `infiniti@3a97e4a`，新增 `overlay-custom/frameworks/base/core/res/res/values/config.xml` 开启 `config_dozeSupportsAodWallpaper`）；
    - HDR 相对 SDR 亮度余量（参考 `infiniti@0897bdc`）与自动亮度防抖 800/1200ms（参考 `infiniti@37145de`，对照 15T 自身 `displayconfig.xml` 适配）；
    - 状态栏右侧 4dp padding（周二肉眼确认右上角是否贴边，需要则改 `OPlusSystemUIResTarget/res/values/dimens.xml` 中 `status_bar_padding_end` 为 `4dp`）。
  - [ ] **抄方法不抄表（15T 专属校准）**：
    - 线性马达原厂震感重做（参考 `infiniti@7d1e585` 的 `generate_effects.py`：若实测 HA-01 发现 CLICK/TICK/DOUBLE_CLICK 串味，用 15T 自己的原厂 `odm/etc/vibrator` 重新生成 15T 波形表，**严禁直接抄 15 的 816 马达表**）；
    - 阳光激发高亮 / `fusionlight` 滞回（`infiniti@5603b98` / `eda2384` **严禁直接照抄**，强依赖面板最大背光 dts 与 `hardware/oplus` 配套改动，后续仅在核实 15T 面板上限后按需适配）。
  - [ ] **LineageOS Gerrit 未合并修复评估（已合并修复均已内置于第一版）**：
    - `#504300`（`kernel-sm8850-modules`）：`drm/msm: oplus: drive standard adfr from qsync`（高刷 ADFR 切频相关）；
    - `#507346`（`kernel-sm8850-modules`）：`oplus: tp: hbp: Emulate double tap when single tap is also enabled`（DT2W 与单击共存）；
    - `#509163` + `#509164`（`kernel-sm8850-modules`）：WLAN MAC 传播/反转修复；
    - `#515645`（`fairlady`）：`Keep UHR sensor metadata in oemlayer camera HAL`（高像素相机元数据）。
  - [ ] **拍照方案**：先用内置 `Aperture`（已配 15T `1.0x / 3.5x / 7.0x` 焦段）+ GCam + 15T `.xml`；一加原厂相机（`vendor/oplus/camera`）需针对 15T 单独从 `PLZ110` 官包提取并补 `hardware/oplus` 框架桩（`c6d92a0`），留作独立进阶项。
- [ ] **打上专属 `Choe` ROM 个人标识（第二版集成）**：
  - [ ] **像素风开机动画**：将已生成好的 [bootanimation.zip](./branding/bootanimation.zip) 与 [Android.bp](./branding/Android.bp)（`overrides: ["bootanimation_pixelos"]`，`1216×2640` 纯黑居中炫彩霓虹像素风 **`Choe Design`** + 16-bit 立体像素投影）放进设备树并加入 `PRODUCT_PACKAGES += bootanimation_choe`；
  - [ ] **关于本机 `Choe` 署名**：编译时导出 `BUILD_USERNAME=choe` / `BUILD_HOSTNAME=choe`，并在 `vendor/custom/config/version.mk` / Settings 关于手机页面加入 `Choe` / `Choe Design` 版本与维护者标识（不改动 `BuildFingerprint` 和 `PLZ110` 机型名）。
- [ ] **配置 PixelOS 17 内置 Play Integrity Spoofing（防双重冲突）**：
  - [ ] 进入 **设置 → 系统 → Spoofing**：测试内置 **PIF**（在线拉取最新 Pixel 指纹并清 Play 商店缓存）、**Pixel Props**（Google Photos / 按 App 伪装）及 **Attestation**（按需手动导入未吊销的 `keybox.xml`）；
  - [ ] **严禁双重伪装冲突**：启用 ROM 内置 Spoofing 时，切勿在 KernelSU 中同时安装/启用外置 `PlayIntegrityFork` 或 `TrickyStore` 模块（二选一，避免两套 Hook 打架全红）。
- [ ] **编译签名 `user + release-keys` 正式日用包（主力 + 开发兼得路线）**：
  - [ ] **切 `--user` 前先清理云端磁盘（无需扩 500GB 盘）**：清理 `out/target/product/fairlady/PixelOS_*.zip` 与 `obj/PACKAGING/target_files_intermediates/`（可腾 ~15–20 GB，保留 `.ccache` 和 `out/soong`）；如需更多空间，可将 32G `/swapfile` 缩至 8G（再腾 24 GB，128G 物理内存绰绰有余）；
  - [ ] **生成私钥并编 `--user` 终版**：按 PixelOS 官方 [Signing Builds](https://blog.pixelos.net/docs/maintainers/guide/signing-build) 指南生成 `vendor/lineage-priv/keys` 私钥（妥善本地备份、不上传公开仓库），编译 `--user` 正式版刷入（`user + release-keys` 过常规银行/支付风控 + Passkey，同时通过 KernelSU 的 `adb shell su` 保留完整开发调试与抓包权限）；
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
