const MOD_DIR = "/data/adb/modules/vneid_persist";
const TARGET_FILE = `${MOD_DIR}/target_pkgs.txt`;
const SERVICE_SH = `${MOD_DIR}/service.sh`;
const DEFAULT_PKGS = ["com.vnid", "com.google.android.apps.walletnfcrel"];

let callbackCounter = 0;

function execCmd(cmd, options = {}) {
  return new Promise((resolve, reject) => {
    const cbName = `exec_cb_${Date.now()}_${callbackCounter++}`;
    window[cbName] = (errno, stdout, stderr) => {
      delete window[cbName];
      resolve({ errno, stdout: stdout ?? "", stderr: stderr ?? "" });
    };
    try {
      ksu.exec(cmd, JSON.stringify(options), cbName);
    } catch (err) {
      delete window[cbName];
      reject(err);
    }
  });
}

function toast(msg) {
  if (!msg) return;
  try {
    ksu.toast(String(msg));
  } catch (_) {}
}

async function runShell(cmd) {
  const { errno, stdout, stderr } = await execCmd(cmd);
  if (errno === 0) return stdout;
  toast(`Command failed: ${stderr || cmd}`);
  return null;
}

function listPackagesViaKsu(type) {
  try {
    if (typeof ksu?.listPackages === "function") {
      const raw = ksu.listPackages(type);
      const parsed = typeof raw === "string" ? JSON.parse(raw) : raw;
      if (Array.isArray(parsed)) return parsed;
    }
  } catch (_) {}
  return null;
}

function getPackagesInfoViaKsu(pkgNames) {
  const result = new Map();
  if (typeof ksu?.getPackagesInfo !== "function" || pkgNames.length === 0) {
    return result;
  }
  const CHUNK_SIZE = 150;
  for (let i = 0; i < pkgNames.length; i += CHUNK_SIZE) {
    const chunk = pkgNames.slice(i, i + CHUNK_SIZE);
    try {
      const raw = ksu.getPackagesInfo(JSON.stringify(chunk));
      const list = typeof raw === "string" ? JSON.parse(raw) : raw;
      if (Array.isArray(list)) {
        for (const info of list) {
          if (info?.packageName) {
            result.set(info.packageName, {
              label: info.appLabel || info.packageName,
              isSystem: Boolean(info.isSystem)
            });
          }
        }
      }
    } catch (_) {}
  }
  return result;
}

const appsListEl = document.getElementById("apps-list");
const templateEl = document.getElementById("app-template").content;
const searchInput = document.getElementById("search");
const clearSearchBtn = document.getElementById("btn-clear-search");
const selectedCountEl = document.getElementById("selected-count");
const applyBtn = document.getElementById("apply-btn");
const fabLabel = document.getElementById("fab-label");
const loadingEl = document.getElementById("loading-state");
const emptyEl = document.getElementById("empty-state");
const refreshBtn = document.getElementById("btn-refresh");
const filterChips = [...document.querySelectorAll(".chip[data-filter]")];

let allApps = [];
let selectedSet = new Set();
let activeFilter = "all";
let searchQuery = "";

function updateCounts() {
  const count = selectedSet.size;
  selectedCountEl.textContent = `${count} selected`;
  fabLabel.textContent = count > 0 ? `Apply (${count})` : "Clear all";
}

function getFilteredApps() {
  const q = searchQuery.trim().toLowerCase();
  return allApps
    .filter((app) => {
      if (activeFilter === "selected" && !selectedSet.has(app.pkg)) return false;
      if (activeFilter === "user" && app.isSystem) return false;
      if (activeFilter === "system" && !app.isSystem) return false;
      if (q) {
        return (
          app.label.toLowerCase().includes(q) ||
          app.pkg.toLowerCase().includes(q)
        );
      }
      return true;
    })
    .sort((a, b) => {
      const aSel = selectedSet.has(a.pkg) ? 0 : 1;
      const bSel = selectedSet.has(b.pkg) ? 0 : 1;
      if (aSel !== bSel) return aSel - bSel;
      return a.label.localeCompare(b.label, undefined, { sensitivity: "base" });
    });
}

function renderList() {
  const visible = getFilteredApps();
  appsListEl.textContent = "";
  emptyEl.hidden = visible.length > 0;

  const frag = document.createDocumentFragment();
  for (const app of visible) {
    const node = document.importNode(templateEl, true);
    const card = node.querySelector(".app-card");
    const iconWrap = node.querySelector(".app-icon-wrap");
    const iconImg = node.querySelector(".app-icon");
    const nameEl = node.querySelector(".app-name");
    const sysBadge = node.querySelector(".sys-badge");
    const pkgEl = node.querySelector(".app-pkg");
    const checkbox = node.querySelector(".checkbox");

    const isSelected = selectedSet.has(app.pkg);
    card.classList.toggle("is-selected", isSelected);
    nameEl.textContent = app.label;
    pkgEl.textContent = app.pkg;
    sysBadge.hidden = !app.isSystem;
    checkbox.checked = isSelected;

    iconImg.src = `ksu://icon/${app.pkg}`;
    iconImg.addEventListener("error", () => iconWrap.classList.add("fallback"), { once: true });

    const toggle = (nextState) => {
      if (nextState) selectedSet.add(app.pkg);
      else selectedSet.delete(app.pkg);
      card.classList.toggle("is-selected", nextState);
      updateCounts();
    };

    checkbox.addEventListener("change", () => toggle(checkbox.checked));
    card.addEventListener("click", (e) => {
      if (e.target.closest(".m3-switch")) return;
      checkbox.checked = !checkbox.checked;
      toggle(checkbox.checked);
    });

    frag.appendChild(node);
  }
  appsListEl.appendChild(frag);
}

async function loadApps() {
  loadingEl.hidden = false;
  emptyEl.hidden = true;
  appsListEl.textContent = "";

  const { errno, stdout } = await execCmd(`if [ -f '${TARGET_FILE}' ]; then cat '${TARGET_FILE}'; else echo '__MISSING__'; fi`);
  let initialSelected = DEFAULT_PKGS;
  if (errno === 0 && stdout.trim() !== "__MISSING__") {
    initialSelected = stdout
      .split("\n")
      .map((s) => s.trim())
      .filter((s) => s && !s.startsWith("#"));
  }
  selectedSet = new Set(initialSelected);

  let pkgList = listPackagesViaKsu("all");
  let sysSet = null;

  if (!pkgList) {
    const [allOut, sysOut] = await Promise.all([
      runShell("pm list packages"),
      runShell("pm list packages -s")
    ]);
    pkgList = (allOut || "")
      .split("\n")
      .map((line) => line.replace(/^package:/, "").trim())
      .filter(Boolean);
    sysSet = new Set(
      (sysOut || "")
        .split("\n")
        .map((line) => line.replace(/^package:/, "").trim())
        .filter(Boolean)
    );
  }

  for (const pkg of initialSelected) {
    if (!pkgList.includes(pkg)) pkgList.push(pkg);
  }

  const infoMap = getPackagesInfoViaKsu(pkgList);
  allApps = pkgList.map((pkg) => {
    const info = infoMap.get(pkg);
    return {
      pkg,
      label: info?.label || pkg,
      isSystem: info ? info.isSystem : Boolean(sysSet?.has(pkg))
    };
  });

  loadingEl.hidden = true;
  updateCounts();
  renderList();
}

searchInput.addEventListener("input", () => {
  searchQuery = searchInput.value;
  clearSearchBtn.hidden = searchQuery.length === 0;
  renderList();
});

clearSearchBtn.addEventListener("click", () => {
  searchQuery = "";
  searchInput.value = "";
  clearSearchBtn.hidden = true;
  renderList();
  searchInput.focus();
});

for (const chip of filterChips) {
  chip.addEventListener("click", () => {
    activeFilter = chip.dataset.filter;
    for (const c of filterChips) c.classList.toggle("active", c === chip);
    renderList();
  });
}

refreshBtn.addEventListener("click", () => loadApps());

applyBtn.addEventListener("click", async () => {
  applyBtn.disabled = true;
  try {
    const lines = [...selectedSet].sort().join("\n");
    const safeLines = lines.replaceAll("'", "'\\''");
    const writeCmd = lines.length > 0
      ? `printf '%s\\n' '${safeLines}' > '${TARGET_FILE}'`
      : `: > '${TARGET_FILE}'`;
    const ok = await runShell(`${writeCmd} && sh '${SERVICE_SH}' whiteouts`);
    if (ok !== null) {
      toast(selectedSet.size > 0
        ? `Applied VFS whiteouts for ${selectedSet.size} apps`
        : "Cleared target_pkgs.txt");
    }
  } finally {
    applyBtn.disabled = false;
  }
});

loadApps();
