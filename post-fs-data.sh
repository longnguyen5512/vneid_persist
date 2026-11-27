#!/system/bin/sh
R=/data/adb/ksu/bin/resetprop
getprop | sed -n 's/^\[\([^]]*\)\]: .*/\1/p' | grep -iE 'lineage|adb_root' | while read -r p; do
  $R -d "$p" 2>/dev/null
done
$R -d service.adb.root 2>/dev/null
$R -n ro.build.flavor unicorn-user
for t in ro.build.type ro.bootimage.build.type ro.odm.build.type ro.product.build.type ro.system.build.type ro.system_dlkm.build.type ro.system_ext.build.type ro.vendor.build.type ro.vendor_dlkm.build.type; do
  $R -n "$t" user
done
for t in ro.build.tags ro.system.build.tags ro.vendor.build.tags ro.product.build.tags ro.odm.build.tags ro.system_ext.build.tags ro.bootimage.build.tags ro.vendor_dlkm.build.tags ro.system_dlkm.build.tags; do
  $R -n "$t" release-keys
done
$R -n ro.build.keys release-keys
FP=$(grep -m1 '^ro.product.build.fingerprint=' /product/etc/build.prop 2>/dev/null | cut -d= -f2-)
[ -z "$FP" ] && FP="Xiaomi/unicorn/unicorn:15/AQ3A.250226.002/OS3.0.4.0.VLECNXM:user/release-keys"
DESC=$(grep -m1 '^ro.build.description=' /product/etc/build.prop 2>/dev/null | cut -d= -f2-)
[ -z "$DESC" ] && DESC="unicorn-user 15 AQ3A.250226.002 OS3.0.4.0.VLECNXM release-keys"
for fp in ro.build.fingerprint ro.system.build.fingerprint ro.vendor.build.fingerprint ro.bootimage.build.fingerprint ro.product.build.fingerprint ro.odm.build.fingerprint ro.system_ext.build.fingerprint ro.vendor_dlkm.build.fingerprint ro.system_dlkm.build.fingerprint; do
  $R -n "$fp" "$FP"
done
$R -n ro.build.description "$DESC"
