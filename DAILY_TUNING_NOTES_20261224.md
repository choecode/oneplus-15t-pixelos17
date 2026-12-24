# PixelOS 17 QPR2 日用调优、网络分流与排障总结（2026-12-24）

> 本文档整理了 OnePlus 15T（`fairlady` / `PLZ110`）刷入自编译 **PixelOS 17 QPR2** 进入深度日用阶段后的 10 个高频实战议题，涵盖仓库脚本缺陷修复、系统根证书无感注入、国内环境 FCM/通讯推送优化、Gemini 地区报错（Error 1060）与语言/Agent 排查、移动端 ClashMi 分流坑点、Android 自动旋转被“神秘打开”的底层破案，以及无线投屏（Google Cast / Miracast 死锁）、软路由 OpenClash DNS `fallback` 与游戏/TikTok 分流、KernelSU Wi-Fi 联动守护脚本和重刷系统前的 Passkey/资产备份清单。

---

## 目录

1. [仓库脚本 Bug 修复与 v3 待合入项](#1-仓库脚本-bug-修复与-v3-待合入项)
2. [消除“网络可能受到监控”警告：Conscrypt 纯系统根证书注入](#2-消除网络可能受到监控警告conscrypt-纯系统根证书注入)
3. [国内环境消息延迟根因与 FCM + 国产通讯推送策略](#3-国内环境消息延迟根因与-fcm--国产通讯推送策略)
4. [Gemini Error 1060、Agent 入口与独立云端语言设置](#4-gemini-error-1060agent-入口与独立云端语言设置)
5. [移动端 ClashMi 5G 打不开 LinkedIn 的 DNS / GeoIP 分流破案](#5-移动端-clashmi-5g-打不开-linkedin-的-dns--geoip-分流破案)
6. [屏幕自动旋转开关莫名被打开：`adb shell monkey` 陷阱](#6-屏幕自动旋转开关莫名被打开adb-shell-monkey-陷阱)
7. [无线投屏排查：Google Cast 协议差异与 PixelOS 17 Miracast 死锁破案](#7-无线投屏排查google-cast-协议差异与-pixelos-17-miracast-死锁破案)
8. [软路由 OpenClash 排障：DNS `fallback` 导致的 `ServFail`、海外游戏与 TikTok 分流](#8-软路由-openclash-排障dns-fallback-导致的-servfail海外游戏与-tiktok-分流)
9. [KernelSU `service.d` 事件驱动自动化：Wi-Fi SSID 与代理客户端零耗电联动](#9-kernelsu-serviced-事件驱动自动化wi-fi-ssid-与代理客户端零耗电联动)
10. [重刷系统前的 Passkey 备份规则与类原生专属备份清单](#10-重刷系统前的-passkey-备份规则与类原生专属备份清单)

---

## 1. 仓库脚本 Bug 修复与 v3 待合入项

在提交 Miracast `WifiDisplayController` 懒加载 P2P 死锁补丁（v3 计划项）后，同步排查并修复了仓库自动化脚本中的两处边界缺陷（commit `0080cde`）：

| 编号 | 涉及脚本 | 原有问题 | 修复方案 |
|---|---|---|---|
| **#1** | `scripts/adapt_fairlady_pixelos17.sh` | `--revert-flicker-commits` 在 `[3.5/5]` 的 `sed` 改写之后执行 `git revert`，工作区已脏导致回退中断 | 将回退逻辑前置到 `[0/5]`（所有源码改写之前），并改为幂等检查，重复执行不报错 |
| **#2** | `scripts/flash_fw_17_slot_all.sh` | 在 ColorOS 16 `fastbootd` 下刷写 `modem` 会返回 `Operation not permitted`，触发 `set -e` 导致脚本中断 | 遇到受保护的 `modem` 分区时自动记录跳过，继续完成其余 40 个 `PLZ110_17.0.1.200` 固件分区的双槽刷写 |

---

## 2. 消除“网络可能受到监控”警告：Conscrypt 纯系统根证书注入

### 现象
在手机安装抓包工具（如 Charles）根证书后，通知栏和锁屏持续弹出「网络可能受到监控」告警。

### 根因与原理
- Android 14+ 将系统 CA 证书仓迁移至只读 APEX 模块 `/apex/com.android.conscrypt/cacerts`。
- 只要用户证书目录 `/data/misc/user/0/cacerts-added/` **非空**，系统 `DevicePolicyManager` 就会常驻安全告警。
- **为什么不能“只把证书文件放进目录”？**
  1. `/apex/com.android.conscrypt/cacerts` 在运行时是只读挂载点，普通文件覆盖不生效；
  2. 所有 App 进程都从 `zygote` fork 并继承其挂载命名空间（mount namespace），因此必须在启动早期（`post-fs-data.sh` / `service.sh`）通过 `tmpfs` 复制原有系统证书并合入自定义证书，再 `mount --bind` 注入 Conscrypt 与 `/system/etc/security/cacerts`。

### 解决方式
1. 将自定义抓包 CA（如 `*.0`）从 `/data/misc/user/0/cacerts-added/` **彻底移出**（清空用户证书目录），放入 KernelSU 模块私有目录（例如 `/data/adb/modules/trustusercerts/custom_certs/`）。
2. 更新模块 `post-fs-data.sh`，使其每次开机直接将私有目录中的证书与系统内置 CA 合并并绑定挂载到 Conscrypt（同时修正上游 `service.sh` 中 `has_mount` 辅助函数将 `$zp` 误写为 `$pid` 的 Bug）。
3. **效果**：重启后全局抓包信任正常生效，且因用户证书目录为空，系统彻底不再弹出「网络可能受到监控」告警。

---

## 3. 国内环境消息延迟根因与 FCM + 国产通讯推送策略

### 现象
息屏待机一段时间后，必须亮屏解锁才会集中弹出新消息。

### 根因排查
1. **Doze 休眠与代理保活**：息屏进入深度 Doze 后，未加电池白名单的代理 App 与国内直连长连接 App 均会被冻结网络。
2. **FCM 长连接频繁断链**：`mtalk.google.com:5228` 若落在带自动测速（`url-test`）的默认代理组中，节点一漂移 TCP 长连接就会重置，导致推送延迟甚至丢失。
3. **国内安卓生态现状**：国行应用大多未接入或未完整依赖 Google FCM，国内亦无跨厂商落地的统一推送中心，在类原生 ROM 上既不能把所有国产 App 全放白名单（极其耗电），也不能完全依赖 FCM。

### 推荐落地架构（已实机验证）

#### A. 路由器 / 代理层（OpenClash & 移动端分流）
- **独立 FCM 稳态通道**：在软路由新增 `📌 FCM推送` 策略组（`type: fallback` 故障转移而非高频 `url-test`，锁定稳定低延迟专线节点），显式分流：
  - `DOMAIN,mtalk.google.com,📌 FCM推送`
  - `DOMAIN-SUFFIX,mtalk.google.com,📌 FCM推送`
  - `DST-PORT,5228,📌 FCM推送`
- **多端规则对齐**：同步核对两台 OpenClash 软路由（家庭/办公），对齐 `antigravity`、`stun.l.google.com`、端口 `3478` / `19302` 等走 `🤖 AI专用`；移动端 ClashMi 补充国内直连规则，避免 5G 下国内流量走 WireGuard 绕回软路由再出去（发夹弯延迟）。

#### B. 手机系统层（PixelOS 17 + Vector/LSPosed）
- **精准电池白名单**：仅给核心代理客户端（如 ClashMi）以及 **2–3 个真正刚需的国产通讯 App**（如微信）放行 Doze 电池优化（`dumpsys deviceidle whitelist`）；其余非刚需国产 App 一律保持默认受限，兼顾续航与即时性。
- **配合 `fcmfix` 模块**：在 Vector（LSPosed）中启用 `fcmfix`（作用域勾选 `system`），解决 Android 对后台/被划掉应用的 FCM 广播唤醒拦截。
  - **推荐选项配置**：
    - ✅ **自动放行包含 FCM 的应用**：建议勾选（省去逐个手动维护列表）；
    - ✅ **新安装的 FCM 应用自动放行**：建议勾选（新装海外 App 开箱即收推送）；
    - ⚖️ **手动关闭的应用会被排除**：按习惯决定——若你习惯「从最近任务划掉 = 不想再收到它的推送」则勾选；若习惯随手清后台但仍想收消息则**不勾选**。

---

## 4. Gemini Error 1060、Agent 入口与独立云端语言设置

### 4.1 彻底解决「尚未在您所在的地区推出（错误 1060）」

**根因（两处漏网点）**：
1. 软路由规则里 `RULE-SET,Google` 与 `googleapis.cn` 原本指向默认代理（香港节点），而 Gemini 客户端关键后端（如 `appsgenaiserver-pa.googleapis.com`）落在 Google 域名段内，被送往不可用区（香港）。
2. Android Cronet 网络栈默认优先使用 **HTTP/3 / QUIC（UDP 443）**；部分基于裸 IP 的 UDP 443 流量会绕过域名匹配泄漏到默认香港节点。

**修复方案**：
- 将 `RULE-SET,Google` 与 `googleapis.cn` 从默认代理改指 **`🤖 AI专用`**（新加坡 / 美国等 Gemini 可用区节点）；
- 在 AI/Google 规则上方加入 QUIC 拦截规则，强制回落标准 TCP/HTTPS 走精确域名分流：
  ```yaml
  - AND,((NETWORK,UDP),(DST-PORT,443),(RULE-SET,AI)),REJECT
  - AND,((NETWORK,UDP),(DST-PORT,443),(RULE-SET,Google)),REJECT
  ```
- **是否需要装 Google Region Spoof 插件？**
  - 当代理分流与 QUIC 拦截处理干净后，通常**不需要**安装区域伪装 Xposed 模块；盲目 Hook GMS 反而容易引入不可控风控或影响 Play Integrity。

### 4.2 Gemini Agent 入口与语言顽固显示中文的原因
- **Agent 模式位置**：Android 版 Gemini 客户端并没有像网页端那样放在左侧边栏，而是直接集成在**输入框上方的模式切换栏**（如 `聊天 | 任务`）。
- **语言改了系统 & Google 账号仍是中文？**
  - 即使把 Android 系统语言与 `myaccount.google.com/language` 都改成英文、甚至 `pm clear com.google.android.googlequicksearchbox` 清缓存重装，Gemini 仍可能显示中文；
  - 原因：Gemini / Assistant 的语音与交互语言**独立存储在云端配置**中，需在客户端内单独修改：
    **打开 Gemini → 右上角头像 → Settings（设置）→ Languages（语言）**。

---

## 5. 移动端 ClashMi 5G 打不开 LinkedIn 的 DNS / GeoIP 分流破案

### 现象
在公司软路由 Wi-Fi 下领英（LinkedIn）可正常打开，但关掉 Wi-Fi 切到 5G 由手机 ClashMi 接管后一直加载失败。

### 根因（DNS 解析 + `GEOIP,CN` 顺序陷阱）
1. 实测国内 DNS（如 `223.5.5.5`）对领英主域名的解析链：
   ```text
   www.linkedin.com
     → CNAME china-rr.www.linkedin.cn
     → CNAME pop-az-be-lor1.www.linkedin.com
     → A 52.131.37.152 （微软 Azure 中国区 IP）
   ```
2. `52.131.37.152` 精确命中 `geoip/cn.mrs` 中的 **`52.130.0.0/15`**。
3. 移动端 ClashMi 配置原先只写了 `GEOSITE,cn,DIRECT` → `GEOIP,CN,DIRECT` → `MATCH,🌐 外网出口`：
   - 访问 `www.linkedin.com` 时未命中 `GEOSITE,cn`，顺延进入 `GEOIP,CN,DIRECT` 触发本地 DNS 解析；
   - 5G 下国内 DNS 抢先返回中国区 IP `52.131.37.152`，导致流量被 **DIRECT 放行到已残缺的中国节点**，从而无法正常使用；
   - 而软路由在 `CNCIDR` 之前配有 `ProxyGFWlist`（含 `+.linkedin.com`），域名阶段就直接走代理了，因此软路由下正常。

### 彻底修复（标准 Mihomo/Clash 分流顺序）
在移动端 ClashMi 配置中，将海外域名规则置于 `GEOIP,CN,DIRECT` 之前，同时保留 `GEOSITE,cn,DIRECT` 防止国内站点绕远：

```yaml
rules:
  - DOMAIN-SUFFIX,example.com,DIRECT
  - IP-CIDR,192.168.0.0/24,🏠 内网通道,no-resolve
  - IP-CIDR,10.10.0.0/24,🏠 内网通道,no-resolve
  - GEOSITE,gfw,🌐 外网出口
  - GEOSITE,cn,DIRECT
  - GEOSITE,geolocation-!cn,🌐 外网出口
  - GEOIP,CN,DIRECT
  - MATCH,🌐 外网出口
```

- 将客户端内置 `geosite.zip` 中的 `gfw.mrs`（含 `+.linkedin.com`）与 `geolocation-!cn.mrs`（含 `+.licdn.com` 等海外 CDN）预解压至规则集缓存目录，5G 下可秒级离线加载。
- **小提示**：刚切网或更新分流规则后首次在 App 内刷新若报「出了点问题」，多为 App 复用切网前的旧 TCP/HTTP2 连接缓存所致，再次刷新重建连接即可恢复。

---

## 6. 屏幕自动旋转开关莫名被打开：`adb shell monkey` 陷阱

### 现象
明明已经手动关闭了系统自动旋转，过一阵却发现屏幕又自己开启了自动旋转。

### 底层取证
使用 `adb shell dumpsys window` 检查 `RotationLockHistory`，直接精准抓到毫秒级修改来源：

```text
RotationLockHistory
  12-24 17:17:02.592: mode=USER_ROTATION_LOCKED, rotation=ROTATION_0, caller=MonkeyRotationEven#injectEvent
  12-24 17:17:02.592: mode=USER_ROTATION_FREE,   rotation=ROTATION_0, caller=MonkeyRotationEven#injectEvent
  12-24 18:00:51.924: mode=USER_ROTATION_LOCKED, rotation=ROTATION_0, caller=RotationLockTile#handleClick
```

同时通过 `cmd appops query-op --user 0 WRITE_SETTINGS allow` 确认没有任何第三方应用拥有越权修改系统设置的权限。

### 根因与最佳实践
- 许多开发者和脚本习惯用 `adb shell monkey -p <package> -c android.intent.category.LAUNCHER 1` 来快速启动 App；
- **大坑在于**：AOSP 原生 `monkey` 工具在退出收尾阶段会固定注入一次 `MonkeyRotationEvent(ROTATION_0, persist=false)` —— 先 `freezeRotation(0)`，随后同一毫秒调用 `thawRotation()`，**直接把系统自动旋转置为 `USER_ROTATION_FREE`（开启）**，无视用户原先的锁定状态！
- **避坑规范**：通过 ADB 启动应用时，应使用 `am start` 配合主 Activity（可用 `cmd package resolve-activity --brief <package>` 获取），彻底停用 `monkey` 启动法。

---

## 7. 无线投屏排查：Google Cast 协议差异与 PixelOS 17 Miracast 死锁破案

### 7.1 现象一：PixelOS 快捷开关「投射 / Google Cast」搜不到国产电视
- **局域网实测结论**：对国产智能电视（如华为智慧屏等）进行 TCP 端口扫描及 SSDP/mDNS 抓包证实，国产电视通常**不开放 Google Cast 协议**（无 `8008`/`8009`/`8443` 端口，亦无 `_googlecast._tcp.local` mDNS 广播），仅提供 **DLNA（UPnP MediaRenderer）** 与 **Miracast（Wi-Fi Direct）**。
- **使用策略**：
  - **DLNA 推流**：PixelOS 系统「投射」按钮底层走 GMS Google Cast，无法识别 DLNA；国内视频 App 内部自带 DLNA 投屏可直接搜到，本地/网页视频可用 **Web Video Caster** 或 **BubbleUPnP**；
  - **想让 Google Cast / Chrome / YouTube 原生识别**：在电视端安装 **AirScreen** 等模拟 Chromecast 接收端（或仅投 YouTube 时用 **SmartTube** 电视代码关联）；
  - **整机同屏镜像**：开启 PixelOS 内置的高通 **Miracast（无线显示 / WFD）**。

### 7.2 现象二：勾选「启用无线显示」后依然搜不到任何 Miracast 电视
- **实机取证**：`config_enableWifiDisplay=true` 与高通 `WfdService` / `libwfd*.so` 均已就绪，但切换「启用无线显示」时 `logcat` 报错：
  ```text
  E WifiDisplayController: Failed to enable WFD, Invalid mWifiP2pManager
  ```
- **源码根因（PixelOS 17 `WifiDisplayController.java` 懒加载 P2P 死锁）**：
  1. 开机未进入「投射」页（`mScanRequested == false`）时，`retrieveWifiP2pManagerAndChannel()` 在开头因 `!mScanRequested` 直接 `return`，导致连轻量的 `mWifiP2pManager` 句柄都未获取；
  2. 上层 `updateWfdEnableState()` 判空直接报错退出，跳过了设置 `mWfdInfoSetOnChannelReady = true`；后续打开「投射」页时 `updateScanState()` 要求 `mWfdEnabled || mWfdInfoSetOnChannelReady`，两者均为 `false`，**永远不会发起扫描**；
  3. 此外 `requestStopScan()` 在退出「投射」页销毁 `mWifiP2pChannel` 后未重置 `mWfdEnabled`，存在第二次进入「投射」页漏发 `setWfdInfo` 的隐患。
- **临时绕过（当前 v2 免重编生效）**：打开 **设置 → 已连接的设备 → 连接偏好设置 → 投射**，**保持停留在「投射」页面内**（此时 `mScanRequested == true`），点右上角 `⋮` **取消勾选再重新勾选一次「启用无线显示」**，即可当场打破本次开机的死锁并秒扫出 Miracast 电视。
- **源码彻底根治**：已作为 `[3.8/5]` 幂等补丁合入 [scripts/adapt_fairlady_pixelos17.sh](./scripts/adapt_fairlady_pixelos17.sh)（将 `mWifiP2pManager` 获取提到早退判断之前 + `requestStopScan()` 销毁通道时复位状态 + `persist.debug.wfd.enable=1`），编译 v3 时自动生效。

---

## 8. 软路由 OpenClash 排障：DNS `fallback` 导致的 `ServFail`、海外游戏与 TikTok 分流

### 8.1 极隐蔽的全局 DNS `ServFail` 陷阱（PUBG Mobile 国际服 `[4]-[-111]` 根因）
- **现象**：家庭软路由开启 OpenClash（`fake-ip` + 绕过大陆 IP）后，PUBG Mobile 国际服（`com.tencent.ig`）登录直接报 `当前无网络连接 [4]-[-111]-Android-Google`；软路由抓包发现 `192.168.0.1:53` 对手机连续返回 `ServFail`。
- **根因链路（Mihomo Debug 日志实锤）**：
  1. OpenClash 开启「绕过大陆 IP」时会自动向 `fake-ip-filter` 注入 `rule-set:oc-cn-domain`（让大陆域名返回真实 IP）；
  2. 腾讯海外游戏域名（如 `proximabeta.com`、`igamecj.com`、`intlgame.com`、`gcloudsdk.com`）被 `geosite:cn` 误包含，于是跳过 Fake-IP 进行真实 DNS 解析；
  3. 国内 `nameserver` 解析出它们的海外 IP 后触发 `fallback-filter`，转查 `fallback`（`dns.google` / `dns.cloudflare.com`）；
  4. **致命坑点**：若在 OpenClash 的 **自定义 DNS（UCI `openclash.@dns_servers`）** 中启用了 `fallback` DoH 却**未指定代理组（`specific_group`）**，Mihomo 会直接走 WAN 直连 DoH 被墙超时（`context deadline exceeded`），导致所有命中 `fake-ip-filter` 却解析出海外 IP 的域名（包括 `stun.l.google.com` 等）全部返回 **`ServFail`**！
  5. 同时要注意：当 `openclash.config.enable_custom_dns='1'` 时，直接手改 YAML 的 `dns.fallback` 会在重启时被 UCI 覆盖，必须在 UCI 里给 `fallback` 条目配置 `specific_group`（例如 `uci set openclash.@dns_servers[X].specific_group='🚀 默认代理'`）。
- **验证效果**：为 `fallback` DoH 绑定代理组重启后，原本全部 `ServFail` 的海外域名与 `stun.l.google.com` 均恢复毫秒级解析。

### 8.2 腾讯海外游戏（PUBG Mobile 国际服）被 `ChinaDomain` 误判直连与地图卡 65%
- **根因**：`v2fly/domain-list-community` 与 MetaCubeX 的 `geosite:cn` 误收录了大量腾讯海外游戏登录、大厅、资源与地图 CDN 域名，导致走 `DIRECT` 超时或加载地图卡死在 65%。
- **修复**：在 `RULE-SET,ChinaDomain,DIRECT` **之前**显式将纯海外游戏域名指向低延迟且支持 UDP 的代理组（不触碰 `qq.com`/`tencent.com` 主域，不影响微信/国内应用）：
  - 核心登录/大厅/资源/地图 CDN：`pubgmobile.com`（含 `.kr`/`.jp`）、`igamecj.com`、`igamepubg.com`、`proximabeta.com`、`intlgame.com`、`gpubgm.com`、`vasdgame.com`、`gamelet.games`、`amsoveasea.com`（地图/资源包 CDN）、`gjacky.com`、`levelinfinite.com`、`midasbuy.com`、`msdkpass.com`、`qcloudgme.com`、`pubg.com`、`krafton.com`；
  - 海外 GCloud / iTop / 监控：`gameitop.com`、`gcloudsdk.com`、`gcloudcs.com`、`hkgcloudcs.com`、`nagcloudcs.com`、`gcloudsvcs.com`、`gclouddolphin.com`、`tencent-gcloud.com`、`battlecare.net`、`anticheatexpert.com`、`crashsight.wetest.net`、`sg.tux.qq.com`。
- **注意多端同步**：出门/在办公室若由手机端 ClashMi 接管流量，同样需要在移动端配置中同步上述分流规则（或临时切全局模式验证）。

### 8.3 TikTok 分流与地区专线组对齐
- **TikTok 避开香港**：在 `ChinaDomain` 与 `ProxyGFWlist` 之前接入 MetaCubeX `geosite/tiktok.mrs`（`RULE-SET,TikTok`）与 `DOMAIN-SUFFIX,byteoversea.com`，指向 **`🇯🇵 日本节点`**（或新加坡节点，按内容偏好选择）。
- **日本专线子组补齐**：参照香港/新加坡结构，为 `🇯🇵 日本节点` 补建 **`🇯🇵 日本专线`**（`url-test`，过滤正则 `(?i)(日本|JP|Japan).*专线`）作为默认首选，避免 `日本自动` 在白天挑中直连节点、晚高峰发生抖动。
- **西南地区（昆明）实测参考**：专线延迟排序为 **香港专线（~48–52 ms） < 新加坡专线（~81–106 ms） < 日本专线（~99–110 ms）**；AI 服务与 PUBG 亚服备选优先新加坡专线，TikTok 优先日本专线。

---

## 9. KernelSU `service.d` 事件驱动自动化：Wi-Fi SSID 与代理客户端零耗电联动

### 场景
在家连软路由 Wi-Fi 时自动关闭手机端代理客户端（如 ClashMi），避免双重代理与额外耗电；出门切换 5G 流量或外部 Wi-Fi 时自动开启代理。

### 实现方案（Netlink 事件驱动，空闲 ~0% CPU）
将脚本放在 `/data/adb/service.d/wifi_clashmi.sh` 并赋予 `chmod 755`：
1. **后台化与防重入**：KernelSU 开机拉起时通过 `setsid "$0" --daemon </dev/null >/dev/null 2>&1 &` 脱离启动序列避免阻塞，并写 `/data/adb/wifi_clashmi.pid` 清理旧进程与 `ip monitor` 子进程。
2. **零轮询事件监听**：等待 `sys.boot_completed=1` 后，使用内核 Netlink 命令 `ip monitor link address` 阻塞监听 `wlan0` 链路与 IP 变化（仅在网络状态变化时 `sleep 2` 防抖后触发检测）。
3. **精准 SSID 识别与状态去重**：通过 `cmd wifi status` 提取当前连接的 SSID，比对免代理白名单（例如 `DIRECT_SSIDS="HOME_WIFI_1|HOME_WIFI_2"`），并缓存 `LAST_MODE`——仅在 `direct` ↔ `proxy` 实际切换时发广播，**绝不反复覆盖用户的手动开关**：
   - 命中家庭直连 Wi-Fi → `am broadcast -a com.nebula.clashmi.action.DISCONNECT -n com.nebula.clashmi/.AutomationCommandReceiver`
   - 离开家庭 Wi-Fi / 切蜂窝流量 → `am broadcast -a com.nebula.clashmi.action.CONNECT -n com.nebula.clashmi/.AutomationCommandReceiver`

---

## 10. 重刷系统前的 Passkey 备份规则与类原生专属备份清单

### 10.1 Passkey（通行密钥）跨刷机保留原则
- **Google 密码管理工具（PixelOS 默认）**：端到端加密自动云同步，重刷不会丢失，但有两条铁律：
  1. **必须牢记刷机前的旧锁屏 PIN / 密码**（新系统登录 Google 账号解密云端 Passkey 时强制校验）；
  2. Google 密码管理器目前不支持明文导出 Passkey 私钥，务必为 Google、GitHub、GCP 等核心账号提前保存**一次性恢复码（Recovery Codes）**，防止新机登录陷入“需旧机验证”死循环。
- **跨平台密码管理器（Bitwarden / 1Password / Proton Pass）**：刷机党最稳方案，完全独立于 GMS 与本机硬件芯片，重刷任何 ROM 或跨平台都能直接恢复使用。
- **硬件 StrongBox / TEE 绑定 Passkey**（极少数银行/企业强制本机芯片绑定）：**无法导出，也无法通过 Root 备份恢复**，清数据或换签名后永久失效；刷前务必先添加备用验证方式（TOTP/恢复码），刷后重新绑定。

### 10.2 OnePlus 15T 类原生清数据重刷前必查清单
> **免清数据提醒**：若仅在**同一套独立签名私钥**下升级自编 ROM（如 PixelOS 17 v2 → v3），只需 `adb reboot recovery` → `adb sideload`，**保留全部用户数据与 `/data/adb/`**，刷完用新版 `init_boot.img` 重新修补 KernelSU LKM 即可；仅跨 ROM 或换签名时需要做全量清理前备份。

- [ ] **底层救命分区（永久加密存电脑/NAS 一次即可）**：`/dev/block/by-name/{persist,modemst1,modemst2,fsg,ocdt}`；
- [ ] **ROM 签名私钥**：`~/.android-certs` 与 `vendor/lineage-priv/keys`；
- [ ] **2FA 身份验证器**：确认 Google Authenticator 等已开启云同步，并**额外导出离线迁移二维码**加密留底；
- [ ] **Passkey 恢复凭据**：记牢当前锁屏密码 + 核心账号一次性恢复码；
- [ ] **微信聊天记录**：优先用电脑版微信「备份与恢复」，不依赖 Root 打包；
- [ ] **`/data/adb/` 专属定制资产**：
  - `service.d/` 联动脚本（如 `wifi_clashmi.sh`）；
  - 自制 KernelSU 模块（如自定义开机动画、个性化配置模块、私有 CA 证书目录等）；
  - 代理客户端（ClashMi）订阅链接与自定义分流覆写规则；
  - Vector / LSPosed 已启用模块清单、作用域及模块内导出配置（如 SMSCode 规则）；
- [ ] **个人与开发数据**：Termux 主目录、常用本地工具数据与 `/sdcard/{DCIM,Download,Documents,Pictures}` 等目录。
