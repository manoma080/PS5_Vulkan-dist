#!/usr/bin/env bash
set -euo pipefail

TAG=${1:?Usage: scripts/build_dist.sh <tag>}
ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
WORK_DIR="$ROOT_DIR/work"
DIST_DIR="$ROOT_DIR/dist"
PKG_NAME="ps5-vulkan-radv"
STAGE_DIR="$DIST_DIR/$PKG_NAME"
TARBALL="$DIST_DIR/${PKG_NAME}-${TAG}.tar.xz"

VULKAN_REPO="${PS5_VULKAN_REPO:-https://github.com/mihawk-99/PS5_Vulkan.git}"
MESA_REPO="${PS5_MESA_REPO:-https://github.com/mihawk-99/PS5_Mesa.git}"
SDK_REPO="${PS5_SDK_REPO:-https://github.com/mihawk-99/PS5_PayloadSDK.git}"
VULKAN_REF="${PS5_VULKAN_REF:-main}"

mkdir -p "$WORK_DIR" "$DIST_DIR"

clone_or_update() {
    local url=$1 dest=$2
    if [[ ! -d "$dest/.git" ]]; then
        git clone --filter=blob:none "$url" "$dest"
    else
        git -C "$dest" fetch --prune origin
    fi
}

echo "==> Fetching upstream repositories..."
clone_or_update "$VULKAN_REPO" "$WORK_DIR/PS5_Vulkan"
git -C "$WORK_DIR/PS5_Vulkan" checkout --detach "origin/$VULKAN_REF" 2>/dev/null || \
    git -C "$WORK_DIR/PS5_Vulkan" checkout --detach "$VULKAN_REF"
VULKAN_REV=$(git -C "$WORK_DIR/PS5_Vulkan" rev-parse HEAD)

MESA_REV=$(grep -E '^mesa_revision=' "$WORK_DIR/PS5_Vulkan/tools/build-radv.sh" | sed -E 's/.*:-([0-9a-f]+)\}.*/\1/')
SDK_REV=$(grep -E '^sdk_revision=' "$WORK_DIR/PS5_Vulkan/tools/setup-native-dependencies.sh" | cut -d= -f2)
[[ $MESA_REV =~ ^[0-9a-f]{40}$ ]] || { echo "Failed to parse mesa_revision: $MESA_REV" >&2; exit 2; }
[[ $SDK_REV =~ ^[0-9a-f]{40}$ ]] || { echo "Failed to parse sdk_revision: $SDK_REV" >&2; exit 2; }

echo "==> Upstream pins: PS5_Vulkan=${VULKAN_REV:0:12} PS5_Mesa=${MESA_REV:0:12} PS5_PayloadSDK=${SDK_REV:0:12}"

clone_or_update "$MESA_REPO" "$WORK_DIR/PS5_Mesa"
if ! git -C "$WORK_DIR/PS5_Mesa" cat-file -e "${MESA_REV}^{commit}" 2>/dev/null; then
    git -C "$WORK_DIR/PS5_Mesa" fetch --depth 1 origin "$MESA_REV"
fi

clone_or_update "$SDK_REPO" "$WORK_DIR/PS5_PayloadSDK"
if ! git -C "$WORK_DIR/PS5_PayloadSDK" cat-file -e "${SDK_REV}^{commit}" 2>/dev/null; then
    git -C "$WORK_DIR/PS5_PayloadSDK" fetch --depth 1 origin "$SDK_REV"
fi

echo "==> Setting up PS5_PayloadSDK & native dependencies..."
bash "$WORK_DIR/PS5_Vulkan/tools/setup-native-dependencies.sh"

echo "==> Building RADV (release)..."
bash "$WORK_DIR/PS5_Vulkan/tools/build-radv.sh" release

RADV_INSTALL="$WORK_DIR/PS5_Vulkan/.deps/native/radv-release"
SDK_DIR="$WORK_DIR/PS5_Vulkan/.deps/native/ps5-payload-sdk"
RADV_ARCHIVE="$RADV_INSTALL/lib/libvulkan_radeon.ps5.a"
PLATFORM_ARCHIVE="$SDK_DIR/target/lib/libps5platform.a"

[[ -f "$RADV_ARCHIVE" ]] || { echo "Missing $RADV_ARCHIVE" >&2; exit 2; }
[[ -f "$PLATFORM_ARCHIVE" ]] || { echo "Missing $PLATFORM_ARCHIVE" >&2; exit 2; }

echo "==> Localizing radv-local.o..."
LOC_DIR="$WORK_DIR/localize"
mkdir -p "$LOC_DIR"
ld.lld-18 -m elf_x86_64 -r --whole-archive "$RADV_ARCHIVE" -o "$LOC_DIR/radv-whole.o"
llvm-nm-18 -u "$LOC_DIR/radv-whole.o" | awk '$1 == "w" { print ".globl " $2 "\n.set " $2 ", 0" }' > "$LOC_DIR/weak0.s"
"$SDK_DIR/bin/prospero-clang" -c "$LOC_DIR/weak0.s" -o "$LOC_DIR/weak0.o"
ld.lld-18 -m elf_x86_64 -r "$LOC_DIR/radv-whole.o" "$LOC_DIR/weak0.o" -o "$LOC_DIR/radv-whole2.o"
printf '%s\n' vk_icdGetInstanceProcAddr vk_icdNegotiateLoaderICDInterfaceVersion vk_icdGetPhysicalDeviceProcAddr > "$LOC_DIR/keep.txt"
llvm-objcopy-18 --strip-debug --keep-global-symbols="$LOC_DIR/keep.txt" "$LOC_DIR/radv-whole2.o" "$LOC_DIR/radv-local.o"
rm -f "$LOC_DIR/radv-whole.o" "$LOC_DIR/radv-whole2.o"

echo "==> Staging distribution archive..."
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR/lib" "$STAGE_DIR/include"
cp -f "$RADV_ARCHIVE" "$STAGE_DIR/lib/libvulkan_radeon.ps5.a"
cp -f "$LOC_DIR/radv-local.o" "$STAGE_DIR/lib/radv-local.o"
cp -f "$PLATFORM_ARCHIVE" "$STAGE_DIR/lib/libps5platform.a"
cp -r "$RADV_INSTALL/include/vulkan" "$STAGE_DIR/include/vulkan"
if [[ -d "$RADV_INSTALL/include/vk_video" ]]; then
    cp -r "$RADV_INSTALL/include/vk_video" "$STAGE_DIR/include/vk_video"
fi
cp -r "$SDK_DIR/target/include/ps5platform" "$STAGE_DIR/include/ps5platform"
cp -f "$WORK_DIR/PS5_Vulkan/LICENSE" "$STAGE_DIR/LICENSE"
git -C "$WORK_DIR/PS5_Mesa" show "${MESA_REV}:licenses/MIT" > "$STAGE_DIR/LICENSE.Mesa" 2>/dev/null || \
    cp -f "$WORK_DIR/PS5_Vulkan/NOTICE.md" "$STAGE_DIR/NOTICE.PS5_Vulkan.md"

cat > "$STAGE_DIR/PROVENANCE.txt" <<PROV
release: $TAG
PS5_Vulkan: $VULKAN_REV
PS5_Mesa: $MESA_REV
PS5_PayloadSDK: $SDK_REV
libvulkan_radeon.ps5.a sha256: $(sha256sum "$STAGE_DIR/lib/libvulkan_radeon.ps5.a" | cut -d' ' -f1)
radv-local.o sha256: $(sha256sum "$STAGE_DIR/lib/radv-local.o" | cut -d' ' -f1)
libps5platform.a sha256: $(sha256sum "$STAGE_DIR/lib/libps5platform.a" | cut -d' ' -f1)
PROV
cp -f "$STAGE_DIR/PROVENANCE.txt" "$DIST_DIR/PROVENANCE.txt"

tar -C "$DIST_DIR" -cJf "$TARBALL" "$PKG_NAME"
(cd "$DIST_DIR" && sha256sum "$(basename "$TARBALL")" > "$(basename "$TARBALL").sha256")

cat > "$DIST_DIR/RELEASE_NOTES.md" <<NOTES
Prebuilt PS5 RADV (Mesa 26.2) + \`libps5platform.a\` distribution.

### Upstream Revisions
- \`mihawk-99/PS5_Vulkan\`: \`${VULKAN_REV}\`
- \`mihawk-99/PS5_Mesa\`: \`${MESA_REV}\`
- \`mihawk-99/PS5_PayloadSDK\`: \`${SDK_REV}\`

### SHA-256 Checksums
\`\`\`
$(cat "${TARBALL}.sha256")
\`\`\`

<details>
<summary>PROVENANCE.txt</summary>

\`\`\`
$(cat "$DIST_DIR/PROVENANCE.txt")
\`\`\`

</details>
NOTES

ls -lh "$TARBALL" "${TARBALL}.sha256"
