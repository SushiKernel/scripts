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

BLOCK=boot;
IS_SLOT_DEVICE=1;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

. tools/ak3-core.sh;

# le o boot antes de gravar qualquer coisa
mv -f $AKHOME/kernel.fogos $AKHOME/Image;
split_boot;

# vendor_boot ja vem montado pelo CI (com o recovery preservado)
flash_generic vendor_boot;
flash_generic vendor_dlkm;
flash_generic dtbo;

flash_boot;
