#!/bin/bash
#
# Copyright (c) 2019-2020 P3TERX <https://p3terx.com>
#
# This is free software, licensed under the MIT License.
# See /LICENSE for more information.
#
# https://github.com/P3TERX/Actions-OpenWrt
# File name: diy-part2.sh
# Description: OpenWrt DIY script part 2 (After Update feeds)
#

set -u

CFG_GEN="package/base-files/files/bin/config_generate"

apply_cn_ntp_tz() {
  [[ -f "$CFG_GEN" ]] || return 0
  sed -i "s/timezone='GMT0'/timezone='CST-8'/g" "$CFG_GEN"
  sed -i "s/timezone='UTC'/timezone='CST-8'/g" "$CFG_GEN"
  sed -i "s/zonename='UTC'/zonename='Asia\/Shanghai'/g" "$CFG_GEN"
  if ! grep -q "zonename='Asia/Shanghai'" "$CFG_GEN"; then
    sed -i "/set system.@system\[-1\].timezone='CST-8'/a \ \t\tset system.@system[-1].zonename='Asia/Shanghai'" "$CFG_GEN"
  fi
  sed -i "s/0.openwrt.pool.ntp.org/ntp.aliyun.com/g" "$CFG_GEN"
  sed -i "s/1.openwrt.pool.ntp.org/time1.cloud.tencent.com/g" "$CFG_GEN"
  sed -i "s/2.openwrt.pool.ntp.org/time.ustc.edu.cn/g" "$CFG_GEN"
  sed -i "s/3.openwrt.pool.ntp.org/cn.pool.ntp.org/g" "$CFG_GEN"
}

# 1. Modify default IP, timezone and NTP servers
if [[ "${REPO_URL:-}" == *"immortalwrt"* || "${REPO_URL:-}" == *"coolsnowwolf"* ]]; then
  [[ -f "$CFG_GEN" ]] && sed -i 's/192.168.1.1/192.168.2.1/g' "$CFG_GEN"
  echo "diy-part2: 分支 1 (immortalwrt/lede) 设置完成"
elif [[ "${REPO_URL:-}" == *"x-wrt"* ]]; then
  [[ -f "$CFG_GEN" ]] && sed -i 's/192.168.15.1/192.168.2.1/g' "$CFG_GEN"
  apply_cn_ntp_tz
  echo "diy-part2: 分支 2 (x-wrt) 设置完成"
elif [[ "${REPO_URL:-}" == *"openwrt"* && ( "${REPO_BRANCH:-}" == "openwrt-25.12" || "${REPO_BRANCH:-}" == "main" || "${REPO_BRANCH:-}" == "v25.12.5" ) ]]; then
  [[ -f "$CFG_GEN" ]] && sed -i 's/192.168.1.1/192.168.2.1/g' "$CFG_GEN"
  apply_cn_ntp_tz
  echo "diy-part2: 分支 3 (openwrt 25.12/main) 设置完成"
else
  [[ -f "$CFG_GEN" ]] && sed -i 's/192.168.1.1/192.168.2.1/g' "$CFG_GEN"
  apply_cn_ntp_tz
  echo "diy-part2: 分支 4 (default) 设置完成"
fi

# --------------添加编译日期----------------
# 2. 添加编译日期与 CACHE_TRADEMARK（插在 openwrt-x86-64 后、-generic 前）
IMAGE_MK="./include/image.mk"
if [[ -f "$IMAGE_MK" ]] && ! grep -q "BUILD_DATE_PREFIX" "$IMAGE_MK"; then
  VARIANT_TAG="${CACHE_TRADEMARK}"
  python3 - "$IMAGE_MK" "$VARIANT_TAG" <<'PY'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
tag = sys.argv[2]
text = path.read_text(encoding="utf-8")

old = "IMG_PREFIX:=$(VERSION_DIST_SANITIZED)-$(IMG_PREFIX_VERNUM)$(IMG_PREFIX_VERCODE)$(IMG_PREFIX_EXTRA)$(BOARD)-$(SUBTARGET)"
if old not in text:
    raise SystemExit("未匹配到目标 IMG_PREFIX 行")

new = (
    "BUILD_DATE_PREFIX := $(shell date +%F)\n"
    f"IMG_PREFIX:=$(BUILD_DATE_PREFIX)-$(VERSION_DIST_SANITIZED)-$(IMG_PREFIX_VERNUM)"
    f"$(IMG_PREFIX_VERCODE)$(IMG_PREFIX_EXTRA)$(BOARD)-$(SUBTARGET)-{tag}"
)
path.write_text(text.replace(old, new, 1), encoding="utf-8")
PY
  echo "diy-part2: 已向 include/image.mk 注入 BUILD_DATE_PREFIX 与 ${VARIANT_TAG}"
fi
# --------------添加编译日期结束----------------

# --------------honk----------------
# 3. honk / Rust / bpf-linker 工具链准备
if [[ "${CACHE_TRADEMARK:-}" == "dae" ]]; then
  (
    set -euo pipefail
    src="package/dae-packages/honk/src"
    [[ -d "$src" ]] || { echo "honk: 未找到 $src，跳过" >&2; exit 0; }

    stable="$(python3 -c 'import sys, tomllib; print(tomllib.load(open(sys.argv[1], "rb"))["toolchain"]["channel"])' "$src/rust-toolchain.toml")"
    nightly="$(python3 -c 'import sys, tomllib; print(tomllib.load(open(sys.argv[1], "rb"))["toolchain"]["channel"])' "$src/crates/honk-ebpf/rust-toolchain.toml")"

    rustup toolchain install "$stable" --profile minimal --component rustfmt,clippy
    rustup default "$stable"
    rustup target add --toolchain "$stable" x86_64-unknown-linux-musl
    rustup toolchain install "$nightly" --profile minimal --component rust-src,llvm-tools

    bin_dir="${CARGO_HOME:-$HOME/.cargo}/bin"
    mkdir -p "$bin_dir"
    if [[ -f "$src/.github/ci/pins.env" ]]; then
      # shellcheck disable=SC1091
      source "$src/.github/ci/pins.env"
      if [[ -n "${BPF_LINKER_VERSION:-}" ]]; then
        curl -fLsS "https://github.com/aya-rs/bpf-linker/releases/download/v${BPF_LINKER_VERSION}/bpf-linker-x86_64-unknown-linux-musl.tar.zst" \
          | tar --zstd -xf - -C "$bin_dir"
        echo "honk: 已安装 bpf-linker v${BPF_LINKER_VERSION} 到 $bin_dir"
      fi
    fi

    if [[ -n "${GITHUB_PATH:-}" ]]; then
      printf '%s\n' "$bin_dir" >> "$GITHUB_PATH"
    fi

    build_sh="package/dae-packages/honk/build.sh"
    if [[ -f "$build_sh" ]]; then
      if ! grep -q 'rustup target add "${target}"' "$build_sh"; then
        sed -i '/^echo "honk: building honk-core"$/a\
  export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:$PATH"\
  hash -r 2>/dev/null || true\
  rustup target add "${target}"' "$build_sh"
        echo "honk: 已修改 $build_sh"
      else
        echo "honk: $build_sh 已包含 rustup target add，跳过"
      fi
    else
      echo "honk: 未找到 $build_sh" >&2
    fi
  )
  export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:$PATH"
fi
# --------------honk结束----------------

# 4. BBR / BBR3 补丁与 sysctl
set_kconfig() {
  local file="$1" key="$2" val="$3"
  [[ -f "$file" ]] || return 0
  sed -i "/^# ${key} is not set$/d; /^${key}=/d" "$file"
  if [[ "$val" == "n" ]]; then
    printf '# %s is not set\n' "$key" >> "$file"
  else
    printf '%s=%s\n' "$key" "$val" >> "$file"
  fi
}

if [[ "${CACHE_TRADEMARK:-}" != *"AC2100-helloworld"* ]]; then
  GENERIC_CFG=$(ls target/linux/generic/config-[0-9]* 2>/dev/null | sort -V | tail -n 1 || true)
  KVER="${GENERIC_CFG##*-}"
  PATCH_SRC="${GITHUB_WORKSPACE:-$PWD}/patches/900-bbr3.patch"

  if [[ -n "$KVER" && -f "$PATCH_SRC" ]]; then
    mkdir -p "target/linux/generic/hack-${KVER}"
    cp "$PATCH_SRC" "target/linux/generic/hack-${KVER}/"
    echo "✅ 已复制 BBR3 补丁到 target/linux/generic/hack-${KVER}/"
  else
    echo "⚠️ 未找到 900-bbr3.patch 或无法识别内核版本"
  fi

  if [[ "${REPO_URL:-}" != *"x-wrt"* ]]; then
    mkdir -p package/base-files/files/etc/sysctl.d
    SYSCTL="package/base-files/files/etc/sysctl.d/99-bbr3.conf"; touch "$SYSCTL"
    if [[ -f "$SYSCTL" ]]; then
      grep -q '^net.core.default_qdisc=' "$SYSCTL" || echo 'net.core.default_qdisc=fq' >> "$SYSCTL"
      grep -q '^net.ipv4.tcp_congestion_control=' "$SYSCTL" || echo 'net.ipv4.tcp_congestion_control=bbr3' >> "$SYSCTL"
    fi
  fi

  if [[ -n "$GENERIC_CFG" ]]; then
    set_kconfig "$GENERIC_CFG" "CONFIG_NET_SCH_FQ" "y"
    set_kconfig "$GENERIC_CFG" "CONFIG_TCP_CONG_BBR" "n"
    set_kconfig "$GENERIC_CFG" "CONFIG_TCP_CONG_BBR3" "y"
    set_kconfig "$GENERIC_CFG" "CONFIG_DEFAULT_CUBIC" "n"
    set_kconfig "$GENERIC_CFG" "CONFIG_DEFAULT_BBR3" "y"
    echo "✅ 已更新 ${GENERIC_CFG} 的 FQ/BBR3 配置"
  fi
fi

# 5. x86 USB 网卡驱动
X86_CFG=$(ls target/linux/x86/config-[0-9]* 2>/dev/null | sort -V | tail -n 1 || true)
if [[ -n "$X86_CFG" ]]; then
  set_kconfig "$X86_CFG" "CONFIG_USB_NET_DRIVERS" "y"
  set_kconfig "$X86_CFG" "CONFIG_USB_RTL8152" "y"
  echo "✅ 已更新 ${X86_CFG} 的 USB 网卡配置"
fi
