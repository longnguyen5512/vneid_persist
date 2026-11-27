#!/system/bin/sh
MODDIR=${0%/*}
B=/data/adb/ksu/bin/ksu_susfs
R=/data/adb/ksu/bin/resetprop
LOG="$MODDIR/last.log"

clean_props() {
  getprop | sed -n 's/^ 0\?\s*\[\([^]]*\)\]: .*/\1/p; s/^\[\([^]]*\)\]: .*/\1/p' | grep -iE 'lineage|adb_root' | while read -r p; do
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
}

apply_open_redirects() {
  FAKE_DIR=/data/adb/brene/fake_files
  mkdir -p "$FAKE_DIR"
  r=0
  for f in \
    /system_ext/etc/permissions/Updater.xml \
    $(find /system /system_ext /vendor /product \( -iname '*sepolicy.cil' -o -iname '*file_contexts' \) 2>/dev/null)
  do
    [ -f "$f" ] || continue
    dst="$FAKE_DIR/$(basename "$f")"
    [ -f "$dst" ] || : > "$dst"
    /data/adb/ksu/bin/busybox chmod --reference="$f" "$dst" 2>/dev/null || chmod 0644 "$dst"
    /data/adb/ksu/bin/busybox chown --reference="$f" "$dst" 2>/dev/null || chown 0:0 "$dst"
    /data/adb/ksu/bin/busybox chcon --reference="$f" "$dst" 2>/dev/null || true
    $B add_open_redirect "$f" "$dst" 3 >/dev/null 2>&1 && r=$((r+1))
  done
}

watch_props() {
  setsid sh "$MODDIR/prop_watch.sh" </dev/null >/dev/null 2>&1 &
}

run_once() {
  until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 2; done
  echo "run $(date)" > "$LOG"
  [ -f "$MODDIR/post-fs-data.sh" ] && sh "$MODDIR/post-fs-data.sh"
  clean_props
  n=0; m=0; l=0
  for p in \
    /system/addon.d \
    /system/etc/init/atrace_userdebug.rc \
    /system/etc/init/init-debug.rc \
    /system/etc/init/bootstat-debug.rc \
    /vendor/etc/init/qmipriod.debug.rc \
    /system/etc/gps_debug.conf \
    $(find /system /system_ext /product /vendor /odm -iname '*lineage*' 2>/dev/null) \
    $(find /data/resource-cache -maxdepth 1 -iname '*lineage*' 2>/dev/null)
  do
    [ -e "$p" ] || continue
    $B add_sus_map "$p" >/dev/null 2>&1 && m=$((m+1))
    case "$p" in
      */org.lineageos.platform-res.apk|*/LineageResUnicorn.apk|*/LineageResXiaomi.apk)
        # Keep Zygote-inherited overlay/framework APKs openable during AppZygote ForkCommon ReopenOrDetach
        continue
        ;;
    esac
    $B add_sus_path "$p" >/dev/null 2>&1 && n=$((n+1))
    $B add_sus_path_loop "$p" >/dev/null 2>&1 && l=$((l+1))
  done
  echo "sus_path: $n, sus_map: $m, sus_path_loop: $l (excluded 3 zygote-inherited APKs from sus_path)" >> "$LOG"
  apply_open_redirects
  echo "open_redirect: $r (sepolicy.cil + file_contexts + Updater.xml)" >> "$LOG"
  sleep 20
  clean_props
  apply_open_redirects
  echo "done $(date) (event-driven prop_watch.sh v2.5 launched)" >> "$LOG"
  watch_props
}

if [ "$1" = "now" ]; then run_once; else (run_once >/dev/null 2>&1 &); fi
