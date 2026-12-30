# In HEVC umwandeln (VAAPI)

Ein Skript für Linux Mint, das Videos mit der Grafikkarte in HEVC (H.265)
umwandelt. Es lässt sich über das Kontextmenü von Nemo oder im Terminal
benutzen.

> **Achtung:** Der Nemo-Eintrag **löscht das Original** nach erfolgreicher
> Umwandlung. Weitere Ton- und Untertitelspuren gehen dabei verloren, siehe
> [Einschränkungen](#einschränkungen). Wie man das Original behält, steht unter
> [Original behalten](#original-behalten).

## Funktionen

- Umwandlung auf der Grafikkarte über VAAPI
- Der Ton wird unverändert übernommen.
- Fortschrittsbalken im Terminal, auf Wunsch Desktop-Meldung bei Fehlern
- Videos, die schon in HEVC vorliegen, bleiben unverändert.
- Bei einem Fehler oder Abbruch wird das Original wiederhergestellt.
- Vorhandene Dateien werden nicht überschrieben.

## Voraussetzungen

- eine Grafikkarte, die HEVC über VAAPI kodieren kann
- FFmpeg 8 (ältere Versionen ohne die nötigen Funktionen lehnt das Skript ab)

```bash
sudo apt install ffmpeg vainfo
```

Ob die Grafikkarte geeignet ist, zeigt dieser Befehl. In der Ausgabe muss
`VAProfileHEVCMain` mit `VAEntrypointEncSlice` stehen:

```bash
vainfo | grep HEVC
```

## Installation

```bash
git clone https://github.com/tak-21/convert-hevc-vaapi.git
cd convert-hevc-vaapi
./install.sh
```

Skript und Menüeintrag landen in `~/.local/share/nemo/actions`. Erscheint der
Eintrag nicht, Nemo mit `nemo -q` beenden und neu öffnen.

Entfernen:

```bash
./install.sh --entfernen
```

## Benutzung

**In Nemo:** Rechtsklick auf ein Video, „In HEVC umwandeln (VAAPI)“. Ein
Terminal zeigt den Fortschritt.

**Im Terminal**, aus dem Projektordner:

```bash
./convert-hevc-vaapi.sh [--delete] [--notify] VIDEO
```

| Option | Wirkung |
|---|---|
| `--delete` | löscht das Original nach erfolgreicher Umwandlung |
| `--notify` | zeigt Fehler und Warnungen als Desktop-Meldung |

Aus `film.mp4` wird `film.mkv`. Ohne `--delete` bleibt das Original als
`film [org].mp4` erhalten.

### Original behalten

Damit auch der Nemo-Eintrag das Original behält, in
`~/.local/share/nemo/actions/convert-hevc-vaapi.nemo_action` in der Zeile
`Exec` das `--delete` entfernen.

## Einstellungen

Am Anfang des Skripts:

| Wert | Bedeutung |
|---|---|
| `QUALITY` | Qualität, Standard 24. Kleinere Werte ergeben bessere Qualität und größere Dateien. |
| `VAAPI_DEVICE` | Grafikkarte, Standard `/dev/dri/renderD128` |

## Einschränkungen

- **Spuren:** Übernommen werden nur eine Videospur, eine Tonspur und höchstens
  eine Untertitelspur. Alle weiteren gehen verloren.
- **Farbtiefe:** Das Ergebnis hat immer 8 Bit. Bei Quellen mit 10 Bit oder HDR
  geht Bildinformation verloren.
- **Qualität:** Jede Umwandlung ist verlustbehaftet.
- Es wird immer nur eine Datei auf einmal umgewandelt.
- Getestet auf einer AMD-Grafikkarte mit Mesa-Treiber.

## Tests

Die Tests erzeugen ihre Videos selbst, brauchen aber eine geeignete Grafikkarte:

```bash
./tests/test.sh
```

## Lizenz

Copyright (C) 2026 tak-21

Dieses Programm ist freie Software unter der GNU General Public License,
Version 3. Es wird ohne jede Gewährleistung bereitgestellt. Der vollständige
Text steht in [LICENSE](LICENSE).
