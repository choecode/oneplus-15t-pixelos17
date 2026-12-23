# OnePlus 15T (`fairlady` / `PLZ110`) PixelOS 17 QPR2 首版编译总结与排错报告（v1）

- **构建版本**：`PixelOS_fairlady-17.2-20261220-1556.zip`
- **构建目标**：`custom_fairlady-cp4a-userdebug`（Android 17 QPR2 / `BUILD_ID=CP4A.261205.010` / `WITH_GMS=true`）
- **构建日期**：2026-12-20（UTC 12:50 – 16:38 / 北京时间 20:50 – 00:38）
- **构建主机**：GCP 新加坡 `asia-southeast1-b` / `pixelos-fairlady-builder`（`n2-standard-32` Spot，32 vCPU / 128 GiB RAM / 500 GB `pd-balanced` / Ubuntu 24.04 LTS）
- **最终结果**：✅ **编译 100% 通过（`RC=0`），49 个文件全部通过 SHA256 校验，GCP 编译机已确认关机（`TERMINATED`）**

---

## 1. 全流程耗时、资源峰值与预估成本

| 阶段 | 耗时 | 关键结果 |
|---|---|---|
| 开机与环境核验 | ~1 分钟 | `kernel.apparmor_restrict_unprivileged_userns=0`、32G Swap 均持久化生效 |
| 源码浅克隆同步（`repo sync --depth=1`） | **22m 19s** | 源码目录 `204 GB`，磁盘余量 `244 GB`（浅克隆省出 100GB+ 空间，避免 500GB 爆盘） |
| QPR2 初始适配 + `breakfast` | **24s** | 一次性通过，确认 41 个 `PLZ110_17.0.1.200(CN01)` 固件镜像在位 |
| 第 1 次启动编译（Soong 分析） | 1m 25s | 触发 **报错 #1**（`libwfdservice` V5/V6 冲突），立即修复 |
| 第 2 次续编（0% → 67%） | **1h 40m 08s** | 推进 `139,171` 步，触发 **报错 #2**（`OplusDoze` API 差异），立即修复 |
| 第 3 次续编（67% → 97.7%） | **54m 26s** | 推进 `61,777` 步，触发 **报错 #3**（`horae` protobuf SONAME 变更），立即修复 |
| 第 4 次续编（97.7% → 100%） | **36m 06s** | 完成剩余 `4,786` 步、Kleaf 6.12 内核编译与 OTA 签名打包，**`RC=0` 成功出包** |
| 拉取全部产物到本地 + SHA256 校验 + 关机 | **~9 分钟** | `rsync` 拉回约 4.13 GB（8 个 ROM/分区文件 + 41 个固件），全部 `OK` 并关机 |
| **合计总开机时长** | **约 3 小时 50 分钟** | 估算总费用约 **\$3.5 美元**（计算/磁盘 ~\$3.0 + 4.1GB 出网流量 ~\$0.5，从 \$170 赠金扣除） |

**资源峰值记录**：
- 磁盘峰值：`428 GB / 484 GB`（使用率 `89%`，剩余 `56 GB` 安全余量；其中 `out/` 占 `180 GB`，`.ccache` 已暖至 `8.9 GB` / 命中率 `22.45%`）
- 内存峰值：约 `35 GiB / 125 GiB`，Swap 几乎零占用（`36 MiB`），全程无 OOM

---

## 2. 编译报错与修复全记录（全部已固化进适配脚本）

本次从官方 LineageOS 24.0 设备树迁移至 **PixelOS 17 QPR2 (`seventeen-qpr2` / `android-17.0.0_r2`)**，除前期主动完成的 `custom_fairlady.mk`、NXP `weaver2-service.nxp` 迁移及 `overlay-custom` 清理外，编译过程中共遇到 **3 个典型的 Android 17 QPR2 / PixelOS 兼容报错**，均已精准定位、修复并通过编译，并同步固化到本机和编译机的 [`scripts/adapt_fairlady_pixelos17.sh`](./scripts/adapt_fairlady_pixelos17.sh) 中：

### 报错 #1（Soong 依赖分析阶段，`0%`）：`libwfdservice` 同时依赖 `android.media.audio.common.types` V5 和 V6
- **报错摘要**：
  ```
  error: vendor/oneplus/sm8850-common/Android.bp:11076:1: module "libwfdservice" variant "android_arm64_armv8-2a-dotprod_shared":
  depends on both android.media.audio.common.types-V5-cpp and android.media.audio.common.types-V6-cpp
  ```
- **根因**：Android 17 QPR2 的系统音频栈升级到了 `android.media.audio.common.types` V6，且将 `libaudiofoundation` 拆分为 vendor 专属（绑定 V5）与系统侧 `libaudiofoundation_system`（绑定 V6）。而 `vendor/oneplus/sm8850-common` 中的 `system_ext` 预编译库 `libwfdservice` 仍声明依赖 `libaudiofoundation` 和 `android.media.audio.common.types-V5-cpp`，导致 Soong 检测到同一模块混入两版 AIDL 接口。
- **修复方式**（对齐 PixelOS 官方 QPR2 提交 `9135f3a1f91d` + `fc52c635ed82`）：
  1. 修改 `vendor/oneplus/sm8850-common/Android.bp`（仅此 1 处）：
     - `"libaudiofoundation"` → `"libaudiofoundation_system"`
     - `"android.media.audio.common.types-V5-cpp"` → `"android.media.audio.common.types-V6-cpp"`
  2. 使用树内 `prebuilts/extract-tools/linux-x86/bin/patchelf-0_18` 同步修补二进制 `DT_NEEDED`：
     ```bash
     patchelf-0_18 --replace-needed android.media.audio.common.types-V5-cpp.so android.media.audio.common.types-V6-cpp.so \
       vendor/oneplus/sm8850-common/proprietary/system_ext/lib64/libwfdservice.so
     ```
- **验证**：`readelf -d` 确认更新为 `V6`，重新启动编译后 Soong / Siso 依赖解析一次性通过。

---

### 报错 #2（67% 进度，`139,171 / 206,748`）：`OplusDoze` 引用了 LineageOS 专属 `PowerManager` API
- **报错摘要**：
  ```
  FAILED: //hardware/oplus/packages/Doze:OplusDoze kotlinc
  hardware/oplus/packages/Doze/src/org/lineageos/settings/doze/PickupSensor.kt:43:30:
  error: unresolved reference 'wakeUpWithProximityCheck'.
  ```
- **根因**：`LineageOS/android_hardware_oplus` 中的抬手亮屏传感器类 `PickupSensor.kt` 调用了 LineageOS 对 `frameworks/base` 扩展的 `PowerManager.wakeUpWithProximityCheck(long, int, String, int)`，而 PixelOS 的 `frameworks/base` 不包含该扩展方法，但保留了签名完全一致的 4 参数标准方法 `PowerManager.wakeUp(long time, int reason, String details, int displayId)`（位于 `PowerManager.java:1802`）。
- **修复方式**：
  - 核查整个 `hardware/oplus/packages/` 确认仅此 1 处引用；
  - 将 `hardware/oplus/packages/Doze/src/org/lineageos/settings/doze/PickupSensor.kt:43` 的 `powerManager.wakeUpWithProximityCheck(` 替换为 `powerManager.wakeUp(`。
- **验证**：从 67% 断点续编，`OplusDoze` 顺利通过编译。

---

### 报错 #3（97.7% 进度，剩余 `4,696` 步）：`horae` 预编译二进制的 protobuf SONAME 与 QPR2 不匹配
- **报错摘要**：
  ```
  FAILED: //vendor/oneplus/sm8850-common:horae check elf file
  vendor/oneplus/sm8850-common/proprietary/system_ext/bin/horae: error: DT_NEEDED "libprotobuf-cpp-lite-6.33.5.so" is not specified in shared_libs.
  ```
- **根因**：Android 17 QPR2 将 `external/protobuf` 的 `libprotobuf-cpp-lite` SONAME 从 `libprotobuf-cpp-lite-6.33.5.so` 改为 `libprotobuf-cpp-lite-6.33.5-absl20260526.so`。全量扫描 `vendor/oneplus/{sm8850-common,fairlady}/proprietary/` 确认仅 `system_ext/bin/horae` 这 1 个二进制受影响（其余模块使用 `21.12-vendorcompat`）。
- **ABI 核验与修复**：
  1. 先用 `nm -D --undefined-only` 检查 `horae` 符号表，确认其仅调用 `google::protobuf::*` 与 `std::__1::basic_string_view`，**不依赖任何带版本号的 `absl::lts_*` 符号**，与 QPR2 新版 `libprotobuf-cpp-lite-6.33.5-absl20260526.so` 完全 ABI 兼容；
  2. 使用 `patchelf-0_18` 更新其 `DT_NEEDED`：
     ```bash
     patchelf-0_18 --replace-needed libprotobuf-cpp-lite-6.33.5.so libprotobuf-cpp-lite-6.33.5-absl20260526.so \
       vendor/oneplus/sm8850-common/proprietary/system_ext/bin/horae
     ```
- **验证**：断点续编后顺利通过 `check_elf_file`、6.12 内核编译与 `ota_from_target_files` 打包，最终 `RC=0` 成功出包。

---

## 3. 本机已落盘与校验通过的产物清单

存放路径：`./out_fairlady/`（全部 **49 / 49** 个文件均已通过本机 `shasum -a 256 -c` 校验 `OK`）

### 3.1 ROM 刷机包与 7 个核心分区镜像（校验清单：`out_fairlady/out_SHA256SUMS.txt`）

| 文件名 | 大小 | SHA256 |
|---|---|---|
| `PixelOS_fairlady-17.2-20261220-1556.zip` | 3.1 GB | `ff583df9b94f72dfb3d4959e772e879929ca5d360e6c20bad5a315b32384da44` |
| `boot.img` | 96 MB | `6dfa6ff5cc63a71abb2974f900581d4a301b4c73e8f64bb7ab6ebc9d087924bb` |
| `dtbo.img` | 24 MB | `05dcd638bd374374879c344b56dde21bc3e1cd594c5a65db6617ed3d4c872856` |
| `init_boot.img` | 8.0 MB | `de6556b44dfbfa8833e4316160358456a0a31f2c79312ad5c67fd69dd9a639af` |
| `recovery.img` | 100 MB | `707c2517a2ae7901a35ff087b4af9af99c863d534d00c5bb731c36e1afa17f6a` |
| `super_empty.img` | 5.2 KB | `a378de2b7f0de521d093462542ca5bb9999de98338798fbc2478fa6fe479e84b` |
| `vbmeta.img` | 64 KB | `6149fc029f59ab11b8fb62cbabd54bbad795ec67b4df306c7a4f95de12dc4cdb` |
| `vendor_boot.img` | 96 MB | `a657d6a8b5f2ca6d72bdf82b66d2fe78188d2536e1521eb75f50a850b38ea93b` |

### 3.2 Android 17 官方底包固件（41 个镜像，匹配 `PLZ110_17.0.1.200(CN01)`）
- 存放目录：`./out_fairlady/firmware_17.0.1.200/`（41 个 `.img`，共约 506 MB）
- 校验清单：`./out_fairlady/fw_SHA256SUMS.txt`（41/41 `OK`）
- 配套双槽刷写脚本：`./scripts/flash_fw_17_slot_all.sh`（严格对齐 LineageOS Wiki `fairlady/fw_update`）

---

## 4. 周二 BL 解锁后的最快开刷步骤

1. **在 ColorOS 16 完成 `fastboot flashing unlock`**，留存 `fastboot getvar all > fairlady_stock_fastboot_vars.txt`。
2. **升齐双槽 Android 17 固件（绝不回锁 BL）**：
   - 先刷 `recovery.img` → 进 Recovery 选 `Advanced → Enter fastboot`（`fastbootd`）→ 执行 `./scripts/flash_fw_17_slot_all.sh`；
   - *(若 ColorOS 16 旧底包进不去 17 Recovery，再走兜底：保持解锁状态本地升级一次 `PLZ110_17.0.1.200` ColorOS 17 后继续。)*
3. **Clean Flash 第一版 `userdebug`**：
   ```bash
   cd ./out_fairlady
   fastboot flash boot boot.img
   fastboot flash init_boot init_boot.img
   fastboot flash vendor_boot vendor_boot.img
   fastboot flash dtbo dtbo.img
   fastboot flash vbmeta vbmeta.img
   fastboot reboot bootloader
   fastboot flash recovery recovery.img
   # 进 Recovery -> Advanced -> Enter fastboot (fastbootd)
   fastboot wipe-super super_empty.img
   # 返回 Recovery -> Format data/factory reset -> Apply update from ADB
   adb -d sideload PixelOS_fairlady-17.2-20261220-1556.zip
   ```
4. **后续迭代**：云端 500GB 磁盘保留了完整的 `204 GB` 源码、`180 GB` `out/` 中间件与 `8.9 GB` `ccache`（关机状态仅 \$1.83/天）。周二测完硬件和高刷闪屏后，直接 `./scripts/vm_ctl.sh start` 增量编译第二版（含按需闪屏修复、AOD/震感调优、KernelSU 和签名 `user` 包），全部定版后再执行 `./scripts/vm_ctl.sh delete` 彻底删盘归零。
