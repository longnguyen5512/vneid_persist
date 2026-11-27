#!/system/bin/sh
MODDIR=${0%/*}
B=/data/adb/ksu/bin/ksu_susfs
[ -x "$B" ] || B=/data/adb/ksu/bin/susfs
R=/data/adb/ksu/bin/resetprop
RP="$MODDIR/bin/resetprop-rs"
[ -f "$RP" ] && chmod 755 "$RP" 2>/dev/null
LOG="$MODDIR/last.log"

# Don sach cac prop lo dau hieu custom ROM (lineage/adb_root/test-keys) va trang thai ADB
clean_props() {
  getprop | sed -n 's/^ 0\?\s*\[\([^]]*\)\]: .*/\1/p; s/^\[\([^]]*\)\]: .*/\1/p' | grep -iE 'lineage|adb_root' | while read -r p; do
    case "$p" in init.svc.adb_root) continue ;; esac
    if [ -x "$RP" ]; then
      "$RP" --nuke "$p" 2>/dev/null || $R -d "$p" 2>/dev/null
    else
      $R -d "$p" 2>/dev/null
    fi
  done
  if [ -x "$RP" ]; then
    "$RP" --nuke service.adb.root 2>/dev/null || $R -d service.adb.root 2>/dev/null
  else
    $R -d service.adb.root 2>/dev/null
  fi
  # Gia lap trang thai daemon ADB da dung de qua mat kiem tra BShield
  $R -n init.svc.adb_root "" 2>/dev/null
  $R -n init.svc.adbd "stopped" 2>/dev/null
  for t in ro.build.type ro.bootimage.build.type ro.odm.build.type ro.product.build.type ro.system.build.type ro.system_dlkm.build.type ro.system_ext.build.type ro.vendor.build.type ro.vendor_dlkm.build.type; do
    $R -n "$t" user
  done
  for t in ro.build.tags ro.system.build.tags ro.vendor.build.tags ro.product.build.tags ro.odm.build.tags ro.system_ext.build.tags ro.bootimage.build.tags ro.vendor_dlkm.build.tags ro.system_dlkm.build.tags; do
    $R -n "$t" release-keys
  done
  # Doi test-keys -> release-keys trong display.id nhung giu nguyen ma build con lai
  display_id="$(getprop ro.build.display.id)"
  case "$display_id" in
    *test-keys*)
      $R -n ro.build.display.id "$(printf '%s' "$display_id" | sed 's/test-keys/release-keys/g')"
      ;;
  esac
  $R -n ro.build.keys release-keys
  if [ -x "$RP" ]; then
    "$RP" --compact >/dev/null 2>&1 || true
  else
    $R -c >/dev/null 2>&1 || true
  fi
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

# An toan bo file *lineage*/*crdroid*/addon.d chi rieng cho UID cac app nhay cam qua VFS whiteout
# (khong anh huong AppZygote hay system_server nhu sus_path toan cuc).
apply_vfs_whiteouts() {
  VFS_CMD=""
  VFS_NAME=""
  # Uu tien NoMount; neu khong co thi fallback sang Hybrid Mount VFS (hm1)
  for nm in /data/adb/modules/nomount/bin/nm /data/adb/ksu/bin/nm; do
    if [ -x "$nm" ] && "$nm" version >/dev/null 2>&1; then
      VFS_CMD="$nm"
      VFS_NAME="nomount"
      break
    fi
  done
  if [ -z "$VFS_CMD" ]; then
    for hm in /data/adb/modules/hybrid_mount/hybrid-mount /data/adb/ksu/bin/hybrid-mount; do
      if [ -x "$hm" ] && "$hm" vfs version >/dev/null 2>&1 && "$hm" vfs rule list >/dev/null 2>&1; then
        VFS_CMD="$hm vfs"
        VFS_NAME="hybridmount"
        break
      fi
    done
  fi
  [ -n "$VFS_CMD" ] || return 0

  # Doc danh sach package tu target_pkgs.txt (neu chua co thi khoi tao mac dinh VNeID + Google Wallet)
  if [ ! -f "$MODDIR/target_pkgs.txt" ]; then
    printf '%s\n' "com.vnid" "com.google.android.apps.walletnfcrel" > "$MODDIR/target_pkgs.txt"
  fi
  pkgs=$(grep -vE '^[[:space:]]*(#|$)' "$MODDIR/target_pkgs.txt" | tr '\n' ' ')
  [ -n "$pkgs" ] || return 0

  pkg_list=$(cmd package list packages -U 2>/dev/null)
  uid_list=""
  for pkg in $pkgs; do
    app_uid=$(printf '%s\n' "$pkg_list" | sed -n "s/^package:$pkg uid://p")
    [ -n "$app_uid" ] && uid_list="$uid_list $app_uid"
  done
  [ -z "$uid_list" ] && return 0

  vfs_w=0
  expose=$(find /system /product /system_ext /vendor \
    \( -iname '*lineage*' -o -iname '*crdroid*' \) \
    -prune -print 2>/dev/null)
  [ -e /system/addon.d ] && expose="/system/addon.d
$expose"

  # Dung heredoc thay vi pipe de bien dem vfs_w khong bi mat trong subshell
  for uid in $uid_list; do
    while IFS= read -r file; do
      [ -n "$file" ] && $VFS_CMD rule add --whiteout "$file" --uid "$uid" >/dev/null 2>&1 && vfs_w=$((vfs_w+1))
    done <<EOF
$expose
EOF
  done
  echo "vfs_whiteout ($VFS_NAME): $vfs_w rules, uids=[$uid_list]" >> "$LOG"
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
    $(find /system /system_ext /product /vendor /odm \( -iname '*lineage*' -o -iname '*crdroid*' \) 2>/dev/null) \
    $(find /data/resource-cache -maxdepth 1 \( -iname '*lineage*' -o -iname '*crdroid*' \) 2>/dev/null)
  do
    [ -e "$p" ] || continue
    $B add_sus_map "$p" >/dev/null 2>&1 && m=$((m+1))
    case "$p" in
      */framework/*|*/overlay/*|*-res.apk|*/app/*|*/priv-app/*|*idmap*|/data/resource-cache/*|*/org.lineageos.platform-res.apk|*/LineageResUnicorn.apk|*/LineageResXiaomi.apk)
        # Keep Zygote-inherited overlay/framework APKs and system apps openable by their own UID
        continue
        ;;
    esac
    $B add_sus_path "$p" >/dev/null 2>&1 && n=$((n+1))
    $B add_sus_path_loop "$p" >/dev/null 2>&1 && l=$((l+1))
  done
  echo "sus_path: $n, sus_map: $m, sus_path_loop: $l (excluded zygote-inherited APKs from sus_path)" >> "$LOG"
  apply_open_redirects
  apply_vfs_whiteouts
  echo "open_redirect: $r (sepolicy.cil + file_contexts + Updater.xml)" >> "$LOG"
  sleep 20
  clean_props
  apply_open_redirects
  echo "done $(date) (event-driven prop_watch.sh v2.8 launched)" >> "$LOG"
  watch_props
}

case "$1" in
  whiteouts) apply_vfs_whiteouts ;;
  now) run_once ;;
  *) (run_once >/dev/null 2>&1 &) ;;
esac
