#!/system/bin/sh
# Action: xoa cache/webview/verdict cu cua cac app trong target_pkgs.txt. Giu dang nhap/sinh trac (shared_prefs, databases, SKS_*).
MODDIR=${0%/*}
LIST_FILE="$MODDIR/target_pkgs.txt"

clear_app_cache() {
  pkg="$1"
  d="/data/data/$pkg"
  cmd="am force-stop --user 0 '$pkg' 2>/dev/null || am force-stop '$pkg' 2>/dev/null || true; rm -rf '$d/cache/'* '$d/code_cache/'* '$d/app_webview/'*"
  if [ "$pkg" = "com.vnid" ]; then
    cmd="$cmd; rm -f '$d/files/cmwoawp.ogg' '$d/files/xwoccmwldwasxm.dat'"
  fi
  if [ -d "$d" ]; then
    sh -c "$cmd"
  elif nsenter -t 1 -m -- test -d "$d" 2>/dev/null; then
    nsenter -t 1 -m -- sh -c "$cmd"
  else
    echo "SKIP: $pkg (khong tim thay thu muc data)"
    return 0
  fi
  echo "OK: da xoa cache/webview cua $pkg (giu nguyen dang nhap/sinh trac)."
}

if [ ! -f "$LIST_FILE" ]; then
  clear_app_cache "com.vnid"
  exit 0
fi

while IFS= read -r pkg || [ -n "$pkg" ]; do
  pkg=$(printf '%s' "$pkg" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  case "$pkg" in
    ""|\#*) continue ;;
  esac
  clear_app_cache "$pkg"
done < "$LIST_FILE"
