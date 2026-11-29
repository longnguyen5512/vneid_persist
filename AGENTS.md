# AGENTS.md

This file provides guidance to Antigravity and other AI coding agents when working with code in this repository.

## Overview

`vneid_persist` is a KernelSU-Next module made of plain shell scripts plus a WebUI, with no build step. It hides custom-ROM traces (`lineage`, `crdroid`, `adb_root`) from sensitive apps such as VNeID (`com.vnid`) and Google Wallet. It is one component of the Pixel 5 (`redfin`, Android 17) stack in `../pixel5-root-suite/`. The repo root **is** the module root. To package it, zip the tracked files: `module.prop`, `*.sh`, `bin/`, `webroot/`. There is no `customize.sh`.

There are no tests. Verify on a device by checking `/data/adb/modules/vneid_persist/last.log` and running `getprop | grep -i lineage`. To iterate without rebooting, run `sh service.sh now` (full pass) or `sh service.sh whiteouts` (VFS whiteouts only) as root.

## Execution flow

- **`post-fs-data.sh`** runs early. It deletes `lineage`/`adb_root` props and forces `ro.*build.type=user`, `*build.tags=release-keys`, `test-keys`→`release-keys` in `ro.build.display.id`, and `init.svc.adbd=stopped`. It uses KSU's `/data/adb/ksu/bin/resetprop`.
- **`service.sh`** dispatches on `$1`: no argument means a detached background `run_once`, `now` means a foreground `run_once`, and `whiteouts` runs only `apply_vfs_whiteouts`. `run_once` does the following in order:
  1. Waits for `sys.boot_completed`.
  2. Re-runs `post-fs-data.sh` and `clean_props`.
  3. Applies SUSFS rules over `find`-discovered `*lineage*`/`*crdroid*` paths. Every path gets `add_sus_map`. Only non-excluded paths also get `add_sus_path` and `add_sus_path_loop`.
  4. Runs `apply_open_redirects` and `apply_vfs_whiteouts`.
  5. Repeats the prop cleanup after 20 s.
  6. Launches `prop_watch.sh` with `setsid`.
- **`prop_watch.sh`** is a long-running daemon. It kills any previous instance through `*.pid` files and `pkill`. It runs one `bin/resetprop-rs --wait <prop>` loop per `sys.lineage_settings_{system,secure,global}_version`, which blocks on a futex with zero polling, and nukes the prop as soon as it reappears (`--nuke`, falling back to `--hexpatch-delete` / `resetprop -d`). It also keeps read-only FDs open with `busybox tail -n 0 -f` on `*sepolicy.cil`, `*file_contexts`, and `Updater.xml`, so their inodes, and with them the SUSFS `open_redirect` entries, are not evicted. The redirect targets live in `/data/adb/brene/fake_files/`, so this part depends on **BRENE** being installed.
- **`apply_vfs_whiteouts`** looks for the NoMount CLI (`nm`) first and falls back to Hybrid Mount (`hybrid-mount vfs`). For each package in `target_pkgs.txt` it adds per-UID `--whiteout` rules over `*lineage*`, `*crdroid*`, and `/system/addon.d`. `target_pkgs.txt` is created on device with default contents `com.vnid` and Wallet, and is not in git.
- **`webroot/`** is a vanilla JS Material 3 UI. It uses the KernelSU JS bridge (`ksu.exec`, `ksu.listPackages`, `ksu.getPackagesInfo`) to edit `target_pkgs.txt` and then calls `service.sh whiteouts`.
- **`action.sh`** force-stops `com.vnid` and clears its cached verdict and webview data while keeping the `SKS_*` login/biometric data.

The SUSFS binary is auto-detected as `/data/adb/ksu/bin/ksu_susfs` or `/data/adb/ksu/bin/susfs`.

## Invariants

- Scripts run under Android `/system/bin/sh` (mksh), so write POSIX sh with no bashisms.
- **Never** apply `sus_path` or `sus_path_loop` to `*/framework/*`, `*/overlay/*`, `*-res.apk`, `*/app/*`, `*/priv-app/*`, `*idmap*`, `/data/resource-cache/*`, or the Lineage resource APKs listed in the `case` in `service.sh`. Use `sus_map` only for those, or `AppZygote` and system apps crash.
- Never write `ro.build.fingerprint`. It must keep matching `Build.FINGERPRINT`, alongside BRENE.
- When bumping the version, update `module.prop` (`version` and `versionCode`). Note that the version strings in the log messages inside `service.sh` and `prop_watch.sh` lag behind `module.prop`.
