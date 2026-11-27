#!/system/bin/sh
# /data/adb/modules/vneid_persist/prop_watch.sh (v2.5)
# 1. Spawns a single lightweight busybox tail -f /dev/null holder keeping read-only FDs open
#    on all open_redirect target + fake files so Linux VFS never evicts their struct inode
#    (preserving AS_FLAGS_OPEN_REDIRECT across drop_caches / days of uptime).
# 2. Event-driven zero-polling watcher using resetprop-rs --wait (blocks in futex_wait_queue_me).

MODDIR=${0%/*}
LOG=$MODDIR/last.log
PIDF=$MODDIR/prop_watch.pid
RP=$MODDIR/bin/resetprop-rs
KSU_RP=/data/adb/ksu/bin/resetprop
SUSFS_BIN=/data/adb/ksu/bin/ksu_susfs
[ -x "$SUSFS_BIN" ] || SUSFS_BIN=/data/adb/ksu/bin/susfs
BB=/data/adb/ksu/bin/busybox
FAKE_DIR=/data/adb/brene/fake_files
[ -f "$RP" ] && chmod 755 "$RP" 2>/dev/null

# Atomic-safe single-instance check (verifies both PID liveness and /proc/<pid>/cmdline)
if [ -f "$PIDF" ]; then
  OLD=$(cat "$PIDF" 2>/dev/null)
  if [ -n "$OLD" ] && [ "$OLD" != "$$" ] && kill -0 "$OLD" 2>/dev/null \
     && tr '\0' ' ' < "/proc/$OLD/cmdline" 2>/dev/null | grep -q "vneid_persist/prop_watch.sh"; then
    exit 0
  fi
fi
echo $$ > "$PIDF"

# Clean any leftover children from a previous run
pkill -f "vneid_persist/bin/resetprop-rs --wait" 2>/dev/null || true
[ -f "$MODDIR/pin_holder.pid" ] && kill "$(cat "$MODDIR/pin_holder.pid" 2>/dev/null)" 2>/dev/null || true
trap 'rm -f "$PIDF"; [ -f "$MODDIR/pin_holder.pid" ] && kill "$(cat "$MODDIR/pin_holder.pid" 2>/dev/null)" 2>/dev/null; rm -f "$MODDIR/pin_holder.pid"; pkill -f "vneid_persist/bin/resetprop-rs --wait" 2>/dev/null; exit 0' INT TERM EXIT

# Build target list, hold all target + fake files open in a single sleeping tail -f, then set open_redirect
mkdir -p "$FAKE_DIR"
set --
pinned=0
for f in \
  /system_ext/etc/permissions/Updater.xml \
  $(find /system /system_ext /vendor /product \( -iname '*sepolicy.cil' -o -iname '*file_contexts' \) 2>/dev/null)
do
  [ -f "$f" ] || continue
  dst="$FAKE_DIR/$(basename "$f")"
  [ -f "$dst" ] || : > "$dst"
  $BB chmod --reference="$f" "$dst" 2>/dev/null || chmod 0644 "$dst"
  $BB chown --reference="$f" "$dst" 2>/dev/null || chown 0:0 "$dst"
  $BB chcon --reference="$f" "$dst" 2>/dev/null || true
  set -- "$@" "$f" "$dst"
done

if [ $# -gt 0 ]; then
  $BB tail -n 0 -f "$@" </dev/null >/dev/null 2>&1 &
  PIN_PID=$!
  echo "$PIN_PID" > "$MODDIR/pin_holder.pid"
  sleep 1
  for f in \
    /system_ext/etc/permissions/Updater.xml \
    $(find /system /system_ext /vendor /product \( -iname '*sepolicy.cil' -o -iname '*file_contexts' \) 2>/dev/null)
  do
    [ -f "$f" ] || continue
    dst="$FAKE_DIR/$(basename "$f")"
    $SUSFS_BIN add_open_redirect "$f" "$dst" 3 >/dev/null 2>&1 && pinned=$((pinned + 1))
  done
  echo "$(date '+%m-%d %H:%M:%S') pinned & open_redirected $pinned files (holder pid=$PIN_PID)" >> "$LOG"
fi

nuke_prop() {
  p="$1"
  if [ -x "$RP" ]; then
    "$RP" --nuke "$p" >/dev/null 2>&1 \
      || "$RP" --hexpatch-delete "$p" >/dev/null 2>&1 \
      || $KSU_RP -d "$p" >/dev/null 2>&1
  else
    $KSU_RP -d "$p" >/dev/null 2>&1
  fi
}

sweep_lineage_props() {
  changed=0
  for p in $(getprop | sed -n 's/^\[\([^]]*\)\]: .*/\1/p' | grep -iE 'lineage|adb_root'); do
    case "$p" in init.svc.adb_root) continue ;; esac
    nuke_prop "$p" && echo "$(date '+%m-%d %H:%M:%S') nuke $p" >> "$LOG" && changed=1
  done
  if [ "$changed" = "1" ]; then
    if [ -x "$RP" ]; then
      "$RP" --compact >/dev/null 2>&1 || true
    else
      $KSU_RP -c >/dev/null 2>&1 || true
    fi
  fi
  [ "$(wc -l < "$LOG" 2>/dev/null || echo 0)" -gt 300 ] && { tail -100 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"; }
}

if [ ! -x "$RP" ]; then
  echo "$(date '+%m-%d %H:%M:%S') prop_watch fallback (no resetprop-rs) pid=$$" >> "$LOG"
  while true; do
    sweep_lineage_props
    sleep 60
  done
fi

echo "$(date '+%m-%d %H:%M:%S') prop_watch v2.5 (inode-pin + futex --wait + --nuke) start pid=$$" >> "$LOG"
sweep_lineage_props

watch_one() {
  target="$1"
  while true; do
    if "$RP" --wait "$target" >/dev/null 2>&1; then
      nuke_prop "$target" && echo "$(date '+%m-%d %H:%M:%S') instant-nuke $target" >> "$LOG"
      sweep_lineage_props
    else
      sleep 60
    fi
  done
}

watch_spoof() {
  target="$1"
  expected="$2"
  while true; do
    cur=$(getprop "$target" 2>/dev/null)
    if [ -n "$cur" ] && [ "$cur" != "$expected" ]; then
      $KSU_RP -n "$target" "$expected" >/dev/null 2>&1
      echo "$(date '+%m-%d %H:%M:%S') spoof $target=$expected (was $cur)" >> "$LOG"
    fi
    "$RP" --wait "$target" >/dev/null 2>&1 || sleep 60
  done
}

watch_one sys.lineage_settings_system_version &
watch_one sys.lineage_settings_secure_version &
watch_one sys.lineage_settings_global_version &
watch_spoof init.svc.adbd stopped &
watch_spoof init.svc_debug_pid.adbd "" &
watch_spoof persist.sys.usb.config mtp &
wait
