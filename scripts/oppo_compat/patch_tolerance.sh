#!/bin/bash
# shellcheck shell=bash
#
# BASH_ENV hook: 让流水线里的 `patch` 在 OP_PATCH_TOLERANT=true 时“打不上就跳过”，
# 而不是让整次构建直接失败。
#
# 为什么需要：
#   .github/actions/build-kernel 里的可选补丁来自 WildKernels/kernel_patches，
#   是针对 OnePlusOSS 源码树写的；OPPO（oppo-source）的 oki 树是同一代 MTK
#   android12-5.10 源码，但不是逐字节相同，个别 hunk 可能对不上。跳过可选项
#   比“编译 0 分钟就退出”更有用。
#
# 安全性：
#   * 只有 config 里写 "patch_tolerant": true 的机型才会启用（默认关闭，
#     OnePlus 设备行为完全不变）。
#   * 被跳过的补丁会在日志里以 ::warning:: 打印补丁名，便于事后核对。
#   * 关键补丁（KernelSU / SUSFS）如果被跳过，后面编译时会因为缺少符号而报错，
#     不会悄悄产出“功能缺失但能刷”的包。
#
# 使用方法（action.yml 的 Set Dir Paths 步骤已自动写入）：
#   echo "BASH_ENV=$GITHUB_WORKSPACE/scripts/oppo_compat/patch_tolerance.sh" >> $GITHUB_ENV

if [ "${OP_PATCH_TOLERANT:-false}" = "true" ] && [ -z "${__OP_PATCH_WRAPPER_LOADED:-}" ]; then
  __OP_PATCH_WRAPPER_LOADED=1
  export __OP_PATCH_WRAPPER_LOADED

  patch() {
    local __tmp __rc __subject
    __tmp="$(mktemp -t oppo-patch.XXXXXX)" || return 1
    cat > "$__tmp"

    __subject="$(sed -n -e 's/^Subject: \[PATCH[^]]*\] //p' -e 's/^diff --git a\/\([^ ]*\).*/\1/p' "$__tmp" | head -n1)"
    [ -n "$__subject" ] || __subject="$(basename "$__tmp")"

    # 1) 能干净应用 → 正常打
    if command patch --dry-run "$@" < "$__tmp" >/dev/null 2>&1; then
      command patch "$@" < "$__tmp"
      __rc=$?
      rm -f "$__tmp"
      return $__rc
    fi

    # 2) 反向能干净应用 → 说明已经打过了，当作成功
    if command patch --dry-run -R "$@" < "$__tmp" >/dev/null 2>&1; then
      echo "::warning::patch already applied, skipping: ${__subject}"
      rm -f "$__tmp"
      return 0
    fi

    # 3) 打不上 → 跳过（容忍模式）
    echo "::warning::patch does not apply on this tree, skipped: ${__subject}"
    rm -f "$__tmp"
    return 0
  }
fi
