# Changelog

Alle nennenswerten Änderungen an diesem Projekt werden in dieser Datei dokumentiert.

## [v2.1.1] - 2026-12-29

### Behoben

- **Startup-Doppelconnect bei `attr <name> disable 0`:** `Wattpilot_Attr` ignoriert `disable 0` / `deleteattr disable` nun während des FHEM-Starts (`!$init_done`) und bereinigt vorhandene `Wattpilot_Connect`- und `Wattpilot_Watchdog`-Timer vor dem Neuplanen. Dadurch wird der erste WebSocket-Handshake beim FHEM-Neustart nicht mehr durch einen zweiten Connect-Timer abgebrochen (`Connection closed by peer`). `disable 1` greift beim Start weiterhin sofort.
- **Kein unnötiger Reconnect im Betrieb:** `attr <name> disable 0` und `deleteattr <name> disable` lösen zur Laufzeit keinen Reconnect mehr aus, wenn das Modul bereits sauber verbunden (`connected`) ist.
- **Saubere Timer-Bereinigung:** `Wattpilot_Define` entfernt vorhandene Connect-/Watchdog-Timer vor dem Anlegen neuer Timer (relevant bei `defmod`), und `set <name> reconnect` räumt nun zusätzlich einen laufenden `Wattpilot_Watchdog`-Timer sauber auf.

## [v2.1.0] - 2026-12-27

### Hinzugefügt

- **Verbindungs-Watchdog & Reconnect:** Automatisches Keepalive-Monitoring (neues Attribut `keepalive`, 60–600 s, Standard 180 s) mit exponentiellem Backoff sowie neuer Befehl `set <name> reconnect`.
- **Robuster JSON-Stream-Parser:** `Wattpilot_ExtractJsonObjects` erkennt verschachtelte JSON-Objekte auch bei TCP-/WebSocket-Fragmentierung zuverlässig und schützt gegen übergroße Puffer.
- **Erweiterte Ladesteuerung:** `Laden_starten ForceOn`, `Max_Strom` (`ama`), `Phasenmodus` (`Auto`/`1-phasig`/`3-phasig`, `psm`), `Aktive_Phasen` (`pnp`), `Ladelimit_kWh` (`dwo`), `Ladefreigabe` (`alw`), `Erlaubter_Strom` (`acu`), `Adapter_16A` (`adi`), `Kabel_Max_A` (`cbl`).
- **NextTrip komplett:** `Energie_NextTrip` (0,1–200 kWh, `fte`, Dank an `@BjoernM85` für die Anregung zum erweiterten Bereich in PR #4) und `Auto_Verbrauch_100km` (1–50 kWh/100 km, `cco`, inkl. `set`-Befehl).
- **Native Fronius PV-Überschuss-, Speicher- & Ohmpilot-Steuerung:** `PV_Ueberschuss` (`fup`), `PV_Startleistung` (`fst`), `PV_Batterie_Schwelle` (`fam`), `Ohmpilot_Schwelle` (`fot`), `Ohmpilot_Temp` (`fbuf_ohmpilotTemperature`), `Ladepausen` (`fap`), `Im_Eco_Bleiben` (`fre`), `Nulleinspeisung` (`fzf`), `Mindestladezeit_Min` (`fmt`).
- **Komfort, Sicherheit & Diagnose:** `Kabelverriegelung` (`ust`), `Stromausfall_Entriegeln` (`upo`), `Zugang` (`acs`), `LED_Helligkeit` (`lbr`), `LED_Energiesparen` (`lse`), `Temp_Platine`/`Temp_Anschluss` (`tma`), `WLAN_RSSI` (`rssi`), `Netzfrequenz` (`fhz`), `Fehler`/`Fehler_Code` (`err`), `Status_Grund` (`modelStatus`) sowie `get <name> status`.
- **Native RFID-Ladekarten-Verwaltung (Slots 1–10):** Readings für alle 10 Slots (`RFID_Karte_1..10_*`, `RFID_Aktiv_*`, `RFID_Letzter_Scan`) sowie `set`-Befehle `RFID_Aktivieren`, `RFID_Anlernen`, `RFID_Name`, `RFID_Reset_Energie` und `RFID_Loeschen`.
- **FHEM `update`-Unterstützung:** Automatisch generierte `controls_wattpilot.txt` über GitHub Actions (`fhem/fhem-controls-actions`) sowie Vorbereitung für FHEM-Docker-Autodiscovery (Dank an `@sidey79` für Issues #5 und #6).

### Geändert

- **Verzeichnisstruktur:** `72_Wattpilot.pm` wurde für die Kompatibilität mit `update add`/`update all` in den Ordner `FHEM/72_Wattpilot.pm` verschoben.
- **Ladeende-Handling:** Beim Übergang von `Charging` auf Leerlauf werden Leistungswerte nun einmalig sofort aktualisiert, sodass `power` zuverlässig auf `0.00` zurückfällt.

## [v1.2.0] - 2026-04-24

### Hinzugefügt

- **Wattpilot Flex Support:** Unterstützung für die neue Wattpilot Flex Generation durch Implementierung der `bcrypt`-Authentifizierung.
- **Sicherheit:** Das Passwort wird nun nicht mehr in der Definition, sondern separat über `set <name> Password <secret>` gesetzt und persistent (aber außerhalb der Konfigurationsdatei) gespeichert.
- **Authentifizierungs-Modus:** Neues Attribut `authHash` zur Auswahl des Verfahrens (`auto`, `pbkdf2`, `bcrypt`).
- **Erweiterte Messwerte:** Neue Readings für Einzelleistungen pro Phase (`Power_L1`, `Power_L2`, `Power_L3`) sowie die Firmware-Version (`version`) und das aktive Authentifizierungsverfahren (`authHashMode`).

### Geändert

- **Definition:** Die Syntax des `define`-Befehls hat sich geändert. Das Passwort ist kein Parameter mehr.

## [v1.1.1] - 2026-03-07

### Geändert

- **Performance:** Optimierung der PBKDF2-Kryptographie-Berechnung für den Login. Die angeforderte Hash-Länge wurde von 256 auf 24 Bytes reduziert, was zu einer um ca. 75 % schnelleren Hash-Block-Generierung führt. Für eine verbesserte Effizienz wird nun die native `PBKDF2_base64`-Methode genutzt.

## [v1.1.0] - 2026-01-26

### Hinzugefügt

- Das Reading `Energie_seit_Anstecken` wurde hinzugefügt.

## [v1.0.0] - 2026-01-06

### Hinzugefügt

- Erste Veröffentlichung (Initial Release).
