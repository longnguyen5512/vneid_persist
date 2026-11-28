# vneid_persist

KernelSU-Next + SuSFS + NoMount/HybridMount module (`v2.9`) for hiding custom ROM (`lineage` / `crdroid` / `adb_root`) traces from sensitive apps (such as VNeID / Google Wallet / banking apps) while keeping `AppZygote` stable across reboots.

## Features

- **Material 3 WebUI (`webroot/`)**:
  - Select any installed app using localized app names (`ksu.getPackagesInfo`), `packageName`, and app icons (`ksu://icon/<pkg>`), with search and `All` / `Selected` / `User` / `System` filters.
  - Saves selections to `target_pkgs.txt` (pre-seeded with `com.vnid` and `com.google.android.apps.walletnfcrel`) and applies VFS whiteouts immediately via `service.sh whiteouts`.

- **Event-driven prop nuker (`prop_watch.sh` + `bin/resetprop-rs`)**:
  - Uses `resetprop-rs --wait` (futex `futex_wait_queue_me`, 0% CPU polling) to watch `sys.lineage_settings_system_version`, `sys.lineage_settings_secure_version`, and `sys.lineage_settings_global_version`, then immediately removes them with `resetprop-rs --nuke` (falls back to `--hexpatch-delete` / `resetprop -d`).
  - Also sweeps `lineage` / `adb_root` properties, sets `init.svc.adb_root=""` and `init.svc.adbd="stopped"`, and normalizes `test-keys` → `release-keys` in `ro.build.display.id` / `ro.build.keys`.
- **VFS per-UID whiteouts (`service.sh`)**:
  - Auto-detects **NoMount** (`nm`) or **Hybrid Mount VFS** (`hybrid-mount vfs`) and applies `rule add --whiteout <path> --uid <uid>` for `com.vnid` and `com.google.android.apps.walletnfcrel` (plus optional packages in `target_pkgs.txt`) across all `*lineage*`, `*crdroid*`, and `/system/addon.d` paths without affecting `AppZygote` or `system_server`.
- **AppZygote-safe SuSFS hiding (`service.sh`)**:
  - Applies `add_sus_map`, `add_sus_path`, and `add_sus_path_loop` to `*lineage*`, `*crdroid*`, and debug init/config files while excluding Zygote-inherited overlay/framework APKs (`org.lineageos.platform-res.apk`, `LineageResUnicorn.apk`, `LineageResXiaomi.apk`) from `sus_path`.
- **VFS-pinned `open_redirect` (`prop_watch.sh`)**:
  - Keeps read-only file descriptors open via `busybox tail -n 0 -f` on `*sepolicy.cil`, `*file_contexts`, and `/system_ext/etc/permissions/Updater.xml` paired with `/data/adb/brene/fake_files/*` so Linux VFS does not evict their `struct inode` (`AS_FLAGS_OPEN_REDIRECT`).
- **Action (`action.sh`)**:
  - Force-stops `com.vnid` and clears cached BShield verdict files (`cmwoawp.ogg`, `xwoccmwldwasxm.dat`), `cache/*`, and `app_webview/*` while preserving login/biometric `SKS_*` data.

## Pixel 5 (`redfin`) Compatibility

- Removed Xiaomi `unicorn` (`unicorn-user` / `ro.build.fingerprint`) overrides from `post-fs-data.sh` and `service.sh` so `ro.build.fingerprint` stays aligned with `Build.FINGERPRINT` alongside **BRENE**.
- Auto-detects `/data/adb/ksu/bin/ksu_susfs` or `/data/adb/ksu/bin/susfs` in `service.sh` and `prop_watch.sh`.
- Excludes `*/framework/*`, `*/overlay/*`, `*-res.apk`, `*idmap*`, and `/data/resource-cache/*` from `sus_path` / `sus_path_loop` (`sus_map` only) to keep `AppZygote` stable.
