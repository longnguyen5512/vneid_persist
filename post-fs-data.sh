#!/system/bin/sh
R=/data/adb/ksu/bin/resetprop
getprop | sed -n 's/^\[\([^]]*\)\]: .*/\1/p' | grep -iE 'lineage|adb_root' | while read -r p; do
  $R -d "$p" 2>/dev/null
done
$R -d service.adb.root 2>/dev/null
$R -n init.svc.adb_root "" 2>/dev/null
$R -n init.svc.adbd "stopped" 2>/dev/null
for t in ro.build.type ro.bootimage.build.type ro.odm.build.type ro.product.build.type ro.system.build.type ro.system_dlkm.build.type ro.system_ext.build.type ro.vendor.build.type ro.vendor_dlkm.build.type; do
  $R -n "$t" user
done
for t in ro.build.tags ro.system.build.tags ro.vendor.build.tags ro.product.build.tags ro.odm.build.tags ro.system_ext.build.tags ro.bootimage.build.tags ro.vendor_dlkm.build.tags ro.system_dlkm.build.tags; do
  $R -n "$t" release-keys
done
display_id="$(getprop ro.build.display.id)"
case "$display_id" in
  *test-keys*)
    $R -n ro.build.display.id "$(printf '%s' "$display_id" | sed 's/test-keys/release-keys/g')"
    ;;
esac
$R -n ro.build.keys release-keys
