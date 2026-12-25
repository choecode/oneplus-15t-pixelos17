# PixelOS 17 QPR2 v3 构建、BTI 50MP 修复与双路由统一排障总结（2026-12-25）

> 本文档记录 2026-12-25 在 OnePlus 15T（`fairlady` / `PLZ110`）上完成的 **PixelOS 17 QPR2 v3 增量保数据升级**、**独家修复 LineageOS 上游 Gerrit `#515645` ARM64 BTI `SIGILL` 崩溃**、**独家补齐一加 15T 原厂 `imsvtdaemon` 根治 VoLTE 视频彩铃/切卡挂不断死锁**、**抖音/TikTok 被 AdGuardHome + AdAway 误杀破案** 以及 **家庭/办公双 OpenWrt 软路由统一同步架构**。

---

## 目录

1. [PixelOS 17 QPR2 v3 更新项与独家修复（Miracast / BTI 50MP / imsvtdaemon）](#1-pixelos-17-qpr2-v3-更新项与独家修复miracast--bti-50mp--imsvtdaemon)
2. [v2 → v3 无损保留微信与全部数据升级实录](#2-v2--v3-无损保留微信与全部数据升级实录)
3. [Play Integrity 三绿全过（STRONG）实测验证与守则](#3-play-integrity-三绿全过strong实测验证与守则)
4. [抖音个人中心无法加载 + TikTok 无网络联合破案](#4-抖音个人中心无法加载--tiktok-无网络联合破案)
5. [家庭/办公双 OpenWrt 软路由配置统一与去广告架构收口](#5-家庭办公双-openwrt-软路由配置统一与去广告架构收口)
6. [Re:X 模块更新与国内来电识别（Pixel Telo）](#6-rex-模块更新与国内来电识别pixel-telo)

---

## 1. PixelOS 17 QPR2 v3 更新项与独家修复（Miracast / BTI 50MP / imsvtdaemon）

### v3 最终版 4 大核心升级（`PixelOS_fairlady-17.2-Choe-20261225-1014.zip`）
1. **彻底修复 Miracast（无线显示 / WFD）懒加载 P2P 死锁**（`scripts/adapt_fairlady_pixelos17.sh` `[3.8/5]`）：
   - 在 `WifiDisplayController.java` 中将 `mWifiP2pManager` 获取提前至 `!mScanRequested` 早退之前，并在 `requestStopScan()` 销毁通道时复位 `mWfdEnabled` / `mWfdInfoSetOnChannelReady`，同时在 `system_ext.prop` 追加 `persist.debug.wfd.enable=1`。
   - **实机验证**：开机日志由原先的 `Failed to enable WFD, Invalid mWifiP2pManager` 变为正常的 `Skip setting WFDinfo in P2P IE, channel not yet created. Will set WFD info once channel is available.`，彻底解除死锁。
2. **解锁第三方 Camera2 相机 50MP 高像素模式（BTI 安全修复版 Gerrit `#515645`）**（`[3.9/5]`）：
   - **上游陷阱实锤**：LineageOS Gerrit `#515645` 原补丁直接将 `odm/lib64/hw/camera.oemlayer.v2.so` 中 `OemLayer::OStaticMetadataUtil::InitHiResSensorCapabilities(camera_info*)` 入口 `+0` 的 `paciasp`（`3f 23 03 d5`）改成了 `ret`（`c0 03 5f d6`）。
   - **实机崩溃**：骁龙 8 Elite Gen 5（SM8850）在 ARMv8.5-A **BTI（Branch Target Identification）+ PAC** 保护页下执行该函数，调用方通过间接跳转（`br x17`）落到非着陆垫指令 `ret` 上，直接触发 `SIGILL (ILL_ILLOPC)`，导致 `vendor.qti.camera.provider-service_64` 每 5 秒崩溃循环。
   - **BTI 安全修复**：将入口前 8 字节改写为：
     ```asm
     +0: d503245f   bti c   ; 合法 ARM64 BTI 间接跳转着陆垫（不签名 LR、不动栈）
     +4: d65f03c0   ret     ; 立即安全返回，保留 camera.qcom 上报的 50MP 元数据
     ```
   - **实机验证**：相机 HAL 稳跑零崩溃，`dumpsys media.camera` 识别全部 4 颗镜头并完整暴露 `8192 × 6144`（50MP）`pixelArraySizeMaximumResolution` / `availableStreamConfigurationsMaximumResolution` 元数据。
3. **原生内置 60fps 全屏 `SINGULARITY + Google` 开机动画**：
   - 将 `760×1650` 无裁切 60fps 动画（40 MB）直接编译进 `/product/media/bootanimation.zip`，刷入 v3 后可彻底移除此前用于覆盖动画的 `restore_pixelos_bootanim` KernelSU 模块，节省 `modules.img` 空间并减少 `/product` overlay 挂载。
4. **补齐一加 15T 原厂 `imsvtdaemon`（根治 VoLTE / 视频彩铃 / 切卡“电话永远挂不断”死锁，原生启用 ViLTE）**（`[3.10/5]`）：
   - **实机故障现象**：移动卡（CMCC VoLTE）外呼进入回铃后，在通话界面切换 SIM 卡或点击挂断时，通话永久卡在 `DIALING`，每次点击挂断均在 5 秒后超时报错 `VerifyCallStateChangeTransaction timeout (code: 6)`。
   - **根因取证（`debuggerd -b` + `/dev/binderfs/binder_logs/transactions` + `dmesg`）**：
     - 回铃瞬间网络下发 `remoteCallProfile` 媒体类型变更（`callType: 7 → 2`，常见于国内移动/电信视频彩铃与 ViLTE 能力协商），高通 `com.qti.phone`（`org.codeaurora.ims/.ImsService`）主线程触发 `ImsVtRequestAidl.initImsVtService()` → 无超时阻塞调用 `ServiceManager.waitForService("vendor.qti.ImsVtService.IImsVtRequest/ImsVtService")`；
     - `LineageOS/android_device_oneplus_sm8850-common` 的 `proprietary-files-phone.txt` 漏提了高通 SM8850 新拆分出的懒加载 AIDL 守护进程 `imsvtdaemon`（上游已于 12-19 在同平台 `sony/elbe-common` Gerrit `#523152` 与 `oneplus/sm8750-common` `#516101` 补齐，唯独 `oneplus/sm8850-common` 遗漏），导致 `dmesg` 每秒刷屏 `Could not find 'aidl/vendor.qti.ImsVtService.IImsVtRequest/ImsVtService'`、`com.qti.phone` 主线程永久冻死，进而在挂断时把 `com.android.phone` 的 `IImsCallSession.isMultiparty()` Binder 同步调用一起拖入死锁（实测卡死 600+ 秒）。
   - **彻底修复**：从一加 15T 原厂 ColorOS 17 全量包 `PLZ110_17.0.2.301(CN01)` 精准提取 4 个缺失文件（注意必须用一加原厂库：其 `setFarEndSurface` 参数为 `@nullable` `std::optional<NativeWindow>`，匹配一加 `ims.apk` 协议，同时在 `Android.bp` 为 4KB 页对齐预编译文件添加 `ignore_max_page_size: true`）：
     - `system_ext/bin/imsvtdaemon`
     - `system_ext/etc/init/imsvtdaemon.rc`
     - `system_ext/etc/seccomp_policy/imsvtdaemon.policy`
     - `system_ext/lib64/vendor.qti.ImsVtService-ndk.so`
   - **SELinux 与实机验收**：PixelOS/LineageOS 已有全套 `vendor_imsvtdaemon` / `vendor_hal_imsvt_service` / `vendor_hal_imsrtphal_client` 规则无需改动；刷入后实测 `setprop ctl.interface_start aidl/vendor.qti.ImsVtService.IImsVtRequest/ImsVtService`，`init` 在 `u:r:vendor_imsvtdaemon:s0` 域按需拉起 `imsvtdaemon`，`service list` 正常注册 `vendor.qti.ImsVtService.IImsVtRequest/ImsVtService`，全程 0 AVC 拒绝、0 崩溃。

---

## 2. v2 → v3 无损保留微信与全部数据升级实录

在保持 **同一套独立签名私钥（`vendor/lineage-priv/keys`）+ `--user`（`release-keys`）+ 现有 `17.0.1.200` 底包基线** 的前提下，全量包 `adb sideload` 升级可 100% 无损保留微信聊天记录、所有应用数据与 `/data/adb/`：

1. 刷前清理旧的 `restore_pixelos_bootanim` 模块（连同 `meta-overlayfs/modules.img` 残留）；
2. 执行 `adb reboot recovery` 进入 PixelOS Recovery（**严禁碰传统 `fastboot` 与 `Factory reset`**）；
3. 手机端选择 **`Apply update` → `Apply from ADB`**，电脑执行 `adb -d sideload PixelOS_fairlady-17.2-Choe-*.zip`（写入非活动 A/B 槽位，原 v2 槽位天然兜底）；
4. 完成后选 **`No`** → **`Reboot system now`**，先以纯净非 Root 状态开机确认微信及全部数据完好；
5. 本地用 `ksud boot-patch` 对 v3 `init_boot.img` 打入 KernelSU LKM，再通过安全的 **`adb reboot fastboot`（userspace `fastbootd`）** 刷入当前活动槽位的 `init_boot` 并重启，14 秒开机即恢复完整 Root + Vector + 全部模块。

---

## 3. Play Integrity 三绿全过（STRONG）实测验证与守则

- 通过 **设置 → 系统 → Spoofing** 配合有效 `keybox.xml`，在 Google Play 商店开发者选项「检查完整性」实测达成最高等级三绿全过：
  - `MEETS_BASIC_INTEGRITY` ✅
  - `MEETS_DEVICE_INTEGRITY` ✅
  - `MEETS_STRONG_INTEGRITY` ✅
- 保持原生 `OnePlus/PLZ110/OP64DDL1:17/...:user/release-keys` 指纹，不破坏机型识别。
- **避坑守则**：启用 PixelOS 内置 Spoofing 后，**严禁**再在 KernelSU 中安装外置 `PlayIntegrityFork` / `TrickyStore`（避免双重 Hook 冲突）；日常无需频繁点击测试，以免触发 Play Integrity API 每日配额限制。

---

## 4. 抖音个人中心无法加载 + TikTok 无网络联合破案

### 现象
- 同一台手机在家庭网络正常，但在办公 Wi-Fi 下出现 **抖音视频能刷但「个人中心」无法加载** + **TikTok 提示「出错了 / 网络不稳定」**。

### 联合根因（三处叠加）
1. **办公软路由上游 AdGuardHome 过度拦截**：
   - `AdGuard DNS filter` + `anti-AD` 将字节跳动非广告核心基础设施域名返回了 `NXDOMAIN`：
     - 抖音：`gecko.snssdk.com`（动态界面模板，个人中心强依赖）、`mssdk*.zijieapi.com`（Metasec 安全签名 Token）、`tnc*.zijieapi.com`（TTNet 调度配置）、`dig.bdurl.net`；
     - TikTok：`tnc*.tiktokv.us`、`tnc*.isnssdk.com`。
2. **手机本机 AdAway 同步误杀 TikTok `isnssdk.com` 核心子域**：
   - `/system/etc/hosts` 将 `tnc16-alisg.isnssdk.com`、`tnc16-useast1a.isnssdk.com`、`i.isnssdk.com`、`dm.isnssdk.com` 等 12 个核心域名指向 `127.0.0.1`；已清理 hosts 并持久化写入 AdAway SQLite 用户白名单。
3. **OpenClash TikTok 分流漏网域名 & QUIC 泄漏**：
   - 补齐 `DOMAIN-SUFFIX,isnssdk.com`、`DOMAIN-SUFFIX,sgsnssdk.com` 及 TikTok Oracle Cloud 配置接口走日本节点，并增加 `AND,((NETWORK,UDP),(DST-PORT,443),(RULE-SET,TikTok)),REJECT` 防止 QUIC 裸 IP 泄漏至香港节点。

---

## 5. 家庭/办公双 OpenWrt 软路由配置统一与去广告架构收口

为杜绝两台同款 OpenWrt 软路由配置漂移导致的“此地正常彼地异常”：
- **统一去广告与 DNS 链路**：彻底停止并禁用办公路由的 AdGuardHome（清理 UCI `dhcp`、`openclash` 以及 `openclash_custom_overwrite.sh` 中的 `:5353` 引用），两地统一使用 OpenClash DoH（`alidns` + `doh.pub`）+ 同一份精选去广告清单（DNS 层 `openclash_custom_hosts.list` + 域名/SNI 层 `RULE-SET,adblock,REJECT`）。
- **私有仓库单源管理**：建立独立私有 Git 仓库管理公共模板（`common/`）+ 站点差异覆写（`sites/`）+ 合成脚本（`render.py`）+ 安全串行发布脚本（`deploy.sh`：自动备份 → 推送 → `clash_meta -t` 校验 → 单台重启并重试健康检查，通过后再推下一台）。

---

## 6. Re:X 模块更新与国内来电识别（Pixel Telo）

- **开机后弹出 X/Twitter 3 条 Hook 失败**：确认是 X 升级到 `12.54.2-prod.01` 后旧版 Re:X `1.9.5` 签名不匹配；Re:X 已自动更新至 `1.9.6.261225`，强行停止 X（`am force-stop com.twitter.android`）后重启即可恢复正常。
- **国内快递/客服/广告营销来电识别（零国产管家方案）**：
  - 运营商网侧免费防骚扰（中国移动/联通/电信官方公众号，基站侧直接拦截 90% 推销且零耗电）；
  - 手机端安装开源 **`Pixel Telo`**（`Pixel-Tailor-CN/PixelTelo`），在 **设置 → 应用 → 默认应用 → 来电显示和骚扰电话应用** 设为默认；基于原生 `CallScreeningService` + Contacts Directory API，实测原生 Google 拨号盘输入 `95018` 已通过「工作目录 Pixel Telo」直接识别出 `OPPO`（注：仅对启用后的新来电与实时查询生效，不回溯旧历史通话记录）。
