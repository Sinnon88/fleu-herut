#!/bin/bash
# Legt eine Fassung des Spiels unter versionen/NUMMER/ ab, damit man sie im Admin-Menü („App-Version“) im Browser live schalten kann.
# Aufruf im Hauptordner: ./versionen.sh COMMIT ["Hinweis fürs Admin-Menü"]
# Bei jeder neuen Versionsnummer die neue Fassung ablegen, sobald index.html fertig ist. Einmal veröffentlichte Ordner nicht löschen.
set -euo pipefail
C=$(git rev-parse --verify "$1^{commit}"); V=$(git grep -hoE 'FLEU_VER = "v[0-9]+\.[0-9]+"' "$C" -- index.html | grep -oE '[0-9]+\.[0-9]+'); Z=versionen/$V
rm -rf "$Z"; mkdir -p "$Z"; git archive "$C" index.html nv sounds | tar -x -C "$Z"
python3 - "$Z" "$V" "$C" "${2-}" <<'P'
import json, os, re, subprocess, sys
z, v, c, hinweis = sys.argv[1:]
f = z + '/index.html'; s = open(f, encoding='utf-8', newline='').read()
# Umschalter: zeigt danach die normale Adresse an, darum gelten alle Pfade ab dem Hauptordner. Nur nv/ und sounds/ kommen aus der eigenen Ablage.
zeile = '<script src="../../version.js"></script>'
s = re.sub(r'\n<script>/\* Browser: Fassung.*?</script>', '', s)
s, n = re.subn(r'(<meta charset="utf-8">)', lambda m: m[1] + '\n' + zeile, s, count=1); assert n == 1
s, n = re.subn(r'''(["'`])(nv|sounds)/''', lambda m: f'{m[1]}{z}/{m[2]}/', s); assert n >= 3, n
open(f, 'w', encoding='utf-8', newline='').write(s)
l = 'versionen/liste.json'; a = json.load(open(l, encoding='utf-8')) if os.path.exists(l) else []
alt = next((x for x in a if x['v'] == v), {})
tag = subprocess.check_output(['git', 'log', '-1', '--format=%cs', c], text=True).strip()
a = [x for x in a if x['v'] != v] + [{'v': v, 'tag': tag, 'hinweis': hinweis or alt.get('hinweis', '')}]
a.sort(key=lambda x: [int(i) for i in x['v'].split('.')], reverse=True)
open(l, 'w', encoding='utf-8').write(json.dumps(a, ensure_ascii=False, indent=1) + '\n')
P
echo "Abgelegt: $Z"
