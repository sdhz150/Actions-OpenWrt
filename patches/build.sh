#!/bin/sh
# Build honk-core for one OpenWrt architecture. Called from Build/Compile in the
# package Makefile, so every input arrives as an environment variable:
#
#   HONK_SRC            build directory holding the checked out sources
#   HONK_VERSION        package version (0.1.0_beta7)
#   HONK_GIT_TAG        upstream release tag the sources come from
#                       (v0.1.0-beta.7); honk's build script embeds this
#   HONK_ARCH_PACKAGES  arch_packages of the target, e.g. aarch64_cortex-a76
#   OPENWRT_CC          OpenWrt cross gcc (TARGET_CROSS + gcc)
#   OPENWRT_CXX         OpenWrt cross g++
#
# The binary has the full feature set: the crate defaults (clash-api, jemalloc,
# rprx) plus ebpf and native-ui. native-ui embeds the doona dashboard pinned in
# .github/ci/pins.env; ci/fetch-doona.sh downloads that release archive and
# verifies its SHA-256, so the frontend is never compiled here.
#
# Cargo, rustc and rustup have to be on PATH, with the toolchains pinned in
# rust-toolchain.toml and crates/honk-ebpf/rust-toolchain.toml installed, plus
# the prebuilt bpf-linker. The environment is prepared by the workflow.
set -eu

cd "${HONK_SRC:?HONK_SRC is not set}"

version="${HONK_VERSION:?HONK_VERSION is not set}"
tag="${HONK_GIT_TAG:?HONK_GIT_TAG is not set}"
cc="${OPENWRT_CC:?OPENWRT_CC is not set}"
cxx="${OPENWRT_CXX:?OPENWRT_CXX is not set}"

case "${HONK_ARCH_PACKAGES:?HONK_ARCH_PACKAGES is not set}" in
  x86_64)   target=x86_64-unknown-linux-musl ;;
  aarch64*) target=aarch64-unknown-linux-musl ;;
  *)
    echo "honk: unsupported OpenWrt architecture '${HONK_ARCH_PACKAGES}'" >&2
    exit 1
    ;;
esac

# OpenWrt's build system exports flags for autotools style packages; the Rust
# crates and CMake derive their own flags from the compiler wrappers below
unset CFLAGS CPPFLAGS CXXFLAGS LDFLAGS RUSTFLAGS CARGO_ENCODED_RUSTFLAGS

echo "honk: building ${version} from tag ${tag} for ${HONK_ARCH_PACKAGES} (${target})"
echo "honk: C compiler ${cc}"
echo "honk: C++ compiler ${cxx}"

# ---------------------------------------------------------------------------
# 1. Compiler wrappers
# ---------------------------------------------------------------------------
BIN_DIR="${HONK_SRC}/.ccwrap"
mkdir -p "${BIN_DIR}"
cat > "${BIN_DIR}/openwrt-cc" <<'WRAPPER'
#!/bin/sh
case "${0##*/}" in
  *cxx*) cc="${OPENWRT_CXX}" ;;
  *)     cc="${OPENWRT_CC}" ;;
esac
if [ -z "${cc}" ]; then
  echo "${0##*/}: OPENWRT_CC / OPENWRT_CXX is not set" >&2
  exit 1
fi
skip_next=0
kept=""
for arg in "$@"; do
  if [ "${skip_next}" = 1 ]; then
    skip_next=0
    continue
  fi
  case "${arg}" in
    --target=*) ;;
    -target|--target) skip_next=1 ;;
    *) kept="${kept}
${arg}" ;;
  esac
done
# shellcheck disable=SC2086
exec "${cc}" $(printf '%s' "${kept}" | tail -n +2)
WRAPPER
chmod +x "${BIN_DIR}/openwrt-cc"
ln -sf openwrt-cc "${BIN_DIR}/openwrt-cxx"

target_lower="$(printf '%s' "${target}" | tr '-' '_')"
target_upper="$(printf '%s' "${target}" | tr 'a-z-' 'A-Z_')"

# ---------------------------------------------------------------------------
# 2. bindgen must see the target headers, not the build host's glibc
# ---------------------------------------------------------------------------
bindgen_args="--target=${target%%-*}-linux-musl"
include_list="$("${cxx}" -E -x c++ -v /dev/null 2>&1 \
  | sed -n '/#include <...> search starts here:/,/End of search list./p' \
  | tail -n +2 | head -n -1 | sed 's/^[[:space:]]*//')"
while IFS= read -r inc; do
  if [ -n "${inc}" ]; then
    bindgen_args="${bindgen_args} -isystem ${inc}"
  fi
done <<EOF
${include_list}
EOF

# ---------------------------------------------------------------------------
# 3. The embedded dashboard (native-ui)
# ---------------------------------------------------------------------------
if [ ! -f "ci/fetch-doona.sh" ]; then
  echo "honk: ci/fetch-doona.sh is missing, native-ui cannot be built" >&2
  exit 1
fi
HONK_DOONA_DIR="$(bash ci/fetch-doona.sh "${HONK_SRC}/.doona")"
export HONK_DOONA_DIR
if [ ! -f "${HONK_DOONA_DIR}/index.html" ]; then
  echo "honk: ${HONK_DOONA_DIR} has no index.html" >&2
  exit 1
fi
echo "honk: embedding the doona UI from ${HONK_DOONA_DIR}"

# ---------------------------------------------------------------------------
# 4. honk-core
# ---------------------------------------------------------------------------
echo "honk: building honk-core"

# ===== 诊断 + 就地保证 musl std（编译期同上下文，防 E0463）=====
echo "=== honk build.sh rust probe ==="
echo "PATH=$PATH"
echo "RUSTUP_HOME=${RUSTUP_HOME:-<unset>} CARGO_HOME=${CARGO_HOME:-<unset>} HOME=${HOME:-<unset>}"
# 保证 rustup shim 优先于系统 apt 版 rustc/cargo
export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:$PATH"
hash -r 2>/dev/null || true
echo "which rustc: $(command -v rustc || echo MISSING)"
echo "which cargo: $(command -v cargo || echo MISSING)"
echo "which rustup: $(command -v rustup || echo MISSING)"
echo "active rustc: $(rustc --version 2>&1 || true)"
echo "active sysroot: $(rustc --print sysroot 2>&1 || true)"
echo "rustlib dir:"; ls -la "$(rustc --print sysroot 2>/dev/null)/lib/rustlib/" 2>&1 || true
echo "musl libdir:"; ls -la "$(rustc --print sysroot 2>/dev/null)/lib/rustlib/${target}/lib" 2>&1 | head -20 || true
if command -v rustup >/dev/null 2>&1; then
  echo "honk: ensuring musl std on the ACTIVE toolchain (${target})"
  # 不带 --toolchain，按本目录 rust-toolchain.toml 解析出的生效链补装
  rustup target add "${target}" || echo "honk: WARN rustup target add ${target} failed"
  echo "after add, rustlib:"; ls -la "$(rustc --print sysroot 2>/dev/null)/lib/rustlib/" 2>&1 || true
else
  echo "honk: FATAL rustup not visible to build.sh; cannot guarantee musl std" >&2
  if [ ! -d "$(rustc --print sysroot 2>/dev/null)/lib/rustlib/${target}" ]; then
    echo "honk: musl std MISSING and rustup unavailable -> E0463 inevitable" >&2
    exit 1
  fi
fi
# ===== 就地保证结束 =====

env \
  "CC_${target_lower}=${BIN_DIR}/openwrt-cc" \
  "CXX_${target_lower}=${BIN_DIR}/openwrt-cxx" \
  "CARGO_TARGET_${target_upper}_LINKER=${BIN_DIR}/openwrt-cc" \
  "CARGO_TARGET_${target_upper}_RUSTFLAGS=-C link-self-contained=no -C target-feature=-crt-static" \
  "BINDGEN_EXTRA_CLANG_ARGS=${bindgen_args}" \
  "GITHUB_REF=refs/tags/${tag}" \
  cargo build --release -p honk-core --features ebpf,native-ui --target "${target}"

binary="target/${target}/release/honk-core"
if [ ! -f "${binary}" ]; then
  echo "honk: ${binary} was not produced" >&2
  exit 1
fi

if ! grep -aq "${tag}" "${binary}"; then
  echo "honk: ${binary} does not embed the expected version ${tag}" >&2
  exit 1
fi
echo "honk: ${binary} embeds version ${tag}"

if ! grep -aq 'index.html' "${binary}"; then
  echo "honk: ${binary} does not contain the embedded doona UI" >&2
  exit 1
fi
echo "honk: ${binary} contains the embedded doona UI"

if readelf -l "${binary}" | grep -q 'program interpreter'; then
  interpreter="$(readelf -l "${binary}" \
    | sed -n 's/.*program interpreter: *\([^]]*\)\].*/\1/p' | head -n1)"
  echo "honk: dynamic loader ${interpreter}"
  case "${interpreter}" in
    /lib/ld-musl-*) ;;
    *)
      echo "honk: ${interpreter} is not the OpenWrt musl loader" >&2
      exit 1
      ;;
  esac
fi

if readelf -d "${binary}" | grep -q NEEDED; then
  readelf -d "${binary}" | grep NEEDED
  if readelf -d "${binary}" | grep -q 'libsystemd'; then
    echo "honk: honk-core links against libsystemd, which OpenWrt does not have" >&2
    exit 1
  fi
  unexpected="$(readelf -d "${binary}" | grep NEEDED \
    | grep -Ev 'libc\.so|libgcc_s\.so|libstdc\+\+\.so' || true)"
  if [ -n "${unexpected}" ]; then
    echo "honk: honk-core needs libraries besides libc and the C++ runtime:" >&2
    echo "${unexpected}" >&2
    exit 1
  fi
  echo "honk: only libc, the C++ runtime and the compiler runtime are needed"
else
  echo "honk: honk-core is statically linked"
fi

cp "${binary}" "${HONK_SRC}/honk-core"
