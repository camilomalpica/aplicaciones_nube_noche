#!/usr/bin/env bash
# Muestra la carga util de un JWT (base64url NO es cifrado). Uso: scripts/decodificar_token.sh "$T"
set -euo pipefail
python3 - "$1" <<'PY'
import sys, json, base64
parte = sys.argv[1].split(".")[1]
parte += "=" * (-len(parte) % 4)
d = json.loads(base64.urlsafe_b64decode(parte))
for k in ("iss", "sub", "aud", "azp", "scope", "exp", "iat"):
    print(f"{k:6} {d.get(k)}")
PY
