#!/bin/bash
# 在 GitHub Actions runner 上构建 AOSP GKI 5.10.236 (android12-5.10.236_r00)
# 应用 Droidspaces kABI 补丁 + 最小 config，产出未压缩 Image 与 System.map
set -euo pipefail
SRC=$GITHUB_WORKSPACE/kernel/common
OUT=$GITHUB_WORKSPACE/out
mkdir -p "$OUT"

cd "$SRC"
echo "=== kernel HEAD ==="
git rev-parse HEAD

# 1) kABI 补丁：把 SYSVIPC/POSIX_MQUEUE 字段移入 Android KABI 预留空间，保持 ABI 不变
patch -p1 < "$GITHUB_WORKSPACE/patches/001.GKI-below-6.12-fix_sysvipc_kabi_6_7_8.patch"
patch -p1 < "$GITHUB_WORKSPACE/patches/002.5.10_or_lower_use_android_abi_padding_for_posix_mqueue.patch"

# 2) 配置：以 gki_defconfig 为基底，按设备实测对齐（无 KASAN，FULL LTO + CFI + SCS）
make O="$OUT" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- LLVM=1 LLVM_IAS=1 LD=ld.lld CC=clang gki_defconfig

S=scripts/config
# 设备实测：CONFIG_KASAN is not set（KASAN 会强制关闭 LTO）
$S --file "$OUT/.config" -d KASAN -d KASAN_HW_TAGS -d KASAN_GENERIC -d KASAN_INLINE -d KASAN_OUTLINE -d KASAN_VMALLOC -d KASAN_STACK
# FULL LTO 在 7GB runner 上链接阶段 OOM；改用 ThinLTO（保留 CFI，内存可控）
# LTO 等级仅影响优化，与 Droidspaces 功能/kABI 结构体布局/符号 CRC 无关
$S --file "$OUT/.config" -d LTO_CLANG_FULL -d LTO_NONE
# clang-14 + ThinLTO 的 CFI kallsyms 生成脚本报 __cfi_jt_start missing，
# 关闭 CFI（编译期安全加固，与 Droidspaces 功能/kABI 布局/符号 CRC 无关）
$S --file "$OUT/.config" -e LTO_CLANG_THIN -d CFI_CLANG -d CFI_CLANG_SHADOW -d SHADOW_CALL_STACK
# 模块签名策略与设备一致（MODULE_SIG_FORCE=y + SHA512）；签名密钥用构建机生成的（HONOR 私钥不可得）
$S --file "$OUT/.config" -e MODULE_SIG -e MODULE_SIG_ALL -e MODULE_SIG_SHA512 -e MODULE_SIG_FORCE -e MODULE_SCMVERSION
$S --file "$OUT/.config" -d MODULE_SIG_SHA1 -d MODULE_SIG_SHA224 -d MODULE_SIG_SHA256 -d MODULE_SIG_SHA384
$S --file "$OUT/.config" --set-str MODULE_SIG_KEY "certs/signing_key.pem"
$S --file "$OUT/.config" --set-str UNUSED_KSYMS_WHITELIST ""
$S --file "$OUT/.config" --set-str SYSTEM_TRUSTED_KEYS ""

# 3) 应用 Droidspaces fragment（ABI-safe 集合；CFS_BANDWIDTH 已在 GKI 默认，CGROUP_PIDS 故意不开）
while read -r line; do
  case "$line" in
    CONFIG_*=y) $S --file "$OUT/.config" -e "${line%%=*}" ;;
    "# CONFIG_"*) key=$(echo "$line" | sed -n 's/^# CONFIG_\(.*\) is not set$/\1/p'); [ -n "$key" ] && $S --file "$OUT/.config" -d "$key" ;;
  esac
done < "$GITHUB_WORKSPACE/config/droidspaces.fragment"

make O="$OUT" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- LLVM=1 LLVM_IAS=1 LD=ld.lld CC=clang olddefconfig

echo "=== 关键配置项 ==="
grep -E '^CONFIG_(SYSVIPC|POSIX_MQUEUE|IPC_NS|PID_NS|DEVTMPFS|USER_NS|MACVLAN|IP6_NF_NAT|LTO_CLANG_FULL|CFI_CLANG|SHADOW_CALL_STACK|MODULE_SIG_FORCE|CGROUP_PIDS)=' "$OUT/.config" || true

# 4) 构建 Image（-j2，ThinLTO 链接内存可控）
make O="$OUT" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- LLVM=1 LLVM_IAS=1 LD=ld.lld CC=clang -j2 Image

echo "=== 产物 ==="
ls -lh "$OUT/arch/arm64/boot/Image" "$OUT/System.map"
sha256sum "$OUT/arch/arm64/boot/Image" | tee "$OUT/Image.sha256"
