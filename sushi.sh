#!/bin/bash
# SushiKernel - malmo, kernel 6.1 (Image + modulos + dtb + dtbo)
# Uso: WORKSPACE=~/aya-kernel ./sushi.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKSPACE="${WORKSPACE:-$HOME/aya-kernel}"
JOBS="${JOBS:-$(nproc)}"
AK3="$SCRIPT_DIR/AnyKernel3"
ZIPNAME="$SCRIPT_DIR/Sushi-6.1-$(date +%Y%m%d-%H%M)-malmo.zip"

mkdir -p "$WORKSPACE"
cd "$WORKSPACE"
if [ ! -d .repo ]; then
    repo init --depth=1 -u https://github.com/SushiKernel/kernel_manifest.git -b seventeen
fi
repo sync -c -j8
./build/setup.sh
# BakaSU (root) embutido no kernel
BAKASU_REF="${BAKASU_REF:-main}"
(
    cd development/kernel
    curl -LSsf https://raw.githubusercontent.com/Baka-SU/BakaSU/main/kernel/setup.sh | bash -s -- "$BAKASU_REF"
    CFG=arch/arm64/configs/vendor/ext_config/moto-blair-malmo.config
    grep -qx 'CONFIG_KSU=y' "$CFG" || printf '\nCONFIG_KSU=y\n' >> "$CFG"
)
./build.sh MALMO --jobs "$JOBS" 2>&1 | tee "$SCRIPT_DIR/moe.log"

grep -qx 'CONFIG_KSU=y' "$WORKSPACE/out/kernel/.config" || { echo "ERRO: build saiu sem CONFIG_KSU"; exit 1; }

IMAGE="$WORKSPACE/prebuilt/MALMO/6.1/Image"
[ -f "$IMAGE" ] || { echo "ERRO: $IMAGE nao encontrado"; exit 1; }

P="$WORKSPACE/prebuilt/MALMO/6.1"
rm -rf "$AK3"
git clone -q --depth=1 -b malmo https://github.com/MoeKernel/AnyKernel3 "$AK3"
rm -rf "$AK3/.git" "$AK3/modules" "$AK3/vendor_ramdisk"
rm -f "$AK3/place-modules.sh" "$AK3/no-load.txt" "$AK3/modules-load-recovery.txt"

# cp "$SCRIPT_DIR/anykernel.sh" "$AK3/anykernel.sh"

# nomes provisorios: o anykernel.sh renomeia na hora certa
cp "$IMAGE" "$AK3/kernel.malmo"
dtbs=("$P"/dtb/*.dtb)
[ "${#dtbs[@]}" -eq 1 ] || { echo "ERRO: esperado exatamente 1 dtb"; exit 1; }
cp "$P/dtbo.img" "$AK3/dtbo.img"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

# gera modules.dep/alias/softdep com o prefixo usado no aparelho
# $1=pasta com .ko  $2=destino  $3=prefixo
make_modules_dir() {
    local rel="$STAGE/dep/lib/modules/6.1.0"
    rm -rf "$STAGE/dep"; mkdir -p "$rel" "$2"
    cp "$1"/*.ko "$rel/"
    depmod -b "$STAGE/dep" 6.1.0
    cp "$rel"/*.ko "$rel/modules.alias" "$rel/modules.softdep" "$2/"
    awk -v p="$3/" '{ sub(/:$/, ": "); n = split($0, a, " "); sub(/:$/, "", a[1]);
        line = p a[1] ":"; for (i = 2; i <= n; i++) line = line " " p a[i]; print line }' \
        "$rel/modules.dep" > "$2/modules.dep"
}

# primeiro estagio (vendor_boot)
make_modules_dir "$P/modules" "$AK3/first_stage" /lib/modules
cp "$P/modules.load.vendor_boot" "$AK3/first_stage/modules.load"
cp "$P/modules.load.recovery" "$AK3/first_stage/modules.load.recovery"
cp "$P/modules.blocklist.recovery" "$AK3/first_stage/modules.blocklist"

# vendor_boot: parte do vendor_boot da ROM instalada no malmo
VENDOR_BOOT_URL="${VENDOR_BOOT_URL:-https://ayakaui-download-proxy.ayakaui.workers.dev/d/seventeen/malmo/vendor_boot.img}"
curl -fL --retry 3 -o "$STAGE/vendor_boot.img" "$VENDOR_BOOT_URL"
sha256sum "$STAGE/vendor_boot.img"
python3 "$SCRIPT_DIR/repack_vendor_boot.py" "$STAGE/vendor_boot.img" \
    "$AK3/first_stage" "${dtbs[0]}" "$AK3/vendor_boot.img"
rm -rf "$AK3/first_stage"

# vendor_dlkm
DLKM="$STAGE/vendor_dlkm"
mkdir -p "$DLKM/etc"
make_modules_dir "$P/vendor_modules" "$DLKM/lib/modules" /vendor/lib/modules
cp "$P/modules.load.vendor" "$DLKM/lib/modules/modules.load"
cp "$P/modules.blocklist" "$DLKM/lib/modules/modules.blocklist"
echo '/vendor_dlkm(/.*)? u:object_r:vendor_file:s0' > "$STAGE/file_contexts"
mkfs.erofs -zlz4hc --mount-point=/vendor_dlkm --file-contexts="$STAGE/file_contexts" \
    --all-root "$AK3/vendor_dlkm.img" "$DLKM"

# system_dlkm (modulos GKI, precisam ser do mesmo build do Image)
SDLKM="$STAGE/system_dlkm"
mkdir -p "$SDLKM/lib/modules"
cp -r "$P/system_dlkm/." "$SDLKM/lib/modules/"
echo '/system_dlkm(/.*)? u:object_r:system_dlkm_file:s0' > "$STAGE/file_contexts_system"
mkfs.erofs -zlz4hc --mount-point=/system_dlkm --file-contexts="$STAGE/file_contexts_system" \
    --all-root "$AK3/system_dlkm.img" "$SDLKM"

cd "$AK3"
zip -r9 "$ZIPNAME" . -x README.md '*placeholder'
echo "Zip: $ZIPNAME"
