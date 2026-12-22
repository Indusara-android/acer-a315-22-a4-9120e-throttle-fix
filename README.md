# Acer Aspire 3 A315-22 (AMD A4-9120e) — 798 MHz Throttle Bypass Guide

Fix the infamous **798 MHz (~0.80 GHz) CPU power-limit lock** on the **Acer Aspire 3 A315-22** (**AMD A4-9120e / Stoney Ridge**, 6W TDP) on **both Windows 11 and Linux**.

> **Tested on:** Acer Aspire A315-22, AMD A4-9120e (2C/2T + Radeon R3 GCN 3), 8 GB RAM, BIOS v1.11, Windows 11 & Linux Mint 22.3 Cinnamon (kernels `6.14.0-29-generic` and `7.0.0-43-generic`).

---

## 1. Root Cause: It's NOT Overheating (and NOT Your OS)

Many A315-22 owners assume the laptop is thermal throttling and waste money on cooling pads. On this model, temperatures during throttling are often only **47–55°C** (well below `k10temp`'s `+70.0°C` limit).

Polling the AMD Family `15h` Model `70h` P-State MSRs live during gaming (*Mafia 2*) proves what is actually happening:

| MSR | Name | Role | Behavior Under Load |
|---|---|---|---|
| `0xC0010061` | `PStateCurLim` | SMU Hardware Limit (read-only) | Steps smoothly `0x30 → 0x31 → 0x32 → 0x33` after ~28s burst |
| `0xC0010062` | `PStateCtl` | OS Requested P-State | Stays `0` (full speed requested by Windows/Linux) |
| `0xC0010063` | `PStateStat` | Active P-State | Follows `0xC0010061` down to `3` (**798 MHz**) |

* Because the CPU cores and Radeon R3 iGPU share a strict **6W STAPM/APM TDP budget**, combined load triggers the on-die **SMU** to step `PStateCurLim` down to **`P3` (`798 MHz`)**. Closing the game immediately releases it back to `0x30`.
* **BIOS check:** Ensure you are at least on Acer BIOS **v1.08+** (ideally **v1.11**, latest), as v1.08 fixed a separate `charger timeout & trigger CPU_Prochot` issue.

---

## 2. Why Common Tools Fail on the A4-9120e

| Tool | Result |
|---|---|
| **ThrottleStop (`MSR 0x1FC` / BD PROCHOT)** | Intel-only; does not exist on AMD Stoney Ridge. |
| **RyzenAdj / Ryzen Controller / `ryzen_smu`** | Zen / Ryzen (Family `17h+`) only. |
| **AmdMsrTweaker (2013)** | Outdated VID math for Model `70h`; causes black screens. |
| **Saku Overclock (Windows)** | Experimental Stoney Ridge support; caused BSODs when starting its service on this A4-9120e Windows 11 install. |
| **K15TK (Windows)** | **Works.** Edits P-State MSRs (`P0–P3`) cleanly. |
| **`wrmsr` + `systemd` (Linux)** | **Works permanently.** Zero bloat, persists across reboot and sleep. |

---

## 3. The Core Trick: Redefining `P1–P3`

`MSR 0xC0010061` is **read-only**, so we cannot stop the SMU from selecting `P3` (`Lim:33`).  
Instead, we rewrite the **P-State definition MSRs (`0xC0010069`–`0xC001006B`)** so `P1`, `P2`, and `P3` use **`P0`'s clock and voltage (`1500 MHz @ 0.81250 V`)**.

When the SMU tries to throttle the CPU to `P3`, it drops to **`1500 MHz` instead of `798 MHz`** (**+88% clock speed**), while boost states (`PB0–PB3`, up to `2200 MHz`) continue working normally during light tasks.

### Stock A4-9120e P-State Table

| Index | Label | MSR | FID | DID | Clock | VID | Voltage | Stock Hex (this unit) |
|---|---|---|---|---|---|---|---|---|
| 0 | `PB0` | `0xC0010064` | 6 | 0 | 2200 MHz | 92 | 0.97500 V | *(boost)* |
| 1 | `PB1` | `0xC0010065` | 5 | 0 | 2100 MHz | 96 | 0.95000 V | *(boost)* |
| 2 | `PB2` | `0xC0010066` | 22 / 3 | 1 / 0 | 1900 MHz | 104 | 0.90000 V | *(boost)* |
| 3 | `PB3` | `0xC0010067` | 18 | 1 | 1700 MHz | 112 | 0.85000 V | *(boost)* |
| 4 | **`P0`** | **`0xC0010068`** | **14** | **1** | **1500 MHz** | **118** | **0.81250 V** | `800001220000ec4e` |
| 5 | `P1` | `0xC0010069` | 10 | 1 | 1300 MHz | 122 | 0.78750 V | `8000011d0000f44a` |
| 6 | `P2` | `0xC001006A` | 6 | 1 | 1100 MHz | 128 | 0.75000 V | `800002ff00410046` |
| 7 | `P3` | `0xC001006B` | 0 | 1 | 800 MHz | 134 | 0.71250 V | `000002c300410c40` |

> **Why `1500 MHz` is the hard floor ceiling:** Selecting `1700 MHz` via `FID 1, DID 0` causes Stoney Ridge to force `DID 1` on `P3`, halving it to `850 MHz` (`(1+16)/2 * 100`). Even manually setting `FID 18, DID 1` is clamped to `1500 MHz` (`P0` max).

---

## 4. Windows 11 Guide (Using `K15TK`)

> **Disclaimer:** `K15TK` (by `hbkim`, 2015) uses `WinRing0x64.dll` / `WinRing0x64.sys`. Windows Defender and Windows 11 Core Isolation (Vulnerable Driver Blocklist) often flag or block `WinRing0`. Always verify file hashes and understand the risk of running legacy ring-0 drivers.

1. Extract `K15TK` (with `WinRing0x64.dll` & `WinRing0x64.sys` in the same folder) and run `k15tk.exe` as **Administrator**.
2. Open the **`P-State`** tab.
   *(Note: Unchecking `AMD APM` automatically reverts because Acer's BIOS locks the APM bit.)*
3. Edit **`5 P1`**, **`6 P2`**, and **`7 P3`** to match **`4 P0`** (**always change BOTH Clock and Voltage together** — raising clocks on `0.71250V` will freeze Windows immediately):
   * **FID:** `14`
   * **DID:** `1`
   * **Clock:** `1500 MHz`
   * **VID:** `118` (`0.81250 V`)
4. Click **`Apply`**.
5. *(Optional stability/power upgrade)* Lightly undervolt `P0–P3` by raising **`VID`** from `118` → **`120` (`0.80000 V`)** or **`122` (`0.78750 V`)** to free up extra wattage for the Radeon R3 iGPU inside the 6W budget.

*Note: K15TK changes are temporary in RAM and reset to 100% stock on reboot.*

---

## 5. Linux Guide (`wrmsr` + Permanent `systemd` Boot & Sleep Hook)

### Prerequisites
* `msr-tools` and `python3` (`sudo apt install msr-tools python3`)
* Kernel lockdown must be `[none]` (`cat /sys/kernel/security/lockdown` — disable Secure Boot if needed).
* If your kernel requires explicit MSR write permission, add `msr.allow_writes=on` to `/etc/default/grub` (`GRUB_CMDLINE_LINUX_DEFAULT`) or let the script echo `on` to `/sys/module/msr/parameters/allow_writes`.

### Automatic Install (Recommended — Bit-Safe & Reversible)
The installer dynamically reads your CPU's own `P0` (`0xC0010068`), backs up your original `P1–P3` values to `/etc/a4-lock1500-orig.conf`, preserves upper bits (`PstateEn`, `IddDiv`, `IddValue`, `NbPstate`), and installs both a `systemd` boot service and a wake-from-sleep hook:

```bash
cd linux
chmod +x install.sh uninstall.sh
sudo ./install.sh
```

### Verify After Reboot
```bash
for r in 0xC0010068 0xC0010069 0xC001006A 0xC001006B; do echo "$r: $(sudo rdmsr -0 -x $r)"; done
```
All four registers should end in the same low 17 bits (`0ec4e` on stock `1500 MHz @ 0.81250 V`).

### Uninstall / Restore Stock `800 MHz`
```bash
sudo ./uninstall.sh
```

### Optional Manual One-Liner (Testing Only, Resets on Reboot)
*(Only use these exact upper hex bits if your stock `0xC0010068–0xC001006B` match the table in Section 3!)*
```bash
sudo modprobe msr
sudo sh -c 'echo on > /sys/module/msr/parameters/allow_writes 2>/dev/null || true'
sudo wrmsr -a 0xC0010069 0x8000011d0000ec4e
sudo wrmsr -a 0xC001006A 0x800002ff0040ec4e
sudo wrmsr -a 0xC001006B 0x000002c30040ec4e
```

---

## 6. GPU (`Radeon R3 / smu8`), Kernel & DXVK Notes

1. **6W Shared CPU+GPU Tradeoff:** Locking the CPU to `1500 MHz` prevents CPU drops, which means under heavy 90–99% GPU load, the SMU may still lower the Radeon R3 clock (`200–300 MHz` out of `626 MHz`) to stay within 6W. Lightly undervolting the CPU (`VID 120–124`) gives power headroom back to the GPU without lowering CPU clocks.
2. **Linux Kernel `smu8` DPM Bug (`pp_dpm_sclk`):**
   * Upstream `amdgpu` had a bug in `smu8_force_clock_level()` (fixed upstream in late 2026, `commit 535f6852652e`) where writing level indices to `pp_dpm_sclk` sent bitmasks instead of indices.
   * On kernel `6.14.0-29-generic`, `auto` scaled dynamically up to `626 MHz`, and `manual` + `echo 0 1 2 > pp_dpm_sclk` (`1|2|4 = 7`) unlocked the `626 MHz` ceiling. On unpatched `7.0.0-43-generic`, `manual` / `high` could remain pinned at `200 MHz` while `auto` could still reach `626 MHz` at light load.
3. **DXVK-Sarek (Vulkan for Older DX9/10/11 Games):**
   * **Linux (Mesa RADV STONEY):** Supports Vulkan `1.3/1.4` → works great with **DXVK-Sarek `v1.15.0`** (`dxvk.shaderCompilationMethod = dyasync`, `dxvk.numCompilerThreads = 1`, `dxvk.numShaderCompilerThreads = 1`).
   * **Windows (Adrenalin 22.6.1 Legacy):** Limited to Vulkan `1.2` → use **DXVK `1.10.3`** (`x32/d3d9.dll` for 32-bit DX9 games).

---

## 7. Warnings & Tradeoffs

* **No safety floor below `1500 MHz`:** Because `P3` no longer drops to `800 MHz`, ensure adequate airflow (propping up the rear or using a cooling fan when gaming) since the A315-22 has **no heat pipes**.
* **Battery life:** Idle/light battery consumption unplugged will be higher because `P3` sits at `1500 MHz` instead of `800 MHz`. Run `uninstall.sh` (or switch back to stock) when traveling on battery.
* **Use at your own risk:** Modifying CPU MSRs is safe when matching proven stock voltages, but always keep backups and monitor temperatures (`sensors` / `HWiNFO64`).
