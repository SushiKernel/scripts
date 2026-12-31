# AnyKernel3 Ramdisk Mod Script
# osm0sis @ xda-developers

properties() { '
kernel.string=SushiKernel 6.1 by @whyakari
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
device.name1=fogos
supported.versions=15.0-17.0
'; }

# 1) vendor_boot (modulos + dtb), vendor_dlkm e dtbo
BLOCK=vendor_boot;
IS_SLOT_DEVICE=1;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

. tools/ak3-core.sh;

cp -f $AKHOME/dtb.fogos $AKHOME/dtb;
dump_boot;

MODDIR=$RAMDISK/lib/modules;
[ -d $MODDIR ] || abort "vendor_boot sem lib/modules. Nada foi gravado.";

rm -rf $MODDIR;
mkdir -p $MODDIR;
cp -f $AKHOME/first_stage/* $MODDIR/;
set_perm_recursive 0 0 755 644 $MODDIR;

# write_boot tambem grava vendor_dlkm.img e dtbo.img
write_boot;

# 2) boot (kernel)
BLOCK=boot;
IS_SLOT_DEVICE=1;
reset_ak;
rm -f $AKHOME/dtb;
cp -f $AKHOME/kernel.fogos $AKHOME/Image;

split_boot;
flash_boot;
