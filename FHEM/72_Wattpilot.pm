##############################################
#
# Steuerung für Fronius Wattpilot Wallbox via WebSocket API V2
# Version 2.1.1 (29.12.2026) - Bugfix Startup-Doppelconnect & Timer-Bereinigung
#
# (c) 2026 Dennis Gramespacher
#
# This script is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 2 of the License, or
# (at your option) any later version.
#
# The GNU General Public License can be found at http://www.gnu.org/copyleft/gpl.html.
# A copy is found in the textfile GPL.txt and important notices to the license
# from the author is found in LICENSE.txt distributed with these scripts.
#
# Author: Dennis Gramespacher
#
# Quellen / Referenzen:
# 1. https://github.com/joscha82/wattpilot
# 2. https://wiki.fhem.de/wiki/Websocket
# 3. https://github.com/tim2zg/ioBroker.fronius-wattpilot
##############################################

package main;

use strict;
use warnings;
use DevIo;
use JSON;
use Digest::SHA qw(sha256_hex hmac_sha256_hex);
use Crypt::PBKDF2;

eval {
    require Crypt::Bcrypt;
    Crypt::Bcrypt->import(qw(bcrypt));
    1;
};

my %WATTPILOT_CAR_STATE = (
    0 => 'Unknown',
    1 => 'Idle',
    2 => 'Charging',
    3 => 'WaitCar',
    4 => 'Complete',
    5 => 'Error',
);

my %WATTPILOT_FRC_REV = (
    0 => 'Start',
    1 => 'Stop',
    2 => 'ForceOn',
);

my %WATTPILOT_FRC_MAP = (
    'Start'   => 0,
    'Stop'    => 1,
    'ForceOn' => 2,
);

my %WATTPILOT_MODE_REV = (
    3 => 'Default',
    4 => 'Eco',
    5 => 'NextTrip',
);

my %WATTPILOT_MODE_MAP = (
    'Default'  => 3,
    'Eco'      => 4,
    'NextTrip' => 5,
);

my %WATTPILOT_PSM_REV = (
    0 => 'Auto',
    1 => '1-phasig',
    2 => '3-phasig',
);

my %WATTPILOT_PSM_MAP = (
    'Auto'     => 0,
    '1-phasig' => 1,
    '3-phasig' => 2,
);

my %WATTPILOT_UST_REV = (
    0 => 'Normal',
    1 => 'AutoUnlock',
    2 => 'Immer_Verriegelt',
);

my %WATTPILOT_UST_MAP = (
    'Normal'           => 0,
    'AutoUnlock'       => 1,
    'Immer_Verriegelt' => 2,
);

my %WATTPILOT_ACS_REV = (
    0 => 'Offen',
    1 => 'Authentifizierung',
);

my %WATTPILOT_ACS_MAP = (
    'Offen'             => 0,
    'Authentifizierung' => 1,
);

my %WATTPILOT_ERR_MAP = (
    0  => 'Keiner',
    1  => 'FI AC ausgelöst',
    2  => 'FI DC ausgelöst',
    3  => 'Phasenfehler',
    4  => 'Überspannung',
    5  => 'Überstrom',
    6  => 'Diode defekt',
    7  => 'PP ungültig',
    8  => 'Erdungsfehler',
    9  => 'Schütz klebt',
    10 => 'Schütz schaltet nicht',
    11 => 'FI-Selbsttest fehlgeschlagen',
    12 => 'Kabelverriegelung Fehler',
    13 => 'Kabelentriegelung Fehler',
    14 => 'Keine Phase',
    15 => 'Übertemperatur',
);

my %WATTPILOT_MODEL_STATUS = (
    0  => 'Keine Steuerdaten',
    1  => 'Übertemperatur',
    2  => 'Wartet auf Freigabe (RFID/App)',
    3  => 'Lädt (Sofortladen erzwungen)',
    4  => 'Gestoppt (Laden gesperrt)',
    5  => 'Wartet auf Zeitplan',
    6  => 'Ladelimit (kWh) erreicht',
    7  => 'Lädt (Strompreis niedrig)',
    8  => 'Lädt (Testladung)',
    9  => 'Lädt (NextTrip)',
    10 => 'Wartet auf NextTrip',
    11 => 'Wartet auf PV-Überschuss',
    12 => 'Lädt (PV-Überschuss)',
    13 => 'Lädt (Standard-Fallback)',
    14 => 'Lädt (Zeitplan-Fallback)',
    15 => 'Bereit / Standardmodus',
    16 => 'Wartet (Tarif-Fallback)',
    17 => 'Wartet (aWATTar-Fallback)',
    18 => 'Wartet (Auto-Stopp)',
    19 => 'Lädt (Fahrzeug-KeepAlive)',
    20 => 'Lädt (Ladepause deaktiviert)',
    21 => 'Wartet (Kein Auto / Min. Strom)',
    22 => 'Simuliertes Abstecken',
    23 => 'Phasenumschaltung läuft',
    24 => 'Mindest-Pausenzeit aktiv',
    25 => 'Startverzögerung aktiv',
    26 => 'Gestoppt (Wallbox-Fehler)',
    27 => 'Gestoppt (Lastmanagement)',
    28 => 'Gestoppt (OCPP)',
);

sub Wattpilot_Initialize($) {
    my ($hash) = @_;

    $hash->{DefFn}    = \&Wattpilot_Define;
    $hash->{UndefFn}  = \&Wattpilot_Undefine;
    $hash->{SetFn}    = \&Wattpilot_Set;
    $hash->{GetFn}    = \&Wattpilot_Get;
    $hash->{AttrFn}   = \&Wattpilot_Attr;
    $hash->{ReadFn}   = \&Wattpilot_Read;
    $hash->{ReadyFn}  = \&Wattpilot_Ready;

    $hash->{AttrList} =
        "debug:1,0 "
      . "interval:slider,0,5,300 "
      . "update_while_idle:0,1 "
      . "defaultAmp:slider,6,1,32 "
      . "keepalive:slider,60,30,600 "
      . "disable:0,1 "
      . "authHash:auto,pbkdf2,bcrypt "
      . $readingFnAttributes;
}

sub Wattpilot_Define($$) {
    my ($hash, $def) = @_;
    my @a = split("[ \t][ \t]*", $def);

    if (@a < 3) {
        return "Usage: define <name> Wattpilot <IP> [Serial]";
    }

    my $name   = $a[0];
    my $ip     = $a[2];
    my $serial = defined($a[3]) ? $a[3] : undef;

    $hash->{DeviceName}           = "ws:$ip:80/ws";
    $hash->{SERIAL}               = $serial;
    $hash->{MODULE_VERSION}       = "2.1.1";
    $hash->{STATE}                = "Initialized";
    $hash->{header}{'User-Agent'} = 'FHEM';
    $hash->{helper}{reconnects}   = 0;
    $hash->{helper}{backoff}      = 10;
    $hash->{helper}{last_rx}      = 0;
    $hash->{helper}{connect_ts}   = 0;

    $modules{Wattpilot}{defptr}{$name} = $hash;

    RemoveInternalTimer($hash, "Wattpilot_Connect");
    RemoveInternalTimer($hash, "Wattpilot_Watchdog");

    my $password = Wattpilot_GetPassword($hash);
    if (defined($password) && $password ne "") {
        readingsSingleUpdate($hash, "state", "connecting", 1);
        InternalTimer(gettimeofday() + 2, "Wattpilot_Connect", $hash, 0);
        InternalTimer(gettimeofday() + 30, "Wattpilot_Watchdog", $hash, 0);
    } else {
        readingsSingleUpdate($hash, "state", "password missing", 1);
    }
    return undef;
}

sub Wattpilot_Undefine($$) {
    my ($hash, $name) = @_;

    Wattpilot_DeleteStoredSecrets($hash);

    RemoveInternalTimer($hash);
    DevIo_CloseDev($hash);

    delete $modules{Wattpilot}{defptr}{$name};
    return undef;
}

sub Wattpilot_Connect($) {
    my ($hash) = @_;
    my $name = $hash->{NAME};

    return if (Wattpilot_IsDisabled($name));

    my $password = Wattpilot_GetPassword($hash);
    if (!defined($password) || $password eq "") {
        readingsSingleUpdate($hash, "state", "password missing", 1);
        return;
    }

    return if (DevIo_IsOpen($hash) && ReadingsVal($name, "state", "") eq "connected");

    # Falls noch ein haengender/halboffener Socket existiert, sauber schliessen
    if (DevIo_IsOpen($hash)) {
        DevIo_CloseDev($hash);
    }

    $hash->{buffer}             = "";
    $hash->{helper}{connect_ts} = gettimeofday();
    readingsSingleUpdate($hash, "state", "connecting", 1)
      if (ReadingsVal($name, "state", "") ne "connecting");

    Log3 $hash, 3, "Wattpilot ($name) - Connecting to $hash->{DeviceName}";

    DevIo_OpenDev($hash, 0, undef, sub {
        my ($h, $error) = @_;
        if ($error) {
            Log3 $h, 2, "Wattpilot ($h->{NAME}) - Connection error: $error";
            readingsSingleUpdate($h, "state", "disconnected", 1);
            return;
        }
        Wattpilot_DoInit($h);
    });
}

sub Wattpilot_Watchdog($) {
    my ($hash) = @_;
    my $name = $hash->{NAME};

    RemoveInternalTimer($hash, "Wattpilot_Watchdog");
    return if (Wattpilot_IsDisabled($name));

    my $password = Wattpilot_GetPassword($hash);
    if (!defined($password) || $password eq "") {
        return;
    }

    my $now       = gettimeofday();
    my $st        = ReadingsVal($name, "state", $hash->{STATE} // "");
    my $keepalive = AttrNum($name, "keepalive", 180);
    $keepalive    = 60 if ($keepalive < 60);
    my $last_rx   = $hash->{helper}{last_rx} // 0;
    my $conn_ts   = $hash->{helper}{connect_ts} // 0;
    my $need_reconn = 0;
    my $reason      = "";

    if ($st eq "auth_failed" || $st eq "auth_hash_failed") {
        # Bei falschem Passwort nicht endlos spammen
        InternalTimer($now + 300, "Wattpilot_Watchdog", $hash, 0);
        return;
    }

    if ($st eq "connected") {
        if (!DevIo_IsOpen($hash)) {
            $need_reconn = 1;
            $reason      = "socket closed while state=connected";
        } elsif ($last_rx > 0 && ($now - $last_rx) > $keepalive) {
            $need_reconn = 1;
            $reason      = sprintf("no data for %ds (keepalive=%ds)", int($now - $last_rx), $keepalive);
        }
    } else {
        # Haengendes 'opened', 'connecting', 'disconnected' abfangen
        my $backoff = $hash->{helper}{backoff} // 10;
        if (($now - $conn_ts) >= $backoff) {
            $need_reconn = 1;
            $reason      = "stuck in state '$st'";
        }
    }

    if ($need_reconn) {
        $hash->{helper}{reconnects} = ($hash->{helper}{reconnects} // 0) + 1;
        my $backoff = $hash->{helper}{backoff} // 10;
        $hash->{helper}{backoff} = ($backoff < 60) ? ($backoff * 2) : 60;
        $hash->{helper}{backoff} = 60 if ($hash->{helper}{backoff} > 60);

        Log3 $hash, 3, "Wattpilot ($name) - Watchdog reconnect #$hash->{helper}{reconnects} ($reason)";
        DevIo_CloseDev($hash);
        $hash->{buffer} = "";
        Wattpilot_Connect($hash);
    }

    InternalTimer($now + 30, "Wattpilot_Watchdog", $hash, 0);
}

sub Wattpilot_DoInit($) {
    my ($hash) = @_;
    $hash->{helper}{connect_ts} = gettimeofday();
    return undef;
}

# Extrahiert vollstaendige Top-Level JSON-Objekte aus einem TCP/WebSocket-Stream
# (resistent gegen verschachtelte Objekte, Strings mit Klammern und TCP-Fragmentierung).
sub Wattpilot_ExtractJsonObjects($) {
    my ($buf) = @_;
    my @objects;
    my $len       = length($buf);
    my $depth     = 0;
    my $in_str    = 0;
    my $escaped   = 0;
    my $start_idx = -1;
    my $last_end  = 0;

    for (my $i = 0; $i < $len; $i++) {
        my $ch = substr($buf, $i, 1);
        if ($in_str) {
            if ($escaped) {
                $escaped = 0;
            } elsif ($ch eq '\\') {
                $escaped = 1;
            } elsif ($ch eq '"') {
                $in_str = 0;
            }
            next;
        }

        if ($ch eq '"') {
            $in_str = 1 if ($depth > 0);
        } elsif ($ch eq '{') {
            $start_idx = $i if ($depth == 0);
            $depth++;
        } elsif ($ch eq '}') {
            if ($depth > 0) {
                $depth--;
                if ($depth == 0 && $start_idx >= 0) {
                    push @objects, substr($buf, $start_idx, $i - $start_idx + 1);
                    $last_end  = $i + 1;
                    $start_idx = -1;
                }
            }
        }
    }

    my $rest = ($start_idx >= 0) ? substr($buf, $start_idx) : substr($buf, $last_end);
    $rest =~ s/^\s+//;
    return (\@objects, $rest);
}

sub Wattpilot_Read($) {
    my ($hash) = @_;
    my $name = $hash->{NAME};
    my $buf  = DevIo_SimpleRead($hash);

    if (!defined($buf)) {
        Log3 $hash, 3, "Wattpilot ($name) - Connection closed by peer";
        readingsSingleUpdate($hash, "state", "disconnected", 1)
          if (ReadingsVal($name, "state", "") ne "disconnected");
        return "";
    }

    $hash->{helper}{last_rx} = gettimeofday();

    if (defined($hash->{buffer}) && $hash->{buffer} ne "") {
        $buf = $hash->{buffer} . $buf;
        $hash->{buffer} = "";
    }

    my ($objects, $rest) = Wattpilot_ExtractJsonObjects($buf);
    if (length($rest) > 524288) {
        Log3 $name, 2, "Wattpilot ($name) - Dropping oversized incomplete JSON buffer (" . length($rest) . " bytes)";
        $rest = "";
    }
    $hash->{buffer} = $rest;

    foreach my $msg (@{$objects}) {
        Wattpilot_Parse($hash, $msg);
    }
    return "";
}

sub Wattpilot_Parse($$) {
    my ($hash, $msg) = @_;
    my $name = $hash->{NAME};

    Log3 $name, 5, "Wattpilot ($name) - JSON: $msg";

    my $json = eval { decode_json($msg) };
    if ($@ || ref($json) ne 'HASH') {
        Log3 $name, 2, "Wattpilot ($name) - JSON Error: " . ($@ // 'non-object');
        return;
    }

    my $type = $json->{type} // '';
    Log3 $name, 4, "Wattpilot ($name) - Received type: $type";

    if ($type eq 'hello') {
        $hash->{SERIAL}  = $json->{serial} if (!$hash->{SERIAL} && defined $json->{serial});
        $hash->{VERSION} = $json->{version} if (defined $json->{version});
        readingsSingleUpdate($hash, "version", $json->{version}, 1) if (defined $json->{version});
        Log3 $name, 4, "Wattpilot ($name) - Hello received (Version: " . ($json->{version} // '?') . ")";
    } elsif ($type eq 'authRequired') {
        Log3 $name, 4, "Wattpilot ($name) - Auth Required";
        Wattpilot_SendAuth($hash, $json);
    } elsif ($type eq 'authSuccess') {
        Log3 $name, 2, "Wattpilot ($name) - Authentication Successful";
        $hash->{MODULE_VERSION}  = "2.1.1";
        $hash->{helper}{backoff} = 10;
        $hash->{helper}{last_rx} = gettimeofday();
        readingsSingleUpdate($hash, "state", "connected", 1);
        RemoveInternalTimer($hash, "Wattpilot_Watchdog");
        InternalTimer(gettimeofday() + 30, "Wattpilot_Watchdog", $hash, 0);
    } elsif ($type eq 'authError') {
        Log3 $name, 1, "Wattpilot ($name) - Authentication Failed: " . ($json->{message} // "Unknown Error");
        readingsSingleUpdate($hash, "state", "auth_failed", 1);
        DevIo_CloseDev($hash);
    } elsif ($type eq 'fullStatus' || $type eq 'deltaStatus') {
        if (ref($json->{status}) eq 'HASH') {
            $hash->{helper}{is_full_status} = ($type eq 'fullStatus') ? 1 : 0;
            Wattpilot_UpdateReadings($hash, $json->{status});
        }
    } elsif ($type eq 'response') {
        my $ok  = $json->{success};
        my $rid = $json->{requestId} // '?';
        if (defined($ok) && !$ok) {
            my $err = $json->{message} // $json->{error} // 'rejected';
            Log3 $name, 2, "Wattpilot ($name) - Command #$rid rejected: $err";
        } else {
            Log3 $name, 4, "Wattpilot ($name) - Command #$rid acknowledged";
        }
    }
}

sub Wattpilot_BoolText($) {
    my ($val) = @_;
    return ($val) ? 'on' : 'off';
}

sub Wattpilot_BoolYesNo($) {
    my ($val) = @_;
    return ($val) ? 'yes' : 'no';
}

sub Wattpilot_UpdateReadings($$) {
    my ($hash, $status) = @_;
    my $name    = $hash->{NAME};
    my $is_full = delete($hash->{helper}{is_full_status}) // 0;

    my $interval       = AttrNum($name, "interval", 0);
    my $now            = gettimeofday();
    my $last_update    = $hash->{LAST_UPDATE} // 0;
    my $suppress_spam  = (!$is_full && $interval > 0 && ($now - $last_update < $interval));
    my $prev_charging  = (($hash->{helper}{car_state} // 0) == 2) ? 1 : 0;

    readingsBeginUpdate($hash);

    # ================================================================
    # 1. KRITISCHE / NIEDERFREQUENTE STATUS- & KONFIGURATIONS-UPDATES
    #    (werden immer sofort uebernommen)
    # ================================================================

    if (defined $status->{car}) {
        my $car_num = int($status->{car});
        my $car_txt = $WATTPILOT_CAR_STATE{$car_num} // "Unknown";
        readingsBulkUpdate($hash, "CarState", $car_txt);
        $hash->{helper}{need_idle_nrg} = 1 if ($prev_charging && $car_num != 2);
        $hash->{helper}{car_state} = $car_num;
    }

    my $is_charging   = (($hash->{helper}{car_state} // 0) == 2) ? 1 : 0;
    my $need_idle_nrg = $hash->{helper}{need_idle_nrg} // 0;

    if (defined $status->{frc}) {
        my $frc_val = int($status->{frc});
        my $frc_txt = $WATTPILOT_FRC_REV{$frc_val} // $frc_val;
        readingsBulkUpdate($hash, "Laden_starten", $frc_txt);
    }

    if (defined $status->{alw}) {
        readingsBulkUpdate($hash, "Ladefreigabe", Wattpilot_BoolYesNo($status->{alw}));
    }

    if (defined $status->{amp}) {
        readingsBulkUpdate($hash, "Strom", int($status->{amp}));
    }

    if (defined $status->{ama}) {
        readingsBulkUpdate($hash, "Max_Strom", int($status->{ama}));
    }

    if (defined $status->{acu}) {
        readingsBulkUpdate($hash, "Erlaubter_Strom", int($status->{acu}));
    }

    if (defined $status->{adi}) {
        readingsBulkUpdate($hash, "Adapter_16A", Wattpilot_BoolYesNo($status->{adi}));
    }

    if (exists $status->{cbl}) {
        my $cbl = defined($status->{cbl}) ? int($status->{cbl}) : 0;
        readingsBulkUpdate($hash, "Kabel_Max_A", $cbl);
    }

    if (defined $status->{lmo}) {
        my $mode_num  = int($status->{lmo});
        my $mode_text = $WATTPILOT_MODE_REV{$mode_num} // $mode_num;
        readingsBulkUpdate($hash, "Modus", $mode_text);
    }

    if (defined $status->{psm}) {
        my $psm_num = int($status->{psm});
        readingsBulkUpdate($hash, "Phasenmodus", $WATTPILOT_PSM_REV{$psm_num} // $psm_num);
    }

    if (defined $status->{pnp}) {
        readingsBulkUpdate($hash, "Aktive_Phasen", int($status->{pnp}));
    }

    if (defined $status->{ftt}) {
        my $secs = int($status->{ftt});
        my $h    = int($secs / 3600);
        my $m    = int(($secs % 3600) / 60);
        readingsBulkUpdate($hash, "Zeit_NextTrip", sprintf("%02d:%02d", $h, $m));
    }

    if (defined $status->{fte} && $status->{fte} =~ /^\d+(?:\.\d+)?$/) {
        readingsBulkUpdate($hash, "Energie_NextTrip", sprintf("%.2f", $status->{fte} / 1000));
    }

    if (defined $status->{cco} && $status->{cco} =~ /^\d+(?:\.\d+)?$/) {
        readingsBulkUpdate($hash, "Auto_Verbrauch_100km", sprintf("%.1f", $status->{cco}));
    }

    if (exists $status->{dwo}) {
        my $dwo_kwh = (defined($status->{dwo}) && $status->{dwo} > 0)
          ? sprintf("%.1f", $status->{dwo} / 1000)
          : "0";
        readingsBulkUpdate($hash, "Ladelimit_kWh", $dwo_kwh);
    }

    # --- Fronius PV-Ueberschuss & Speicher-Integration ---
    if (defined $status->{fup}) {
        readingsBulkUpdate($hash, "PV_Ueberschuss", Wattpilot_BoolText($status->{fup}));
    }
    if (defined $status->{fst}) {
        readingsBulkUpdate($hash, "PV_Startleistung", int($status->{fst}));
    }
    if (defined $status->{fam}) {
        readingsBulkUpdate($hash, "PV_Batterie_Schwelle", int($status->{fam}));
    }
    if (defined $status->{fot}) {
        readingsBulkUpdate($hash, "Ohmpilot_Schwelle", int($status->{fot}));
    }
    if (defined $status->{fap}) {
        readingsBulkUpdate($hash, "Ladepausen", Wattpilot_BoolText($status->{fap}));
    }
    if (defined $status->{fre}) {
        readingsBulkUpdate($hash, "Im_Eco_Bleiben", Wattpilot_BoolText($status->{fre}));
    }
    if (defined $status->{fzf}) {
        readingsBulkUpdate($hash, "Nulleinspeisung", Wattpilot_BoolText($status->{fzf}));
    }
    if (defined $status->{fmt}) {
        readingsBulkUpdate($hash, "Mindestladezeit_Min", int(($status->{fmt} / 60000) + 0.5));
    }

    # --- Verriegelung, Zugang, LED, RFID ---
    if (defined $status->{ust}) {
        my $ust_num = int($status->{ust});
        readingsBulkUpdate($hash, "Kabelverriegelung", $WATTPILOT_UST_REV{$ust_num} // $ust_num);
    }
    if (defined $status->{upo}) {
        readingsBulkUpdate($hash, "Stromausfall_Entriegeln", Wattpilot_BoolText($status->{upo}));
    }
    if (defined $status->{acs}) {
        my $acs_num = int($status->{acs});
        readingsBulkUpdate($hash, "Zugang", $WATTPILOT_ACS_REV{$acs_num} // $acs_num);
    }
    if (defined $status->{lbr}) {
        my $pct = int(($status->{lbr} * 100 / 255) + 0.5);
        readingsBulkUpdate($hash, "LED_Helligkeit", $pct);
    }
    if (defined $status->{lse}) {
        readingsBulkUpdate($hash, "LED_Energiesparen", Wattpilot_BoolText($status->{lse}));
    }
    # --- RFID-Ladekarten (10 Slots: c0..c9, Fallback cards-Array, trx, lrc, lrr) ---
    my @rfid_lt = localtime();
    my $rfid_ts = sprintf("%02d.%02d. %02d:%02d", $rfid_lt[3], $rfid_lt[4] + 1, $rfid_lt[2], $rfid_lt[1]);
    my $rfid_ts_s = sprintf("%02d.%02d. %02d:%02d:%02d", $rfid_lt[3], $rfid_lt[4] + 1, $rfid_lt[2], $rfid_lt[1], $rfid_lt[0]);

    for (my $i = 0; $i < 10; $i++) {
        my $slot = $i + 1;
        if (exists $status->{"c${i}i"}) {
            readingsBulkUpdate($hash, "RFID_Karte_${slot}_Aktiv", Wattpilot_BoolYesNo($status->{"c${i}i"}));
        }
        if (exists $status->{"c${i}n"}) {
            my $cn = defined($status->{"c${i}n"}) ? $status->{"c${i}n"} : "n/a";
            readingsBulkUpdate($hash, "RFID_Karte_${slot}_Name", $cn);
        }
        if (exists $status->{"c${i}e"}) {
            my $ce = defined($status->{"c${i}e"}) ? ($status->{"c${i}e"} / 1000) : 0;
            readingsBulkUpdate($hash, "RFID_Karte_${slot}_kWh", sprintf("%.2f", $ce));
        }
    }
    if (defined $status->{cards} && ref($status->{cards}) eq 'ARRAY') {
        my @cards = @{$status->{cards}};
        for (my $i = 0; $i < scalar(@cards) && $i < 10; $i++) {
            next if (ref($cards[$i]) ne 'HASH');
            my $slot = $i + 1;
            readingsBulkUpdate($hash, "RFID_Karte_${slot}_Aktiv", Wattpilot_BoolYesNo($cards[$i]->{cardId}));
            readingsBulkUpdate($hash, "RFID_Karte_${slot}_Name",  $cards[$i]->{name} // "Karte $slot");
            readingsBulkUpdate($hash, "RFID_Karte_${slot}_kWh",   sprintf("%.2f", ($cards[$i]->{energy} // 0) / 1000));
        }
    }

    if (exists $status->{trx}) {
        my $raw_trx  = $status->{trx};
        my $prev_trx = $hash->{helper}{active_trx} // -1;
        if (!defined($raw_trx) || $raw_trx eq '') {
            readingsBulkUpdate($hash, "RFID_Karte",      "keine");
            readingsBulkUpdate($hash, "RFID_Aktiv_Slot", 0);
            readingsBulkUpdate($hash, "RFID_Aktiv_Name", "keine");
            readingsBulkUpdate($hash, "RFID_Aktiv_Seit", "-");
            $hash->{helper}{active_trx} = 0;
        } elsif ($raw_trx =~ /^\d+$/ && int($raw_trx) >= 1 && int($raw_trx) <= 10) {
            my $slot  = int($raw_trx);
            my $idx   = $slot - 1;
            my $cname = defined($status->{"c${idx}n"})
              ? $status->{"c${idx}n"}
              : ReadingsVal($name, "RFID_Karte_${slot}_Name", "Karte $slot");
            readingsBulkUpdate($hash, "RFID_Karte",      $slot);
            readingsBulkUpdate($hash, "RFID_Aktiv_Slot", $slot);
            readingsBulkUpdate($hash, "RFID_Aktiv_Name", $cname);
            if ($prev_trx != $slot) {
                readingsBulkUpdate($hash, "RFID_Aktiv_Seit",          $rfid_ts);
                readingsBulkUpdate($hash, "RFID_Karte_${slot}_Zuletzt", $rfid_ts);
            }
            $hash->{helper}{active_trx} = $slot;
        } else {
            readingsBulkUpdate($hash, "RFID_Karte",      $raw_trx);
            readingsBulkUpdate($hash, "RFID_Aktiv_Slot", 0);
            readingsBulkUpdate($hash, "RFID_Aktiv_Name", ($raw_trx eq '0' ? "Ohne Karte (Offen)" : $raw_trx));
            $hash->{helper}{active_trx} = 0;
        }
    }
    if (exists $status->{lrc} && defined($status->{lrc}) && $status->{lrc} =~ /^\d+$/) {
        my $slot = int($status->{lrc}) + 1;
        if (!$is_full && $slot >= 1 && $slot <= 10) {
            readingsBulkUpdate($hash, "RFID_Karte_${slot}_Zuletzt", $rfid_ts);
        }
    }
    if (exists $status->{lrr} && defined($status->{lrr})) {
        if (!$is_full && ($hash->{helper}{last_lrr} // -1) != $status->{lrr}) {
            readingsBulkUpdate($hash, "RFID_Letzter_Scan", $rfid_ts_s);
        }
        $hash->{helper}{last_lrr} = $status->{lrr};
    }

    # --- Fehler & Detail-Status ---
    if (defined $status->{err}) {
        my $err_num = int($status->{err});
        readingsBulkUpdate($hash, "Fehler_Code", $err_num);
        readingsBulkUpdate($hash, "Fehler", $WATTPILOT_ERR_MAP{$err_num} // "Fehler $err_num");
    }
    if (defined $status->{modelStatus}) {
        my $ms_num = int($status->{modelStatus});
        readingsBulkUpdate($hash, "Status_Grund", $WATTPILOT_MODEL_STATUS{$ms_num} // "Status $ms_num");
    }

    # ================================================================
    # 2. HOCHFREQUENTE MESSWERTE (ratenlimitiert ueber Attribut interval)
    #    Bei fullStatus oder Ladeende (prev_charging) immer einmal sauber
    #    aktualisieren, damit power sicher auf 0.00 zurueckfaellt.
    # ================================================================
    my $has_hf = (
        defined($status->{nrg})
     || defined($status->{wh})
     || defined($status->{eto})
     || defined($status->{tma})
     || defined($status->{rssi})
     || defined($status->{fhz})
     || defined($status->{fbuf_ohmpilotTemperature})
    );

    my $update_while_idle = AttrNum($name, "update_while_idle", 0);
    my $allow_hf          = ($is_full || $prev_charging || $need_idle_nrg || !$suppress_spam);

    if ($has_hf && $allow_hf) {
        my $did_hf = 0;

        # Energie-Zaehler & Diagnose-Werte (auch bei Idle einmalig / im Intervall)
        if (defined $status->{eto}) {
            readingsBulkUpdate($hash, "EnergyTotal", sprintf("%.2f", $status->{eto} / 1000));
            $did_hf = 1;
        }
        if (defined $status->{wh}) {
            readingsBulkUpdate($hash, "Energie_seit_Anstecken", sprintf("%.2f", $status->{wh}));
            $did_hf = 1;
        }
        if (defined $status->{tma} && ref($status->{tma}) eq 'ARRAY') {
            my @tma = @{$status->{tma}};
            readingsBulkUpdate($hash, "Temp_Platine", sprintf("%.1f", $tma[0]))
              if (defined $tma[0]);
            readingsBulkUpdate($hash, "Temp_Anschluss", sprintf("%.1f", $tma[1]))
              if (defined $tma[1]);
            $did_hf = 1;
        }
        if (defined $status->{rssi}) {
            readingsBulkUpdate($hash, "WLAN_RSSI", int($status->{rssi}));
            $did_hf = 1;
        }
        if (defined $status->{fbuf_ohmpilotTemperature}) {
            readingsBulkUpdate($hash, "Ohmpilot_Temp", sprintf("%.1f", $status->{fbuf_ohmpilotTemperature}));
            $did_hf = 1;
        }

        # Hochfrequente Netz-/Phasenwerte (Spannung/Strom/Leistung/Frequenz)
        if ($is_full || $is_charging || $prev_charging || $need_idle_nrg || $update_while_idle) {
            if (defined $status->{nrg} && ref($status->{nrg}) eq 'ARRAY') {
                my @nrg = @{$status->{nrg}};
                if (@nrg > 11) {
                    readingsBulkUpdate($hash, "Voltage_L1", sprintf("%.2f", $nrg[0]));
                    readingsBulkUpdate($hash, "Voltage_L2", sprintf("%.2f", $nrg[1]));
                    readingsBulkUpdate($hash, "Voltage_L3", sprintf("%.2f", $nrg[2]));
                    readingsBulkUpdate($hash, "Current_L1", sprintf("%.2f", $nrg[4]));
                    readingsBulkUpdate($hash, "Current_L2", sprintf("%.2f", $nrg[5]));
                    readingsBulkUpdate($hash, "Current_L3", sprintf("%.2f", $nrg[6]));
                    readingsBulkUpdate($hash, "Power_L1",   sprintf("%.2f", $nrg[7]));
                    readingsBulkUpdate($hash, "Power_L2",   sprintf("%.2f", $nrg[8]));
                    readingsBulkUpdate($hash, "Power_L3",   sprintf("%.2f", $nrg[9]));
                    readingsBulkUpdate($hash, "power",      sprintf("%.2f", $nrg[11]));
                    $hash->{helper}{need_idle_nrg} = 0 if (!$is_charging);
                    $did_hf = 1;
                }
            }
            if (defined $status->{fhz}) {
                readingsBulkUpdate($hash, "Netzfrequenz", sprintf("%.2f", $status->{fhz}));
                $did_hf = 1;
            }
        }

        $hash->{LAST_UPDATE} = $now if ($did_hf && !$is_full);
    }

    readingsEndUpdate($hash, 1);
}

sub Wattpilot_SendAuth($$) {
    my ($hash, $json) = @_;
    my $name     = $hash->{NAME};
    my $password = Wattpilot_GetPassword($hash);
    my $serial   = $hash->{SERIAL};

    if (!$password || !$serial) {
        Log3 $name, 1, "Wattpilot ($name) - Missing Password or Serial for authentication";
        return;
    }

    my $mode = eval { Wattpilot_GetAuthHashMode($hash, $json) };
    if ($@) {
        Log3 $name, 1, "Wattpilot ($name) - Failed to determine auth mode: $@";
        return;
    }
    $hash->{helper}{authHashMode} = $mode;

    my $password_hash = eval {
        Wattpilot_DerivePasswordHash($hash, $password, $serial);
    };
    if ($@) {
        Log3 $name, 1, "Wattpilot ($name) - Password hash derivation failed ($mode): $@";
        readingsSingleUpdate($hash, "state", "auth_hash_failed", 1);
        return;
    }

    Wattpilot_SetStoredPasswordHash($hash, $password_hash);

    my $token1 = $json->{token1};
    my $token2 = $json->{token2};

    my $random_bytes = '';
    for (my $i = 0; $i < 16; $i++) {
        $random_bytes .= chr(int(rand(256)));
    }
    my $token3 = unpack 'H*', $random_bytes;

    my $hash1      = sha256_hex($token1 . $password_hash);
    my $final_hash = sha256_hex($token3 . $token2 . $hash1);

    my $auth_response = {
        type   => "auth",
        token3 => $token3,
        hash   => $final_hash,
    };

    my $msg = encode_json($auth_response);
    Log3 $name, 3, "Wattpilot ($name) - Sending Auth Response using mode=$mode";
    DevIo_SimpleWrite($hash, $msg, 0);

    readingsSingleUpdate($hash, "authHashMode", $mode, 1);
}

sub Wattpilot_BcryptPasswordHash($$$) {
    my ($hash, $password, $serial) = @_;
    my $name = $hash->{NAME};

    die "Crypt::Bcrypt not installed"
      unless defined &bcrypt;

    my $cost            = AttrVal($name, "authHashCost", 8);
    my $password_sha256 = sha256_hex($password);
    my $salt_raw        = Wattpilot_BcryptSerialRawSalt($serial, 16);
    my $full            = bcrypt($password_sha256, '2a', $cost, $salt_raw);

    Log3 $name, 5, "Wattpilot ($name) - bcrypt generated";

    $full =~ /^\$2[abxy]\$\d\d\$[\.\/A-Za-z0-9]{22}([\.\/A-Za-z0-9]{31})$/
      or die "Unexpected bcrypt output format";

    return $1;
}

sub Wattpilot_DerivePasswordHash($$$) {
    my ($hash, $password, $serial) = @_;
    my $mode = $hash->{helper}{authHashMode} // "pbkdf2";

    if ($mode eq "pbkdf2") {
        my $h_args     = { sha_size => 512 };
        my $pbkdf2_obj = Crypt::PBKDF2->new(
            hash_class => 'HMACSHA2',
            hash_args  => $h_args,
            iterations => 100000,
            output_len => 24
        );
        return $pbkdf2_obj->PBKDF2_base64($serial, $password);
    } elsif ($mode eq "bcrypt") {
        return Wattpilot_BcryptPasswordHash($hash, $password, $serial);
    }

    die "Unsupported authHash mode: $mode";
}

sub Wattpilot_BcryptSerialRawSalt($$) {
    my ($serial, $length) = @_;

    die "Check serial - should be digits only"
      unless defined($serial) && $serial =~ /^\d+$/;

    my @vals = map { ord($_) - ord('0') } split //, $serial;
    die "Serial too long" if scalar(@vals) > $length;

    my @bytes = ((0) x ($length - scalar(@vals)), @vals);
    return pack('C*', @bytes);
}

sub Wattpilot_ParseOnOff($) {
    my ($val) = @_;
    return undef if (!defined $val);
    return JSON::true  if ($val =~ /^(on|true|1)$/i);
    return JSON::false if ($val =~ /^(off|false|0)$/i);
    return undef;
}

sub Wattpilot_Set($@) {
    my ($hash, @a) = @_;
    my $name = $hash->{NAME};
    my $cmd  = $a[1];
    my $val  = $a[2];

    return "Device is disabled" if (Wattpilot_IsDisabled($name));

    my $usage =
        "Unknown argument " . ($cmd // '?') . ", choose one of "
      . "Laden_starten:Start,Stop,ForceOn "
      . "Strom:slider,6,1,32 "
      . "Max_Strom:slider,6,1,32 "
      . "Modus:Default,Eco,NextTrip "
      . "Phasenmodus:Auto,1-phasig,3-phasig "
      . "Zeit_NextTrip "
      . "Energie_NextTrip "
      . "Auto_Verbrauch_100km:slider,1,1,50 "
      . "Ladelimit_kWh:slider,0,1,100 "
      . "PV_Ueberschuss:on,off "
      . "PV_Startleistung:slider,1000,100,6000 "
      . "PV_Batterie_Schwelle:slider,0,5,100 "
      . "Ohmpilot_Schwelle:slider,0,5,80 "
      . "Ladepausen:on,off "
      . "Im_Eco_Bleiben:on,off "
      . "Nulleinspeisung:on,off "
      . "Mindestladezeit_Min:slider,1,1,60 "
      . "Kabelverriegelung:Normal,AutoUnlock,Immer_Verriegelt "
      . "Stromausfall_Entriegeln:on,off "
      . "Zugang:Offen,Authentifizierung "
      . "LED_Helligkeit:slider,0,5,100 "
      . "LED_Energiesparen:on,off "
      . "RFID_Aktivieren:0,1,2,3,4,5,6,7,8,9,10 "
      . "RFID_Anlernen:1,2,3,4,5,6,7,8,9,10 "
      . "RFID_Name "
      . "RFID_Reset_Energie:1,2,3,4,5,6,7,8,9,10 "
      . "RFID_Loeschen:1,2,3,4,5,6,7,8,9,10 "
      . "reconnect:noArg "
      . "Password";

    return $usage if (!defined $cmd || $cmd eq '?');

    if ($cmd eq 'Password') {
        return "Usage: set $name Password <secret>" if (!defined($val) || $val eq "");

        my $key = "Wattpilot_" . $name . "_password";
        my $err = setKeyValue($key, $val);
        return "failed to store password: $err" if defined($err);

        my $hashkey = "Wattpilot_" . $name . "_passwordhash";
        setKeyValue($hashkey, undef);

        readingsSingleUpdate($hash, "state", "password stored", 1);

        RemoveInternalTimer($hash);
        DevIo_CloseDev($hash);
        $hash->{helper}{backoff} = 10;
        InternalTimer(gettimeofday() + 1, "Wattpilot_Connect", $hash, 0);
        InternalTimer(gettimeofday() + 30, "Wattpilot_Watchdog", $hash, 0);
        return undef;
    }

    if ($cmd eq 'reconnect') {
        Log3 $hash, 3, "Wattpilot ($name) - Manual reconnect requested";
        $hash->{MODULE_VERSION} = "2.1.1";
        RemoveInternalTimer($hash, "Wattpilot_Connect");
        RemoveInternalTimer($hash, "Wattpilot_Watchdog");
        DevIo_CloseDev($hash);
        $hash->{buffer}          = "";
        $hash->{helper}{backoff} = 10;
        InternalTimer(gettimeofday() + 1, "Wattpilot_Connect", $hash, 0);
        InternalTimer(gettimeofday() + 30, "Wattpilot_Watchdog", $hash, 0);
        return undef;
    }

    if ($cmd eq 'Laden_starten') {
        return "Usage: set $name Laden_starten <Start|Stop|ForceOn>"
          if (!defined $val || !exists $WATTPILOT_FRC_MAP{$val});
        return Wattpilot_SendSecure($hash, "frc", int($WATTPILOT_FRC_MAP{$val}));
    } elsif ($cmd eq 'Strom') {
        return "Usage: set $name Strom <6-32>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 6 || $val > 32);
        return Wattpilot_SendSecure($hash, "amp", int($val));
    } elsif ($cmd eq 'Max_Strom') {
        return "Usage: set $name Max_Strom <6-32>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 6 || $val > 32);
        return Wattpilot_SendSecure($hash, "ama", int($val));
    } elsif ($cmd eq 'Modus') {
        return "Usage: set $name Modus <Default|Eco|NextTrip>"
          if (!defined $val || !exists $WATTPILOT_MODE_MAP{$val});
        return Wattpilot_SendSecure($hash, "lmo", int($WATTPILOT_MODE_MAP{$val}));
    } elsif ($cmd eq 'Phasenmodus') {
        return "Usage: set $name Phasenmodus <Auto|1-phasig|3-phasig>"
          if (!defined $val || !exists $WATTPILOT_PSM_MAP{$val});
        return Wattpilot_SendSecure($hash, "psm", int($WATTPILOT_PSM_MAP{$val}));
    } elsif ($cmd eq 'Zeit_NextTrip') {
        return "Usage: set $name Zeit_NextTrip <hh:mm>"
          if (!defined $val || $val !~ /^([0-1]?[0-9]|2[0-3]):([0-5][0-9])$/);
        my ($h, $m) = split(':', $val);
        my $seconds = ($h * 3600) + ($m * 60);
        return Wattpilot_SendSecure($hash, "ftt", int($seconds));
    } elsif ($cmd eq 'Energie_NextTrip') {
        return "Usage: set $name Energie_NextTrip <0.1-200 kWh>"
          if (!defined $val || $val !~ /^\d+(?:\.\d+)?$/ || $val < 0.1 || $val > 200);
        return Wattpilot_SendSecure($hash, "fte", int($val * 1000 + 0.5));
    } elsif ($cmd eq 'Auto_Verbrauch_100km') {
        return "Usage: set $name Auto_Verbrauch_100km <1-50 kWh/100km>"
          if (!defined $val || $val !~ /^\d+(?:\.\d+)?$/ || $val < 1 || $val > 50);
        return Wattpilot_SendSecure($hash, "cco", $val + 0);
    } elsif ($cmd eq 'Ladelimit_kWh') {
        return "Usage: set $name Ladelimit_kWh <0-100 kWh (0=Aus)>"
          if (!defined $val || $val !~ /^\d+(?:\.\d+)?$/ || $val < 0 || $val > 100);
        my $wh = ($val == 0) ? undef : int($val * 1000 + 0.5);
        return Wattpilot_SendSecure($hash, "dwo", $wh);
    } elsif ($cmd eq 'PV_Ueberschuss') {
        my $b = Wattpilot_ParseOnOff($val);
        return "Usage: set $name PV_Ueberschuss <on|off>" if (!defined $b);
        return Wattpilot_SendSecure($hash, "fup", $b);
    } elsif ($cmd eq 'PV_Startleistung') {
        return "Usage: set $name PV_Startleistung <1000-6000 W>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 1000 || $val > 6000);
        return Wattpilot_SendSecure($hash, "fst", int($val));
    } elsif ($cmd eq 'PV_Batterie_Schwelle') {
        return "Usage: set $name PV_Batterie_Schwelle <0-100 %>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 0 || $val > 100);
        return Wattpilot_SendSecure($hash, "fam", int($val));
    } elsif ($cmd eq 'Ohmpilot_Schwelle') {
        return "Usage: set $name Ohmpilot_Schwelle <0-80 °C>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 0 || $val > 80);
        return Wattpilot_SendSecure($hash, "fot", int($val));
    } elsif ($cmd eq 'Ladepausen') {
        my $b = Wattpilot_ParseOnOff($val);
        return "Usage: set $name Ladepausen <on|off>" if (!defined $b);
        return Wattpilot_SendSecure($hash, "fap", $b);
    } elsif ($cmd eq 'Im_Eco_Bleiben') {
        my $b = Wattpilot_ParseOnOff($val);
        return "Usage: set $name Im_Eco_Bleiben <on|off>" if (!defined $b);
        return Wattpilot_SendSecure($hash, "fre", $b);
    } elsif ($cmd eq 'Nulleinspeisung') {
        my $b = Wattpilot_ParseOnOff($val);
        return "Usage: set $name Nulleinspeisung <on|off>" if (!defined $b);
        return Wattpilot_SendSecure($hash, "fzf", $b);
    } elsif ($cmd eq 'Mindestladezeit_Min') {
        return "Usage: set $name Mindestladezeit_Min <1-60 Min>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 1 || $val > 60);
        return Wattpilot_SendSecure($hash, "fmt", int($val * 60000));
    } elsif ($cmd eq 'Kabelverriegelung') {
        return "Usage: set $name Kabelverriegelung <Normal|AutoUnlock|Immer_Verriegelt>"
          if (!defined $val || !exists $WATTPILOT_UST_MAP{$val});
        return Wattpilot_SendSecure($hash, "ust", int($WATTPILOT_UST_MAP{$val}));
    } elsif ($cmd eq 'Stromausfall_Entriegeln') {
        my $b = Wattpilot_ParseOnOff($val);
        return "Usage: set $name Stromausfall_Entriegeln <on|off>" if (!defined $b);
        return Wattpilot_SendSecure($hash, "upo", $b);
    } elsif ($cmd eq 'Zugang') {
        return "Usage: set $name Zugang <Offen|Authentifizierung>"
          if (!defined $val || !exists $WATTPILOT_ACS_MAP{$val});
        return Wattpilot_SendSecure($hash, "acs", int($WATTPILOT_ACS_MAP{$val}));
    } elsif ($cmd eq 'LED_Helligkeit') {
        return "Usage: set $name LED_Helligkeit <0-100 %>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 0 || $val > 100);
        return Wattpilot_SendSecure($hash, "lbr", int(($val * 255 / 100) + 0.5));
    } elsif ($cmd eq 'LED_Energiesparen') {
        my $b = Wattpilot_ParseOnOff($val);
        return "Usage: set $name LED_Energiesparen <on|off>" if (!defined $b);
        return Wattpilot_SendSecure($hash, "lse", $b);
    } elsif ($cmd eq 'RFID_Aktivieren') {
        return "Usage: set $name RFID_Aktivieren <0-10 (0=Abmelden)>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 0 || $val > 10);
        my $trx_val = ($val == 0) ? undef : int($val);
        return Wattpilot_SendSecure($hash, "trx", $trx_val);
    } elsif ($cmd eq 'RFID_Anlernen') {
        return "Usage: set $name RFID_Anlernen <1-10>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 1 || $val > 10);
        return Wattpilot_SendSecure($hash, "lrn", int($val - 1));
    } elsif ($cmd eq 'RFID_Name') {
        return "Usage: set $name RFID_Name <1-10> <Name>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 1 || $val > 10 || scalar(@a) < 4);
        my $cname = join(' ', @a[3 .. $#a]);
        $cname =~ s/^\s+|\s+$//g;
        return "Usage: set $name RFID_Name <1-10> <Name>" if ($cname eq '');
        $cname = substr($cname, 0, 24);
        return Wattpilot_SendSecure($hash, "c" . ($val - 1) . "n", $cname);
    } elsif ($cmd eq 'RFID_Reset_Energie') {
        return "Usage: set $name RFID_Reset_Energie <1-10>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 1 || $val > 10);
        return Wattpilot_SendSecure($hash, "c" . ($val - 1) . "e", int(0));
    } elsif ($cmd eq 'RFID_Loeschen') {
        return "Usage: set $name RFID_Loeschen <1-10>"
          if (!defined $val || $val !~ /^\d+$/ || $val < 1 || $val > 10);
        return Wattpilot_SendSecure($hash, "del", int($val - 1));
    }

    return $usage;
}

sub Wattpilot_SendSecure($$$) {
    my ($hash, $key, $val) = @_;
    my $name = $hash->{NAME};

    if (!DevIo_IsOpen($hash) || ReadingsVal($name, "state", "") ne "connected") {
        Log3 $name, 2, "Wattpilot ($name) - Cannot send '$key', not connected";
        return "Wattpilot ($name) is not connected";
    }

    my $stored_hash = Wattpilot_GetPasswordHash($hash);
    if (!$stored_hash) {
        Log3 $name, 1, "Wattpilot ($name) - Cannot send command, missing stored password hash.";
        return "Missing stored password hash";
    }

    $hash->{msg_id} = 0 if (!defined $hash->{msg_id});
    $hash->{msg_id}++;
    my $requestId = $hash->{msg_id};

    my $payload = {
        type      => "setValue",
        requestId => int($requestId),
        key       => $key,
        value     => $val,
    };

    my $payload_str = encode_json($payload);
    my $hmac        = hmac_sha256_hex($payload_str, $stored_hash);

    my $secure_msg = {
        type      => "securedMsg",
        data      => $payload_str,
        requestId => "${requestId}sm",
        hmac      => $hmac,
    };

    my $final_msg = encode_json($secure_msg);
    my $val_log   = !defined($val) ? "null" : (JSON::is_bool($val) ? ($val ? "true" : "false") : $val);
    Log3 $name, 3, "Wattpilot ($name) - Set $key -> $val_log";
    Log3 $name, 5, "Wattpilot ($name) - Sending Secure Msg: $final_msg";
    DevIo_SimpleWrite($hash, $final_msg, 0);
    return undef;
}

sub Wattpilot_Get($@) {
    my ($hash, @a) = @_;
    my $name = $hash->{NAME};
    my $cmd  = $a[1] // '';

    return "Unknown argument $cmd, choose one of status:noArg" if ($cmd ne 'status');

    my $now     = gettimeofday();
    my $last_rx = $hash->{helper}{last_rx} // 0;
    my $age     = ($last_rx > 0) ? sprintf("%d s", int($now - $last_rx)) : "nie";

    my @rfid_list;
    for (my $s = 1; $s <= 10; $s++) {
        next if (ReadingsVal($name, "RFID_Karte_${s}_Aktiv", "no") ne "yes");
        my $cn  = ReadingsVal($name, "RFID_Karte_${s}_Name", "Karte $s");
        my $kwh = ReadingsVal($name, "RFID_Karte_${s}_kWh",  "0.00");
        push @rfid_list, "#$s $cn ($kwh kWh)";
    }
    my $rfid_str = scalar(@rfid_list) ? join(", ", @rfid_list) : "keine";

    return sprintf(
        "Wattpilot %s (Modul v%s, Firmware %s)\n"
      . "Verbindung: %s | Letztes Paket vor: %s | Reconnects: %d | WLAN: %s dBm\n"
      . "Status: %s (%s) | Freigabe: %s | Modus: %s | Phasen: %s (aktiv %s)\n"
      . "Strom: %s A (erlaubt %s A, Max %s A) | Leistung: %s W | Session: %s Wh\n"
      . "PV-Überschuss: %s (Start %s W, Batterie_Schwelle %s %%, Ohmpilot %s °C / Ist %s °C)\n"
      . "NextTrip: %s (%s kWh) | Ladelimit: %s kWh | Kabel: %s | Fehler: %s\n"
      . "RFID aktiv: %s | Karten: %s\n"
      . "Temperatur: Platine %s °C / Anschluss %s °C",
        $name,
        $hash->{MODULE_VERSION} // '2.1.1',
        ReadingsVal($name, "version", "?"),
        ReadingsVal($name, "state", "?"),
        $age,
        $hash->{helper}{reconnects} // 0,
        ReadingsVal($name, "WLAN_RSSI", "?"),
        ReadingsVal($name, "CarState", "?"),
        ReadingsVal($name, "Status_Grund", "?"),
        ReadingsVal($name, "Laden_starten", "?"),
        ReadingsVal($name, "Modus", "?"),
        ReadingsVal($name, "Phasenmodus", "?"),
        ReadingsVal($name, "Aktive_Phasen", "?"),
        ReadingsVal($name, "Strom", "?"),
        ReadingsVal($name, "Erlaubter_Strom", "?"),
        ReadingsVal($name, "Max_Strom", "?"),
        ReadingsVal($name, "power", "0"),
        ReadingsVal($name, "Energie_seit_Anstecken", "0"),
        ReadingsVal($name, "PV_Ueberschuss", "?"),
        ReadingsVal($name, "PV_Startleistung", "?"),
        ReadingsVal($name, "PV_Batterie_Schwelle", "?"),
        ReadingsVal($name, "Ohmpilot_Schwelle", "?"),
        ReadingsVal($name, "Ohmpilot_Temp", "?"),
        ReadingsVal($name, "Zeit_NextTrip", "?"),
        ReadingsVal($name, "Energie_NextTrip", "?"),
        ReadingsVal($name, "Ladelimit_kWh", "0"),
        ReadingsVal($name, "Kabelverriegelung", "?"),
        ReadingsVal($name, "Fehler", "?"),
        ReadingsVal($name, "RFID_Aktiv_Name", "keine"),
        $rfid_str,
        ReadingsVal($name, "Temp_Platine", "?"),
        ReadingsVal($name, "Temp_Anschluss", "?")
    );
}

sub Wattpilot_Ready($) {
    my ($hash) = @_;
    my $name = $hash->{NAME};
    return 0 if (Wattpilot_IsDisabled($name));

    my $st = ReadingsVal($name, "state", $hash->{STATE} // "");
    if ($st eq "disconnected" || ($hash->{STATE} // "") eq "disconnected") {
        return DevIo_OpenDev($hash, 1, undef, sub {
            my ($h, $error) = @_;
            return if ($error);
            Wattpilot_DoInit($h);
        });
    }
    return 0;
}

sub Wattpilot_Attr(@) {
    my ($cmd, $name, $attrName, $attrVal) = @_;
    my $hash = $defs{$name};
    return undef if (!$hash);

    if ($attrName eq "disable") {
        if ($cmd eq "set" && defined($attrVal) && $attrVal eq "1") {
            RemoveInternalTimer($hash);
            DevIo_CloseDev($hash);
            readingsSingleUpdate($hash, "state", "disabled", 1);
        } elsif ($cmd eq "del" || (defined($attrVal) && $attrVal eq "0")) {
            return undef if (!$init_done);
            return undef if (DevIo_IsOpen($hash) && ReadingsVal($name, "state", "") eq "connected");
            RemoveInternalTimer($hash, "Wattpilot_Connect");
            RemoveInternalTimer($hash, "Wattpilot_Watchdog");
            my $password = Wattpilot_GetPassword($hash);
            if (defined($password) && $password ne "") {
                readingsSingleUpdate($hash, "state", "disconnected", 1);
                $hash->{helper}{backoff} = 10;
                InternalTimer(gettimeofday() + 1, "Wattpilot_Connect", $hash, 0);
                InternalTimer(gettimeofday() + 30, "Wattpilot_Watchdog", $hash, 0);
            } else {
                readingsSingleUpdate($hash, "state", "password missing", 1);
            }
        }
    }

    return undef;
}

sub Wattpilot_IsDisabled($) {
    my ($name) = @_;
    return AttrVal($name, "disable", 0);
}

sub Wattpilot_GetAuthHashMode($$) {
    my ($hash, $json) = @_;
    my $name = $hash->{NAME};

    my $attr_mode   = AttrVal($name, "authHash", "auto");
    my $device_mode = lc($json->{hash} // "");

    return $attr_mode if ($attr_mode ne "auto");
    return "bcrypt"   if ($device_mode eq "bcrypt");
    return "pbkdf2";
}

sub Wattpilot_GetPassword {
    my ($hash) = @_;
    my $name = $hash->{NAME};
    my $key  = "Wattpilot_" . $name . "_password";

    my ($err, $value) = getKeyValue($key);
    if (defined $err) {
        Log3 $name, 1, "Wattpilot ($name) - could not read password: $err";
        return undef;
    }
    return $value;
}

sub Wattpilot_GetPasswordHash {
    my ($hash) = @_;
    my $name = $hash->{NAME};
    my $key  = "Wattpilot_" . $name . "_passwordhash";

    my ($err, $value) = getKeyValue($key);
    if (defined $err) {
        Log3 $name, 1, "Wattpilot ($name) - could not read password hash: $err";
        return undef;
    }
    return $value;
}

sub Wattpilot_SetStoredPasswordHash {
    my ($hash, $password_hash) = @_;
    my $name = $hash->{NAME};
    my $key  = "Wattpilot_" . $name . "_passwordhash";

    my $err = setKeyValue($key, $password_hash);
    if (defined $err) {
        Log3 $name, 1, "Wattpilot ($name) - failed to store password hash: $err";
        return 0;
    }
    return 1;
}

sub Wattpilot_DeleteStoredSecrets {
    my ($hash) = @_;
    my $name = $hash->{NAME};

    my $err1 = setKeyValue("Wattpilot_" . $name . "_password", undef);
    Log3 $name, 1, "Wattpilot ($name) - failed to delete stored password: $err1"
      if defined $err1;

    my $err2 = setKeyValue("Wattpilot_" . $name . "_passwordhash", undef);
    Log3 $name, 1, "Wattpilot ($name) - failed to delete stored password hash: $err2"
      if defined $err2;
}

1;

# Beginn der Commandref
=pod
=item device
=item summary Controls Fronius Wattpilot Wallbox locally via WebSocket API V2
=item summary_DE Steuert die Fronius Wattpilot Wallbox lokal per WebSocket API V2

=begin html

<a name="Wattpilot"></a>
<h3>Wattpilot (v2.1.1)</h3>
<ul>
  <li>Controls a Fronius Wattpilot Wallbox 100% locally via WebSocket API V2 (no cloud/internet required).</li>
  <li>Supports PBKDF2 and bcrypt authentication, automatic keepalive/watchdog reconnection, charging modes, phase switching, NextTrip energy/time/consumption, hardware kWh limit, PV surplus / battery / Ohmpilot thresholds, cable lock, access control, LED settings, native RFID card management (slots 1–10), and full diagnostics.</li>
  <br>

  <a name="Wattpilot-define"></a>
  <b>Define</b>
  <ul>
    <code>define &lt;name&gt; Wattpilot &lt;IP-Address&gt; [&lt;Serial&gt;]</code><br>
    Set the local Wattpilot password once using <code>set &lt;name&gt; Password &lt;secret&gt;</code> (stored securely via FHEM key-value store).
  </ul>
  <br>

  <a name="Wattpilot-set"></a>
  <b>Set</b>
  <ul>
    <li><code>Laden_starten &lt;Start|Stop|ForceOn&gt;</code> — Charging state (<code>frc</code>: 0=Neutral/Start, 1=Stop, 2=ForceOn).</li>
    <li><code>Strom &lt;6-32&gt;</code> — Charging current in A (<code>amp</code>).</li>
    <li><code>Max_Strom &lt;6-32&gt;</code> — Maximum current limit in A (<code>ama</code>).</li>
    <li><code>Modus &lt;Default|Eco|NextTrip&gt;</code> — Charging mode (<code>lmo</code>).</li>
    <li><code>Phasenmodus &lt;Auto|1-phasig|3-phasig&gt;</code> — Phase switch mode (<code>psm</code>).</li>
    <li><code>Zeit_NextTrip &lt;hh:mm&gt;</code> / <code>Energie_NextTrip &lt;0.1-200&gt;</code> / <code>Auto_Verbrauch_100km &lt;1-50&gt;</code> — NextTrip schedule, target kWh, and vehicle consumption in kWh/100 km (<code>ftt</code>/<code>fte</code>/<code>cco</code>).</li>
    <li><code>Ladelimit_kWh &lt;0-100&gt;</code> — Hardware energy limit in kWh (<code>dwo</code>, 0 = disabled).</li>
    <li><code>PV_Ueberschuss &lt;on|off&gt;</code>, <code>PV_Startleistung &lt;1000-6000&gt;</code>, <code>PV_Batterie_Schwelle &lt;0-100&gt;</code>, <code>Ohmpilot_Schwelle &lt;0-80&gt;</code>, <code>Ladepausen &lt;on|off&gt;</code>, <code>Im_Eco_Bleiben &lt;on|off&gt;</code>, <code>Nulleinspeisung &lt;on|off&gt;</code>, <code>Mindestladezeit_Min &lt;1-60&gt;</code> — Native Fronius PV surplus parameters.</li>
    <li><code>Kabelverriegelung &lt;Normal|AutoUnlock|Immer_Verriegelt&gt;</code>, <code>Stromausfall_Entriegeln &lt;on|off&gt;</code>, <code>Zugang &lt;Offen|Authentifizierung&gt;</code>, <code>LED_Helligkeit &lt;0-100&gt;</code>, <code>LED_Energiesparen &lt;on|off&gt;</code>.</li>
    <li><code>RFID_Aktivieren &lt;0-10&gt;</code>, <code>RFID_Anlernen &lt;1-10&gt;</code>, <code>RFID_Name &lt;1-10&gt; &lt;Name&gt;</code>, <code>RFID_Reset_Energie &lt;1-10&gt;</code>, <code>RFID_Loeschen &lt;1-10&gt;</code> — Native RFID charging card management (<code>trx</code>/<code>lrn</code>/<code>c0n..c9n</code>/<code>c0e..c9e</code>/<code>del</code>).</li>
    <li><code>reconnect</code> — Forces a clean WebSocket reconnect.</li>
    <li><code>Password &lt;secret&gt;</code> — Stores password in FHEM keystore and reconnects.</li>
  </ul>
  <br>

  <a name="Wattpilot-get"></a>
  <b>Get</b>
  <ul>
    <li><code>status</code> — Returns a compact diagnostic summary of connection, charging, PV, and RFID settings.</li>
  </ul>
  <br>

  <a name="Wattpilot-attr"></a>
  <b>Attributes</b>
  <ul>
    <li><code>interval &lt;seconds&gt;</code> — Rate-limits high-frequency measurements (voltage, current, power, temperatures, RSSI). Recommended: <code>10</code>.</li>
    <li><code>update_while_idle &lt;0|1&gt;</code> — When <code>0</code>, suppresses frequent phase updates while idle to reduce event load.</li>
    <li><code>keepalive &lt;60-600&gt;</code> — Watchdog timeout in seconds without incoming packets before forcing an automatic reconnect (default: <code>180</code>).</li>
    <li><code>defaultAmp</code>, <code>disable</code>, <code>authHash</code> — Standard configuration options as in v1.x.</li>
  </ul>
</ul>

=end html

=begin html_DE

<a name="Wattpilot"></a>
<h3>Wattpilot (v2.1.1)</h3>
<ul>
  <li>Steuert eine Fronius Wattpilot Wallbox 100 % lokal über die WebSocket API V2 (ohne Cloud/Internet).</li>
  <li>Unterstützt PBKDF2 und bcrypt, automatischen Watchdog-Reconnect, alle Lademodi, Phasenumschaltung (Auto/1p/3p), NextTrip Zeit, Energie &amp; Verbrauch, Hardware-kWh-Limit, native Fronius PV-/Speicher-/Ohmpilot-Schwellen, Kabelverriegelung, Zugangskontrolle, LED-Einstellungen, native RFID-Ladekarten-Verwaltung (Slots 1–10) und volle Diagnose.</li>
  <br>

  <a name="Wattpilot-define"></a>
  <b>Define</b>
  <ul>
    <code>define &lt;name&gt; Wattpilot &lt;IP-Adresse&gt; [&lt;Seriennummer&gt;]</code><br>
    Das Passwort wird einmalig über <code>set &lt;name&gt; Password &lt;secret&gt;</code> sicher im FHEM-Keystore hinterlegt.
  </ul>
  <br>

  <a name="Wattpilot-set"></a>
  <b>Set</b>
  <ul>
    <li><code>Laden_starten &lt;Start|Stop|ForceOn&gt;</code> — Ladefreigabe (<code>frc</code>: 0=Neutral/Start, 1=Stop, 2=Sofortladen erzwingen).</li>
    <li><code>Strom &lt;6-32&gt;</code> / <code>Max_Strom &lt;6-32&gt;</code> — Ladestrom bzw. Hardware-Limit in Ampere.</li>
    <li><code>Modus &lt;Default|Eco|NextTrip&gt;</code> — Lademodus (<code>lmo</code>).</li>
    <li><code>Phasenmodus &lt;Auto|1-phasig|3-phasig&gt;</code> — Phasenumschaltung (<code>psm</code>).</li>
    <li><code>Zeit_NextTrip &lt;hh:mm&gt;</code> / <code>Energie_NextTrip &lt;0.1-200&gt;</code> / <code>Auto_Verbrauch_100km &lt;1-50&gt;</code> — NextTrip Abfahrtszeit, Wunsch-kWh &amp; Fahrzeugverbrauch in kWh/100 km.</li>
    <li><code>Ladelimit_kWh &lt;0-100&gt;</code> — Hardware-Ladelimit in kWh direkt in der Wallbox (<code>0</code> = deaktiviert).</li>
    <li><code>PV_Ueberschuss</code>, <code>PV_Startleistung</code>, <code>PV_Batterie_Schwelle</code>, <code>Ohmpilot_Schwelle</code>, <code>Ladepausen</code>, <code>Im_Eco_Bleiben</code>, <code>Nulleinspeisung</code>, <code>Mindestladezeit_Min</code> — Native Fronius PV-Überschuss-Parameter.</li>
    <li><code>Kabelverriegelung</code>, <code>Stromausfall_Entriegeln</code>, <code>Zugang</code>, <code>LED_Helligkeit</code>, <code>LED_Energiesparen</code> — Komfort- und Sicherheitsoptionen.</li>
    <li><code>RFID_Aktivieren &lt;0-10&gt;</code>, <code>RFID_Anlernen &lt;1-10&gt;</code>, <code>RFID_Name &lt;1-10&gt; &lt;Name&gt;</code>, <code>RFID_Reset_Energie &lt;1-10&gt;</code>, <code>RFID_Loeschen &lt;1-10&gt;</code> — Native RFID-Ladekarten-Verwaltung (<code>trx</code>/<code>lrn</code>/<code>c0n..c9n</code>/<code>c0e..c9e</code>/<code>del</code>).</li>
    <li><code>reconnect</code> — Startet die WebSocket-Verbindung sauber neu.</li>
    <li><code>Password &lt;secret&gt;</code> — Speichert das Passwort im FHEM-Keystore und verbindet neu.</li>
  </ul>
  <br>

  <a name="Wattpilot-get"></a>
  <b>Get</b>
  <ul>
    <li><code>status</code> — Zeigt eine kompakte Diagnose-Übersicht aller Verbindungs-, Lade-, PV- und RFID-Werte.</li>
  </ul>
  <br>

  <a name="Wattpilot-attr"></a>
  <b>Attribute</b>
  <ul>
    <li><code>interval &lt;sekunden&gt;</code> — Begrenzt hochfrequente Messwerte (Spannungen/Ströme/Leistung/Temperatur/RSSI). Empfohlen: <code>10</code>.</li>
    <li><code>update_while_idle &lt;0|1&gt;</code> — Bei <code>0</code> werden sekündliche Phasen-Updates im Leerlauf unterdrückt (reduziert Event-Last drastisch).</li>
    <li><code>keepalive &lt;60-600&gt;</code> — Watchdog-Timeout in Sekunden ohne Datenpaket, bevor automatisch neu verbunden wird (Standard: <code>180</code>).</li>
    <li><code>defaultAmp</code>, <code>disable</code>, <code>authHash</code> — Wie in v1.x.</li>
  </ul>
</ul>

=end html_DE

# Ende der Commandref
=cut
