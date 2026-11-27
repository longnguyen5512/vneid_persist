#!/system/bin/sh
# Action: xoa cache ket qua kiem tra cu cua VNeID (BShield). Giu dang nhap/sinh trac (SKS_*).
D=/data/data/com.vnid
run() {
  am force-stop com.vnid
  rm -f $D/files/cmwoawp.ogg $D/files/xwoccmwldwasxm.dat
  rm -rf $D/cache/* $D/app_webview/*
}
echo "VNeID: dang xoa cache kiem tra cu..."
if [ -d $D ]; then run; else nsenter -t 1 -m -- sh -c "am force-stop com.vnid; rm -f $D/files/cmwoawp.ogg $D/files/xwoccmwldwasxm.dat; rm -rf $D/cache/* $D/app_webview/*"; fi
N=0
[ -e $D/files/cmwoawp.ogg ] && N=1
[ -e $D/files/xwoccmwldwasxm.dat ] && N=1
if [ $N = 0 ]; then echo "OK: da xoa 2 file verdict + cache + webview."; else echo "LOI: file verdict con ton tai"; fi
echo "Giu nguyen: SKS_* (dang nhap, sinh trac)."
echo "Gio mo lai VNeID de kiem tra moi."
