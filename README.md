# FHEM Modul: 72_Wattpilot.pm – Benutzerhandbuch (v2.1.1)

Dieses Dokument beschreibt die Installation und Einrichtung des Fronius Wattpilot Moduls für FHEM. Das Modul ermöglicht die **100 % lokale** Steuerung und Auswertung der Wallbox über das Heimnetzwerk per WebSocket API V2 (ohne Cloud).

> **Hinweis (Hobbyprojekt):** Dieses Modul ist ein privates Community-/Hobbyprojekt. Weiterentwicklungen und Updates erfolgen nach Zeit und Bedarf, ohne offiziellen Support- oder Pflegeanspruch. Beiträge per Pull Request sind jederzeit willkommen.

*(English documentation: see [README_en.md](README_en.md))*

## 1. Voraussetzungen (System & Perl-Module)

Damit das Modul funktioniert, müssen auf dem FHEM-Server (Raspberry Pi, Mini-PC, Docker-Container etc.) einige Perl-Pakete installiert sein:

### Benötigte Perl-Pakete

* `JSON`
* `Crypt::PBKDF2`
* `Crypt::Bcrypt` (für neuere Wattpilot Flex Modelle)
* `Digest::SHA`
* `MIME::Base64`

### Installation der Pakete (Debian/Raspbian/Ubuntu)

```bash
sudo apt-get update
sudo apt-get install libjson-perl libdigest-sha-perl libmime-base64-perl
```

Für `Crypt::PBKDF2` und `Crypt::Bcrypt` nutzen Sie am besten `cpanminus`:

```bash
sudo apt-get install cpanminus
sudo cpanm Crypt::PBKDF2 Crypt::Bcrypt
```

## 2. Installation & Updates

### Option A: Über FHEM `update` (Empfohlen)

Das Repository stellt eine automatisch gepflegte `controls_wattpilot.txt` bereit. Damit können Sie das Modul direkt über FHEM installieren und bei künftigen Änderungen bequem aktualisieren:

```text
update add https://raw.githubusercontent.com/DennisGrame/FHEM_Modul_Fronius_Wattpilot/main/controls_wattpilot.txt
update
shutdown restart
```

Alternativ für ein gezieltes Einzel-Update nur für das Wattpilot-Modul (ohne vollständiges FHEM-Update):

```text
update all https://raw.githubusercontent.com/DennisGrame/FHEM_Modul_Fronius_Wattpilot/main/controls_wattpilot.txt
shutdown restart
```

*(Bei kleineren Updates ohne Neustart genügt nach `update all ...` auch `reload 72_Wattpilot`; beim Sprung von v1.x auf v2.1.0 wird ein `shutdown restart` empfohlen.)*

### Option B: Manuelle Installation

*(Hinweis für Nutzer älterer Versionen: Ab v2.1.0 liegt die Moduldatei im FHEM-Standardordner `FHEM/72_Wattpilot.pm` statt im Hauptverzeichnis.)*

1. Laden Sie `FHEM/72_Wattpilot.pm` herunter.
2. Kopieren Sie die Datei in den `FHEM`-Ordner Ihrer FHEM-Installation (Standard unter Linux: `/opt/fhem/FHEM/`):

    ```bash
    cp 72_Wattpilot.pm /opt/fhem/FHEM/
    sudo chown fhem:dialout /opt/fhem/FHEM/72_Wattpilot.pm
    sudo chmod 644 /opt/fhem/FHEM/72_Wattpilot.pm
    ```

3. Starten Sie FHEM neu (`shutdown restart`) oder laden Sie das Modul mit `reload 72_Wattpilot`.

## 3. Einrichtung in FHEM (Definition)

### Syntax

```text
define <Name> Wattpilot <IP-Adresse> [Seriennummer]
```

* **`<Name>`**: Frei wählbarer Gerätename in FHEM (z. B. `wallbox`).
* **`<IP-Adresse>`**: Lokale IP-Adresse des Wattpilot (z. B. `192.168.178.185`).
* **`[Seriennummer]`** *(optional)*: Seriennummer der Box. Wenn weggelassen, wird sie beim Verbindungsaufbau automatisch ausgelesen.

**Hinweis:** Das Passwort steht nicht in der `fhem.cfg`, sondern wird einmalig verschlüsselt über `set <Name> Password <Passwort>` im FHEM-Keystore abgelegt.

### Beispiel

```text
define wallbox Wattpilot 192.168.178.185
set wallbox Password meinGeheimesPasswort
```

## 4. Funktionen & Befehle (`set` & `get`)

### Basis- & Ladesteuerung

| Befehl | Beschreibung |
| :--- | :--- |
| `set <Name> Password <secret>` | Speichert das Passwort im FHEM-Keystore und verbindet neu. |
| `set <Name> reconnect` | Erzwingt einen sauberen WebSocket-Reconnect. |
| `set <Name> Laden_starten <Start\|Stop\|ForceOn>` | Manuelle Ladefreigabe (`Start` = Neutral/Freigabe, `Stop` = Stoppen, `ForceOn` = Sofortladen erzwingen). |
| `set <Name> Strom <6-32>` | Setzt den Ladestrom in Ampere (`amp`). |
| `set <Name> Max_Strom <6-32>` | Setzt das Hardware-Stromlimit in Ampere (`ama`). |
| `set <Name> Modus <Default\|Eco\|NextTrip>` | Wechselt den Lademodus (`lmo`). |
| `set <Name> Phasenmodus <Auto\|1-phasig\|3-phasig>` | Steuert die Phasenumschaltung (`psm`). |
| `set <Name> Ladelimit_kWh <0-100>` | Hardware-Ladelimit in kWh direkt in der Wallbox (`0` = deaktiviert, `dwo`). |

### NextTrip-Steuerung

```text
set wallbox Modus NextTrip
set wallbox Zeit_NextTrip 07:30
set wallbox Energie_NextTrip 12.5
set wallbox Auto_Verbrauch_100km 18.5
```

* **`Zeit_NextTrip <hh:mm>`**: Geplante Abfahrtszeit (API `ftt` in Sekunden ab Mitternacht).
* **`Energie_NextTrip <0.1-200>`**: Ziel-Ladeenergie in **kWh** (Dezimalpunkt, wird als Wh über `fte` gesendet). Der Bereich 0,1–200 kWh ist eine Modul-Eingabeprüfung, keine fahrzeugspezifische Batteriegrenze.
* **`Auto_Verbrauch_100km <1-50>`**: Hinterlegter Fahrzeugverbrauch in **kWh/100 km** (API `cco`). Die ungefähre rechnerische Reichweite ergibt sich aus `Energie_NextTrip / Auto_Verbrauch_100km * 100`.

### Native Fronius PV-Überschuss-, Speicher- & Ohmpilot-Steuerung

| Befehl | Wertebereich | Beschreibung |
| :--- | :--- | :--- |
| `PV_Ueberschuss` | `on\|off` | PV-Überschussladen aktivieren/deaktivieren (`fup`). |
| `PV_Startleistung` | `1000-6000` (W) | Einschaltschwelle für PV-Überschuss (`fst`). |
| `PV_Batterie_Schwelle` | `0-100` (%) | Hausspeicher-SoC-Schwelle (`fam`). |
| `Ohmpilot_Schwelle` | `0-80` (°C) | Temperaturschwelle für Fronius Ohmpilot (`fot`). |
| `Ladepausen` | `on\|off` | Ladepausen bei zu geringem Überschuss erlauben (`fap`). |
| `Im_Eco_Bleiben` | `on\|off` | Nach dem Ladevorgang im Eco-Modus bleiben (`fre`). |
| `Nulleinspeisung` | `on\|off` | Nulleinspeisungs-Modus (`fzf`). |
| `Mindestladezeit_Min` | `1-60` (Min) | Mindestladezeit im PV-Modus (`fmt`). |

### Komfort, Sicherheit & LED

| Befehl | Wertebereich | Beschreibung |
| :--- | :--- | :--- |
| `Kabelverriegelung` | `Normal\|AutoUnlock\|Immer_Verriegelt` | Verriegelungsmodus des Ladekabels (`ust`). |
| `Stromausfall_Entriegeln` | `on\|off` | Kabel bei Stromausfall entriegeln (`upo`). |
| `Zugang` | `Offen\|Authentifizierung` | Zugangskontrolle der Wallbox (`acs`). |
| `LED_Helligkeit` | `0-100` (%) | Helligkeit des LED-Rings (`lbr`). |
| `LED_Energiesparen` | `on\|off` | LED-Energiesparmodus (`lse`). |

### Native RFID-Ladekarten-Verwaltung (Slots 1–10)

| Befehl | Beschreibung |
| :--- | :--- |
| `set <Name> RFID_Aktivieren <0-10>` | Aktiviert eine RFID-Karte (Slot `1–10`) oder meldet sie ab (`0`, API `trx`). |
| `set <Name> RFID_Anlernen <1-10>` | Startet den Anlernmodus für Slot `1–10` (`lrn`). |
| `set <Name> RFID_Name <1-10> <Name>` | Benennt eine Karte (max. 24 Zeichen, `c0n..c9n`). |
| `set <Name> RFID_Reset_Energie <1-10>` | Setzt den Energiezähler einer Karte auf `0` zurück (`c0e..c9e`). |
| `set <Name> RFID_Loeschen <1-10>` | Löscht die gelernte Karte aus Slot `1–10` (`del`). |

### Diagnose (`get`)

```text
get wallbox status
```

Gibt eine kompakte Textübersicht über Verbindung, Reconnects, WLAN-Signal, Ladestatus, Phasen, PV-Schwellen (`Batterie_Schwelle`), NextTrip, RFID-Karten und Temperaturen aus.

## 5. Konfiguration (Attribute)

| Attribut | Standard | Beschreibung |
| :--- | :--- | :--- |
| `interval` | `0` (Sek.) | Begrenzt hochfrequente Messwerte (`nrg`, Temperaturen, `WLAN_RSSI`, Zähler). Empfehlung: `10` oder `60`. Statuswechsel werden immer sofort aktualisiert. |
| `update_while_idle` | `0` | Bei `0` werden hochfrequente Phasenwerte im Leerlauf unterdrückt (reduziert Event-Last). Beim Ladeende fällt `power` trotzdem sofort sauber auf `0.00` zurück. |
| `keepalive` | `180` (Sek.) | Watchdog-Timeout (`60–600` Sek.) ohne eingehende Daten, bevor automatisch ein Reconnect mit Backoff ausgelöst wird. |
| `disable` | `0` | `1` deaktiviert das Modul und trennt die Verbindung. |
| `authHash` | `auto` | Passwort-Hashing: `auto` (empfohlen), `pbkdf2` (ältere Modelle) oder `bcrypt` (Wattpilot Flex). |
| `verbose` | `3` | Log-Ausführlichkeit (`1` = nur Fehler, `3` = Befehle, `4` = Nachrichtentypen, `5` = komplette JSON-Daten). |

## 6. Readings (Messwerte)

### Verbindung & Diagnose

| Reading | Beschreibung |
| :--- | :--- |
| `state` | Verbindungsstatus (`connecting`, `connected`, `disconnected`, `auth_failed`, `auth_hash_failed`, `password missing`, `disabled`). |
| `version` | Firmware-/Protokollversion des Wattpilot. |
| `authHashMode` | Aktives Authentifizierungsverfahren (`pbkdf2` oder `bcrypt`). |
| `Fehler` / `Fehler_Code` | Klartext-Fehlerstatus und numerischer Fehlercode (`err`). |
| `Status_Grund` | Detaillierter Wallbox-Statusgrund (`modelStatus`). |
| `Temp_Platine` / `Temp_Anschluss` | Interne Temperaturen in °C (`tma`). |
| `WLAN_RSSI` | WLAN-Signalstärke in dBm (`rssi`). |
| `Netzfrequenz` | Gemessene Netzfrequenz in Hz (`fhz`). |

### Laden, Phasen & Energie

| Reading | Beschreibung |
| :--- | :--- |
| `CarState` | Fahrzeugstatus (`Unknown`, `Idle`, `Charging`, `WaitCar`, `Complete`, `Error`). |
| `Laden_starten` / `Ladefreigabe` | Manuelle Freigabe (`Start`/`Stop`/`ForceOn`) bzw. aktive Ladefreigabe (`yes`/`no`). |
| `Modus` | Aktueller Lademodus (`Default`, `Eco`, `NextTrip`). |
| `Phasenmodus` / `Aktive_Phasen` | Eingestellter Phasenmodus (`Auto`/`1-phasig`/`3-phasig`) und aktive Phasenanzahl. |
| `Strom` / `Max_Strom` / `Erlaubter_Strom` | Eingestellter Strom, Hardware-Limit und aktuell erlaubter Ladestrom (A). |
| `Kabel_Max_A` / `Adapter_16A` | Maximale Kabelcodierung (A) und 16A-Adapter-Erkennung (`yes`/`no`). |
| `power` / `Power_L1..3` | Aktuelle Gesamtleistung sowie Leistung je Phase in Watt. |
| `Voltage_L1..3` / `Current_L1..3` | Netzspannung (V) und Strom (A) je Phase. |
| `EnergyTotal` / `Energie_seit_Anstecken` | Gesamtzähler (kWh) und geladene Energie der aktuellen Session (Wh). |
| `Ladelimit_kWh` | Aktives Hardware-Ladelimit in kWh (`0` = aus). |
| `Zeit_NextTrip` / `Energie_NextTrip` / `Auto_Verbrauch_100km` | NextTrip-Abfahrtszeit (`hh:mm`), Zielenergie (kWh) und Fahrzeugverbrauch (kWh/100 km). |

### PV-Überschuss, Komfort & RFID

| Reading | Beschreibung |
| :--- | :--- |
| `PV_Ueberschuss`, `PV_Startleistung`, `PV_Batterie_Schwelle`, `Ohmpilot_Schwelle`, `Ohmpilot_Temp`, `Ladepausen`, `Im_Eco_Bleiben`, `Nulleinspeisung`, `Mindestladezeit_Min` | Native Fronius PV-/Speicher-/Ohmpilot-Statuswerte. |
| `Kabelverriegelung`, `Stromausfall_Entriegeln`, `Zugang`, `LED_Helligkeit`, `LED_Energiesparen` | Komfort-, Zugangs- und LED-Status. |
| `RFID_Karte`, `RFID_Aktiv_Slot`, `RFID_Aktiv_Name`, `RFID_Aktiv_Seit`, `RFID_Letzter_Scan` | Aktive RFID-Sitzung und letzter Scan-Zeitpunkt. |
| `RFID_Karte_<1..10>_Aktiv`, `_Name`, `_kWh`, `_Zuletzt` | Status, Name, geladene kWh und letzter Einsatz je RFID-Slot. |

## 7. Fehlerbehebung

* **Status bleibt auf `connecting` oder `disconnected`**:
  * Prüfen Sie die IP-Adresse und ob FHEM den Wattpilot im lokalen Netz anpingen kann.
  * Nutzen Sie `get <Name> status` oder `set <Name> reconnect` zur schnellen Diagnose.
* **Log zeigt `Authentication Failed` (`auth_failed`)**:
  * Passwort erneut mit `set <Name> Password <Passwort>` setzen.
  * Bei Wattpilot Flex prüfen, ob `Crypt::Bcrypt` installiert ist, oder `authHash` testweise fest auf `pbkdf2` bzw. `bcrypt` stellen.
* **Perl-Fehler (`Can't locate Crypt/PBKDF2.pm` oder `Crypt::Bcrypt not installed`)**:
  * Fehlende Perl-Module gemäß Abschnitt 1 nachinstallieren und FHEM neu laden.
