# GKI 5.10.236 kernel for Droidspaces (HONOR ALI-AN00)

GitHub Actions 构建 AOSP GKI `android12-5.10.236_r00`，应用 Droidspaces 官方 kABI 补丁与最小 config，产出 arm64 `Image`。

## 设备实测基线

| 项 | 值 |
|---|---|
| 设备 | HONOR ALI-AN00 (HNALI-Q, parrot), Android 15 |
| 内核 | `5.10.236-android12-9-g4b262e5255ed` (HONOR 私有 commit，不在 AOSP) |
| 页大小 | 4K, boot header v4 |
| 编译器 | clang 12.0.5 (r416183b) → CI 用 clang-14 近似 |
| Root | KernelSU (临时), SELinux enforcing |
| BL | locked, `ro.oem_unlock_supported=0`, AVB green |
| Droidspaces 缺 | PID_NS, IPC_NS (MUST); devtmpfs (RECOMMENDED); macvlan, IPv6 NAT, cgroup pids, user ns (OPTIONAL) |

## 本构建做了什么

- 源码：AOSP `android12-5.10.236_r00`（commit `1c578b32456c`）
- 补丁：官方 kABI 补丁 001 (SYSVIPC → ANDROID_KABI_RESERVE 6/7/8) + 002 (POSIX_MQUEUE mq_bytes → RESERVE 1)，保证 `task_struct` / `user_struct` 结构体布局不变，厂商模块符号 CRC 保持一致
- Config：在 gki_defconfig 上启用 `SYSVIPC POSIX_MQUEUE IPC_NS PID_NS DEVTMPFS USER_NS MACVLAN IP6_NF_NAT IP6_NF_TARGET_MASQUERADE IP_SET TMPFS_*` 等；**故意不开** `CGROUP_PIDS`（破坏 kABI，无补丁）
- 设备实测已开 `CFS_BANDWIDTH=y`，保持默认

## 重要局限（阅读产物前必看）

1. 设备运行内核 commit `4b262e5255ed` 是 **HONOR 私有提交**，公网无源码；AOSP 源码仅同版本号，**结构体随机化布局/厂商补丁无法保证一致**。
2. `MODULE_SIG_FORCE=y` + `honor_signing_key.pem` 私钥不在手；本构建用本地生成的签名密钥，**模块签名与设备不匹配**。
3. BL 锁定 + `ro.oem_unlock_supported=0`，**无合法刷入路径**。
4. 产物为**未压缩 Image**，需按设备 boot header v4 / 4K 页 / 原 ramdisk 重新打包；仅作为编译验证与 ABI 分析交付，**未上机验证**。

## 复现

1. Fork 本仓库，Actions → "Build GKI 5.10.236 kernel for Droidspaces" → Run workflow。
2. 完成后从 Artifacts 下载 `gki-5.10.236-droidspaces`：含 `Image`、`System.map`、`.config`、`Image.sha256`、`config-diff.txt`、`build.log`。
3. 本地打包（需 `unpack_bootimg`、`mkbootimg`、`avbtool`）：以 `backup/boot_a.img` 解出的 ramdisk/cmdline 为准，`--header_version 4 --pagesize 4096`。

所有原始备份与检查记录保留在构建机的 `/home/lopinnn/kernel-work/`。
