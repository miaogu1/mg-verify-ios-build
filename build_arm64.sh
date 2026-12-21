#!/usr/bin/env bash
# ============================================================
# cookieweb_app 一键重建脚本（仅 arm64-v8a）
# 用法：bash build_arm64.sh
# 说明：只打包 64 位 arm64，剔除 armeabi-v7a(32位) / x86 / x86_64，
#       产物更小且与真机兼容。产物输出到 build/app/outputs/flutter-apk/
# ============================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# 1. 加载构建环境（YLML 依赖目录）
ENV_SH="$(cd "$SCRIPT_DIR" && find /workspace/YLML -maxdepth 1 -name env.sh 2>/dev/null | head -1)"
if [ -n "$ENV_SH" ]; then
  echo ">>> 加载构建环境: $ENV_SH"
  # shellcheck disable=SC1090
  source "$ENV_SH"
else
  echo "!!! 未找到 YLML/env.sh，尝试使用系统环境构建"
fi

# 2. 清理旧任务：结束残留 Gradle 守护进程 / 构建进程，避免占用内存拖慢打包
echo ">>> 清理旧构建任务与守护进程 ..."
pkill -f "gradle" 2>/dev/null || true
pkill -f "GradleDaemon" 2>/dev/null || true
pkill -f "assembleRelease" 2>/dev/null || true
sleep 2

# 3. 静态检查
echo ">>> flutter analyze ..."
flutter analyze lib 2>&1 | tail -5 || true

# 4. 仅打包 arm64-v8a（Flutter 3.47 需用 --target-platform 才能只注入 arm64 引擎库）
echo ">>> 打包 release APK（仅 arm64-v8a，Gradle 堆 4GB）..."
flutter build apk --release --target-platform android-arm64

APK="build/app/outputs/flutter-apk/app-release.apk"
echo ""
echo "============================================"
echo " 构建完成: $SCRIPT_DIR/$APK"
echo " 大小: $(du -h "$APK" | cut -f1)"
echo " 包含 ABI:"
unzip -l "$APK" | grep -E "lib/.*\.so" | awk '{print $4}' | sed 's|/[^/]*$||' | sort -u
echo "============================================"
