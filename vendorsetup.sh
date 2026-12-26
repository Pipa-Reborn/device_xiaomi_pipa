#!/bin/bash

# ──────────────────────────────────────────────────────────────
#  ENVIRONMENT SETUP | DEVICE: PIPA
# ──────────────────────────────────────────────────────────────

# 🎨 Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
WHITE='\033[1;37m'
BOLD='\033[1m'
NC='\033[0m' # No Color

# ⚙️ Configuration
KERNEL_PLATFORM="kernel/platform/kernel-6.18"
KERNEL_COMMON_BRANCH="android17-6.18-2026-12"
KERNELSU_VERSION="v3.3.2"
ROOT_DIR=$(pwd)

# 🛠️ Helper Functions
info()    { echo -e "${BLUE}${BOLD} [INFO] ${NC} $1"; }
success() { echo -e "${GREEN}${BOLD} [DONE] ${NC} $1"; }
warn()    { echo -e "${YELLOW}${BOLD} [WARN] ${NC} $1"; }
error()   { echo -e "${RED}${BOLD} [ERR]  ${NC} $1"; }

clone_repo() {
    local url=$1
    local branch=$2
    local target=$3
    local type=$4

    if [[ "$type" == "fresh" ]]; then
        if [ -d "$target" ]; then
            rm -rf "$target"
        fi
        info "Cloning ${BOLD}$target${NC} (Fresh)..."
    else
        if [ -d "$target" ]; then
            warn "${BOLD}$target${NC} already exists. Skipping."
            return 0
        fi
        info "Cloning ${BOLD}$target${NC}..."
    fi

    git clone --depth=2 "$url" -b "$branch" "$target" -q

    if [ $? -eq 0 ]; then
        success "Successfully cloned $target"
    else
        error "Failed to clone $target"
        return 1
    fi
}

setup_kernel_platform() {
    local manifest=".repo/local_manifests/kernel-6.18.xml"

    if [ ! -f "$manifest" ]; then
        mkdir -p "$(dirname "$manifest")"
        cat > "$manifest" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<manifest>
  <include name="manifests/snippets/kernel-6.18.xml" />
  <!-- vendor/qcom/sm8250 needs net/mac80211/nan.c, which 2026-06 does not have -->
  <extend-project name="kernel/common" path="$KERNEL_PLATFORM/common" revision="$KERNEL_COMMON_BRANCH" />
</manifest>
EOF
        success "Added $manifest"
    fi

    if [ ! -d "$KERNEL_PLATFORM/common" ]; then
        error "$KERNEL_PLATFORM is not synced yet: run 'repo sync', then source build/envsetup.sh again"
    fi
}

apply_patch() {
    local name=$1
    local patch_path=$2
    local target_dir=$3
    local tmp_patch="/tmp/temp_patch.$$"

    info "Processing patch: ${BOLD}$name${NC}..."

    if [ ! -f "$patch_path" ]; then
        error "Patch file not found: $patch_path"
        return 1
    fi

    local current_dir=$(pwd)
    cd "$target_dir" || { error "Could not enter $target_dir"; return 1; }

    # Clean CRLF (Windows) line endings
    tr -d '\r' < "$patch_path" > "$tmp_patch"

    if git apply --check "$tmp_patch" >/dev/null 2>&1; then
        if git apply "$tmp_patch" >/dev/null 2>&1; then
            git add .
            git commit -m "Apply $name" -q || true
            success "$name applied and committed successfully."
        else
            warn "Failed to apply $name cleanly. Resetting..."
            git reset --hard HEAD >/dev/null 2>&1
            git clean -fd >/dev/null 2>&1
        fi
    else
        warn "$name seems to be already applied or has conflicts."
    fi

    rm -f "$tmp_patch"
    cd "$current_dir" || return
}

setup_firmware() {
    local target_dir="vendor/xiaomi/pipa"
    local fw_url="https://github.com/MufasaXz/vendor_xiaomi_pipa/releases/download/OS2/OS2.0.19.0.UMZCNXM-pipa.zip"
    local tmp_zip="/tmp/OS2.0.19.0.UMZCNXM-pipa.zip"
    local tmp_extract="/tmp/pipa_fw_extract"

    echo -e "${BOLD}──────────────────────────────────────────────────────────────${NC}"
    if [ -d "$target_dir/radio" ] && [ "$FORCE_FIRMWARE" != "true" ]; then
        warn "${BOLD}$target_dir/radio${NC} already exists. Skipping (FORCE_FIRMWARE=true to download again)."
        return 0
    fi
    info "Setting up Firmware (Radio)..."

    # Ensure target dir exists (it should have been cloned by now)
    mkdir -p "$target_dir"
    
    # Clean old files
    if [ -d "$target_dir/radio" ]; then
        rm -rf "$target_dir/radio"
    fi
    rm -rf "$tmp_extract" "$tmp_zip"

    # Download
    if command -v curl >/dev/null; then
        curl -L -o "$tmp_zip" "$fw_url" --progress-bar || { error "Download failed"; return 1; }
    elif command -v wget >/dev/null; then
        wget -q --show-progress -O "$tmp_zip" "$fw_url" || { error "Download failed"; return 1; }
    else
        error "No download tool (curl/wget) found!"
        return 1
    fi

    # Extract
    mkdir -p "$tmp_extract"
    info "Extracting firmware..."
    if command -v unzip >/dev/null; then
        unzip -q -o "$tmp_zip" -d "$tmp_extract"
    elif command -v bsdtar >/dev/null; then
        bsdtar -xf "$tmp_zip" -C "$tmp_extract"
    else
        error "No unzip tool found!"
        rm -f "$tmp_zip"
        return 1
    fi

    # Move Radio Folder
    local radio_src
    radio_src=$(find "$tmp_extract" -type d -name radio -print -quit)

    if [ -n "$radio_src" ]; then
        mv "$radio_src" "$target_dir/"
        success "Firmware radio moved to $target_dir/radio"
    else
        error "Radio folder not found in the downloaded zip!"
    fi

    # Cleanup
    rm -f "$tmp_zip"
    rm -rf "$tmp_extract"
}

# ──────────────────────────────────────────────────────────────
# 🚀 MAIN EXECUTION FLOW
# ──────────────────────────────────────────────────────────────

# STEP 1: CLONE ALL REPOSITORIES FIRST
echo -e "${BOLD}>>> 1. CLONING ALL REPOSITORIES${NC}"

# Kernel platform (GKI 6.18, built with Kleaf)
setup_kernel_platform
clone_repo "https://github.com/Pipa-Reborn/kernel_qcom_sm8250" "6.18" "$KERNEL_PLATFORM/vendor/qcom/sm8250"
clone_repo "https://github.com/Pipa-Reborn/kernel_qcom_sm8250-modules" "6.18" "$KERNEL_PLATFORM/vendor/qcom/sm8250-modules"
clone_repo "https://github.com/Pipa-Reborn/kernel_qcom_sm8250-devicetrees" "6.18" "$KERNEL_PLATFORM/vendor/qcom/sm8250-devicetrees"
# Root, built into the kernel image. repo sync has to create common first.
if [ -d "$KERNEL_PLATFORM/common/drivers" ]; then
    clone_repo "https://github.com/tiann/KernelSU" "$KERNELSU_VERSION" "$KERNEL_PLATFORM/common/drivers/kernelsu"
fi

# QCOM HALs for kona on a GKI kernel
clone_repo "https://github.com/StudioKeys-Dumps/hardware_qcom-caf_sm8250-6.12_display" "xylobium-6.12" "hardware/qcom-caf/sm8250-6.12/display"
clone_repo "https://github.com/LineageOS/android_hardware_qcom_audio" "lineage-24.0-caf-sm8250" "hardware/qcom-caf/sm8250-6.12/audio"
clone_repo "https://github.com/LineageOS/android_hardware_qcom_media" "lineage-24.0-caf-sm8250" "hardware/qcom-caf/sm8250-6.12/media"
ln -sfn ../common/os_pickup_qssi.bp hardware/qcom-caf/sm8250-6.12/Android.bp

# Dependencies
clone_repo "https://github.com/Pipa-Reborn/device_xiaomi_sm8250-common" "6.18" "device/xiaomi/sm8250-common"
clone_repo "https://github.com/Pipa-Reborn/vendor_xiaomi_sm8250-common" "6.18" "vendor/xiaomi/sm8250-common"
clone_repo "https://github.com/Pipa-Reborn/vendor_xiaomi_pipa" "6.18" "vendor/xiaomi/pipa"
clone_repo "https://github.com/sd870/hardware_xiaomi.git" "dolby-standalone" "hardware/xiaomi"
clone_repo "https://github.com/Pipa-Reborn/hardware_dolby" "6.18" "hardware/dolby"
clone_repo "https://github.com/MufasaXz/device_xiaomi_camera.git" "lineage-23.2" "device/xiaomi/camera"
clone_repo "https://github.com/MufasaXz/vendor_xiaomi_camera.git" "lineage-23.2" "vendor/xiaomi/camera"
echo -e "${GREEN}${BOLD}✔ All repositories cloned successfully.${NC}"


# STEP 2: APPLY PATCHES (Only runs after cloning is done)
echo -e "\n${BOLD}>>> 2. APPLYING PATCHES${NC}"
DEVICE_PATH="device/xiaomi/pipa"
mkdir -p "$DEVICE_PATH/patches"
mkdir -p "$DEVICE_PATH/source-patches"

apply_patch "Tablet FWB Patch" "$ROOT_DIR/$DEVICE_PATH/patches/tablet-fwb.patch" "frameworks/base"


# Platform changes for the 6.18 kernel
for p in \
    "$KERNEL_PLATFORM/common:kernelsu" \
    "$KERNEL_PLATFORM/common/drivers/kernelsu:kernelsu-version" \
    "vendor/lineage:kernel-source-dir-dep-root" \
    "hardware/qcom-caf/common:gki-rmnet-data" \
    "hardware/qcom-caf/common:kona-6.18-hals" \
    "hardware/qcom-caf/common:thermal-netlink" \
    "frameworks/av:c2-dmabuf-system-secure" \
    "frameworks/av:c2-store-mapper" \
    "system/vold:f2fs-quota"; do
    apply_patch "${p##*:}" "$ROOT_DIR/$DEVICE_PATH/source-patches/6.18/${p##*:}.patch" "${p%%:*}"
done

# STEP 3: SETUP FIRMWARE (Only runs after cloning and patching)
echo -e "\n${BOLD}>>> 3. SETUP FIRMWARE${NC}"
setup_firmware


# FINAL: BUILD TIME BANNER
echo -e ""
echo -e "${WHITE}  ____        _ _     _   _______ _                 ${NC}"
echo -e "${WHITE} |  _ \      (_) |   | | |__   __(_)                ${NC}"
echo -e "${WHITE} | |_) |_   _ _| | __| |    | |   _ _ __ ___   ___  ${NC}"
echo -e "${WHITE} |  _ <| | | | | |/ _\` |    | |  | | '_ \` _ \ / _ \ ${NC}"
echo -e "${WHITE} | |_) | |_| | | | (_| |    | |  | | | | | | |  __/ ${NC}"
echo -e "${WHITE} |____/ \__,_|_|_|\__,_|    |_|  |_|_| |_| |_|\___| ${NC}"
echo -e "${WHITE}                                       .            ${NC}"
echo -e ""
