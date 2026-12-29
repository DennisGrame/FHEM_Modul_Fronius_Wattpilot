# FHEM Module: 72_Wattpilot.pm – User Guide (v2.1.1)

This document describes the installation and configuration of the Fronius Wattpilot module for FHEM. The module allows **100% local** control and monitoring of the wallbox over your LAN via WebSocket API V2 (no cloud required).

> **Note (Hobby Project):** This module is a private community/hobby project. Updates are provided on a best-effort basis as time permits, with no official support commitment. Pull requests are welcome.

*(Deutsche Dokumentation: siehe [README.md](README.md))*

## 1. Prerequisites (System & Perl Modules)

The following Perl packages must be installed on the server running FHEM:

### Required Perl Packages

* `JSON`
* `Crypt::PBKDF2`
* `Crypt::Bcrypt` (required for newer Wattpilot Flex models)
* `Digest::SHA`
* `MIME::Base64`

### Installing Packages (Debian/Raspbian/Ubuntu)

```bash
sudo apt-get update
sudo apt-get install libjson-perl libdigest-sha-perl libmime-base64-perl
```

For `Crypt::PBKDF2` and `Crypt::Bcrypt`, install via `cpanminus`:

```bash
sudo apt-get install cpanminus
sudo cpanm Crypt::PBKDF2 Crypt::Bcrypt
```

## 2. Installation & Updates

### Option A: Via FHEM `update` (Recommended)

This repository provides an automatically maintained `controls_wattpilot.txt` so you can install and update the module directly from FHEM:

```text
update add https://raw.githubusercontent.com/DennisGrame/FHEM_Modul_Fronius_Wattpilot/main/controls_wattpilot.txt
update
shutdown restart
```

Alternatively, to update only the Wattpilot module without running a full FHEM core update:

```text
update all https://raw.githubusercontent.com/DennisGrame/FHEM_Modul_Fronius_Wattpilot/main/controls_wattpilot.txt
shutdown restart
```

*(For minor updates after `update all ...`, `reload 72_Wattpilot` is usually sufficient; when upgrading from v1.x to v2.1.0, `shutdown restart` is recommended.)*

### Option B: Manual Installation

*(Note for existing users: Starting with v2.1.0, the module file lives at `FHEM/72_Wattpilot.pm` to follow standard FHEM update directory layout.)*

1. Download `FHEM/72_Wattpilot.pm`.
2. Copy it into your FHEM `FHEM` folder (default on Linux: `/opt/fhem/FHEM/`):

    ```bash
    cp 72_Wattpilot.pm /opt/fhem/FHEM/
    sudo chown fhem:dialout /opt/fhem/FHEM/72_Wattpilot.pm
    sudo chmod 644 /opt/fhem/FHEM/72_Wattpilot.pm
    ```

3. Restart FHEM (`shutdown restart`) or reload the module with `reload 72_Wattpilot`.

## 3. Setup in FHEM (Definition)

### Syntax

```text
define <Name> Wattpilot <IP-Address> [Serial]
```

* **`<Name>`**: Device name in FHEM (e.g. `wallbox`).
* **`<IP-Address>`**: Local IP address of the Wattpilot (e.g. `192.168.178.185`).
* **`[Serial]`** *(optional)*: Serial number of the charger. If omitted, it is detected automatically during connection.

**Note:** The password is stored securely in FHEM's keystore via `set <Name> Password <secret>` (not in `fhem.cfg`).

### Example

```text
define wallbox Wattpilot 192.168.178.185
set wallbox Password mySecretPassword
```

## 4. Functions & Commands (`set` & `get`)

### Core & Charging Control

| Command | Description |
| :--- | :--- |
| `set <Name> Password <secret>` | Stores password in FHEM keystore and reconnects. |
| `set <Name> reconnect` | Forces a clean WebSocket reconnect. |
| `set <Name> Laden_starten <Start\|Stop\|ForceOn>` | Manual charge control (`Start` = neutral/allow, `Stop` = stop, `ForceOn` = force immediate charging). |
| `set <Name> Strom <6-32>` | Sets charging current in Amperes (`amp`). |
| `set <Name> Max_Strom <6-32>` | Sets hardware maximum current limit in Amperes (`ama`). |
| `set <Name> Modus <Default\|Eco\|NextTrip>` | Changes charging mode (`lmo`). |
| `set <Name> Phasenmodus <Auto\|1-phasig\|3-phasig>` | Controls phase switching (`psm`). |
| `set <Name> Ladelimit_kWh <0-100>` | Hardware energy limit in kWh directly on the charger (`0` = disabled, `dwo`). |

### NextTrip Control

```text
set wallbox Modus NextTrip
set wallbox Zeit_NextTrip 07:30
set wallbox Energie_NextTrip 12.5
set wallbox Auto_Verbrauch_100km 18.5
```

* **`Zeit_NextTrip <hh:mm>`**: Planned departure time (API `ftt`, seconds after midnight).
* **`Energie_NextTrip <0.1-200>`**: Target energy in **kWh** (use a decimal point; converted to Wh and sent as `fte`). The 0.1–200 kWh range is module input validation, not a vehicle-specific battery limit.
* **`Auto_Verbrauch_100km <1-50>`**: Vehicle consumption in **kWh/100 km** (API `cco`). Approximate range estimate: `Energie_NextTrip / Auto_Verbrauch_100km * 100`.

### Native Fronius PV Surplus, Battery & Ohmpilot Control

| Command | Range | Description |
| :--- | :--- | :--- |
| `PV_Ueberschuss` | `on\|off` | Enable/disable PV surplus charging (`fup`). |
| `PV_Startleistung` | `1000-6000` (W) | PV surplus start power threshold (`fst`). |
| `PV_Batterie_Schwelle` | `0-100` (%) | Home battery SoC threshold (`fam`). |
| `Ohmpilot_Schwelle` | `0-80` (°C) | Fronius Ohmpilot temperature threshold (`fot`). |
| `Ladepausen` | `on\|off` | Allow charging pauses when surplus drops (`fap`). |
| `Im_Eco_Bleiben` | `on\|off` | Stay in Eco mode after charging (`fre`). |
| `Nulleinspeisung` | `on\|off` | Zero feed-in mode (`fzf`). |
| `Mindestladezeit_Min` | `1-60` (min) | Minimum charging time in PV mode (`fmt`). |

### Comfort, Access & LED

| Command | Range | Description |
| :--- | :--- | :--- |
| `Kabelverriegelung` | `Normal\|AutoUnlock\|Immer_Verriegelt` | Cable lock setting (`ust`). |
| `Stromausfall_Entriegeln` | `on\|off` | Unlock cable on power outage (`upo`). |
| `Zugang` | `Offen\|Authentifizierung` | Charger access control (`acs`). |
| `LED_Helligkeit` | `0-100` (%) | LED ring brightness (`lbr`). |
| `LED_Energiesparen` | `on\|off` | LED power-saving mode (`lse`). |

### Native RFID Card Management (Slots 1–10)

| Command | Description |
| :--- | :--- |
| `set <Name> RFID_Aktivieren <0-10>` | Activates an RFID card (slot `1–10`) or logs out (`0`, API `trx`). |
| `set <Name> RFID_Anlernen <1-10>` | Starts learning mode for slot `1–10` (`lrn`). |
| `set <Name> RFID_Name <1-10> <Name>` | Renames a card (max. 24 characters, `c0n..c9n`). |
| `set <Name> RFID_Reset_Energie <1-10>` | Resets the energy counter of a card to `0` (`c0e..c9e`). |
| `set <Name> RFID_Loeschen <1-10>` | Deletes the learned card in slot `1–10` (`del`). |

### Diagnostics (`get`)

```text
get wallbox status
```

Returns a compact overview of connection state, reconnects, Wi-Fi RSSI, charging state, phases, PV thresholds (`Batterie_Schwelle`), NextTrip, RFID cards, and temperatures.

## 5. Configuration (Attributes)

| Attribute | Default | Description |
| :--- | :--- | :--- |
| `interval` | `0` (s) | Rate-limits high-frequency measurements (`nrg`, temperatures, `WLAN_RSSI`, counters). Recommended: `10` or `60`. State transitions update immediately. |
| `update_while_idle` | `0` | When `0`, suppresses frequent phase updates while idle. On charge end, `power` still resets cleanly to `0.00`. |
| `keepalive` | `180` (s) | Watchdog timeout (`60–600` s) without incoming packets before triggering an automatic reconnect with backoff. |
| `disable` | `0` | `1` disables the device and closes the connection. |
| `authHash` | `auto` | Password hashing: `auto` (recommended), `pbkdf2` (older models), or `bcrypt` (Wattpilot Flex). |
| `verbose` | `3` | Log verbosity (`1` = errors only, `3` = sent commands, `4` = message types, `5` = full JSON payloads). |

## 6. Readings

### Connection & Diagnostics

| Reading | Description |
| :--- | :--- |
| `state` | Connection status (`connecting`, `connected`, `disconnected`, `auth_failed`, `auth_hash_failed`, `password missing`, `disabled`). |
| `version` | Firmware / protocol version of the Wattpilot. |
| `authHashMode` | Active authentication mode (`pbkdf2` or `bcrypt`). |
| `Fehler` / `Fehler_Code` | Human-readable error text and numeric error code (`err`). |
| `Status_Grund` | Detailed wallbox model status reason (`modelStatus`). |
| `Temp_Platine` / `Temp_Anschluss` | Internal temperatures in °C (`tma`). |
| `WLAN_RSSI` | Wi-Fi signal strength in dBm (`rssi`). |
| `Netzfrequenz` | Grid frequency in Hz (`fhz`). |

### Charging, Phases & Energy

| Reading | Description |
| :--- | :--- |
| `CarState` | Vehicle state (`Unknown`, `Idle`, `Charging`, `WaitCar`, `Complete`, `Error`). |
| `Laden_starten` / `Ladefreigabe` | Manual charge state (`Start`/`Stop`/`ForceOn`) and active charging allowance (`yes`/`no`). |
| `Modus` | Current charging mode (`Default`, `Eco`, `NextTrip`). |
| `Phasenmodus` / `Aktive_Phasen` | Configured phase mode (`Auto`/`1-phasig`/`3-phasig`) and active phase count. |
| `Strom` / `Max_Strom` / `Erlaubter_Strom` | Configured current, hardware limit, and currently allowed current (A). |
| `Kabel_Max_A` / `Adapter_16A` | Cable ampacity rating (A) and 16A adapter detection (`yes`/`no`). |
| `power` / `Power_L1..3` | Current total power and per-phase power in Watts. |
| `Voltage_L1..3` / `Current_L1..3` | Grid voltage (V) and current (A) per phase. |
| `EnergyTotal` / `Energie_seit_Anstecken` | Total energy counter (kWh) and current session energy (Wh). |
| `Ladelimit_kWh` | Active hardware energy limit in kWh (`0` = off). |
| `Zeit_NextTrip` / `Energie_NextTrip` / `Auto_Verbrauch_100km` | NextTrip departure time (`hh:mm`), target energy (kWh), and vehicle consumption (kWh/100 km). |

### PV Surplus, Comfort & RFID

| Reading | Description |
| :--- | :--- |
| `PV_Ueberschuss`, `PV_Startleistung`, `PV_Batterie_Schwelle`, `Ohmpilot_Schwelle`, `Ohmpilot_Temp`, `Ladepausen`, `Im_Eco_Bleiben`, `Nulleinspeisung`, `Mindestladezeit_Min` | Native Fronius PV / battery / Ohmpilot parameters. |
| `Kabelverriegelung`, `Stromausfall_Entriegeln`, `Zugang`, `LED_Helligkeit`, `LED_Energiesparen` | Cable lock, access control, and LED settings. |
| `RFID_Karte`, `RFID_Aktiv_Slot`, `RFID_Aktiv_Name`, `RFID_Aktiv_Seit`, `RFID_Letzter_Scan` | Active RFID session and last scan timestamp. |
| `RFID_Karte_<1..10>_Aktiv`, `_Name`, `_kWh`, `_Zuletzt` | Status, name, charged kWh, and last usage per RFID slot. |

## 7. Troubleshooting

* **Status remains `connecting` or `disconnected`**:
  * Check the IP address and verify the FHEM host can reach the Wattpilot on the LAN.
  * Run `get <Name> status` or `set <Name> reconnect` for diagnostics.
* **Log shows `Authentication Failed` (`auth_failed`)**:
  * Re-set the password using `set <Name> Password <secret>`.
  * For Wattpilot Flex, verify `Crypt::Bcrypt` is installed, or test setting `authHash` explicitly to `pbkdf2` or `bcrypt`.
* **Perl Error (`Can't locate Crypt/PBKDF2.pm` or `Crypt::Bcrypt not installed`)**:
  * Install the missing Perl packages as described in section 1 and reload FHEM.
