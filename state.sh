#!/usr/bin/env bash
# Query Insta360 Link camera hardware state in one shot via open-360-link-ctl.
# Emits a single JSON object to stdout for Panel.qml.
set -uo pipefail
shopt -s nullglob

DEVICE="${1:-}"

if ! command -v open-360-link-ctl >/dev/null 2>&1; then
  printf '{"ok":false,"missingCtl":true,"error":"open-360-link-ctl not found (install open-360-link-bin from AUR)"}\n'
  exit 0
fi

if [[ -n "$DEVICE" ]] && [[ ${#DEVICE} -gt 128 || ! "$DEVICE" =~ ^[A-Za-z0-9][A-Za-z0-9_.:-]*$ ]]; then
  printf '{"ok":false,"connected":false,"error":"Invalid camera device identifier"}\n'
  exit 0
fi

ARGS=(--json)
if [[ -n "$DEVICE" ]]; then
  ARGS+=("--device=$DEVICE")
fi

json_has_key() {
  local payload="$1" key="$2"
  [[ -n "$payload" ]] || return 1
  if command -v jq >/dev/null 2>&1; then
    jq -e --arg k "$key" 'type == "object" and has($k)' >/dev/null 2>&1 <<< "$payload"
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json, sys; d = json.loads(sys.stdin.read()); sys.exit(0 if isinstance(d, dict) and sys.argv[1] in d else 1)' "$key" <<< "$payload" 2>/dev/null
  else
    return 1
  fi
}

INFO_JSON=$(timeout 5 open-360-link-ctl "${ARGS[@]}" info 2>/dev/null) || INFO_JSON=""
if ! json_has_key "$INFO_JSON" "camera"; then
  printf '{"ok":false,"connected":false,"error":"No Insta360 Link camera detected"}\n'
  exit 0
fi

AUDIO_JSON=$(timeout 5 open-360-link-ctl "${ARGS[@]}" audio get 2>/dev/null) || AUDIO_JSON=""
if ! json_has_key "$AUDIO_JSON" "mode"; then
  AUDIO_JSON='null'
fi

IMAGE_JSON=$(timeout 5 open-360-link-ctl "${ARGS[@]}" image get 2>/dev/null) || IMAGE_JSON=""
if ! json_has_key "$IMAGE_JSON" "filter"; then
  IMAGE_JSON='null'
fi

CAM_BUS=""
CAM_DEV=""
if command -v jq >/dev/null 2>&1; then
  IFS=$'\t' read -r CAM_BUS CAM_DEV < <(
    jq -r '[(.camera.bus_number // ""), (.camera.device_address // "")] | @tsv' <<< "$INFO_JSON" 2>/dev/null || true
  )
fi

STREAMING=false
if command -v fuser >/dev/null 2>&1; then
  for node in /sys/class/video4linux/video*; do
    [[ -f "$node/name" ]] || continue
    if ! grep -qi "insta360" "$node/name" 2>/dev/null; then
      continue
    fi
    if [[ "$CAM_BUS" =~ ^[0-9]+$ && "$CAM_DEV" =~ ^[0-9]+$ && -r "$node/device/../busnum" && -r "$node/device/../devnum" ]]; then
      node_bus=$(<"$node/device/../busnum")
      node_dev=$(<"$node/device/../devnum")
      if [[ "$node_bus" =~ ^[0-9]+$ && "$node_dev" =~ ^[0-9]+$ ]]; then
        if (( 10#$node_bus != 10#$CAM_BUS || 10#$node_dev != 10#$CAM_DEV )); then
          continue
        fi
      fi
    fi
    dev="/dev/$(basename -- "$node")"
    if fuser -- "$dev" >/dev/null 2>&1; then
      STREAMING=true
      break
    fi
  done
fi

if command -v jq >/dev/null 2>&1; then
  jq -nc \
    --argjson streaming "$STREAMING" \
    --argjson info "$INFO_JSON" \
    --argjson audio "$AUDIO_JSON" \
    --argjson image "$IMAGE_JSON" \
    '{ok:true,connected:true,streaming:$streaming,info:$info,audio:$audio,image:$image}'
elif command -v python3 >/dev/null 2>&1; then
  STREAMING="$STREAMING" INFO_JSON="$INFO_JSON" AUDIO_JSON="$AUDIO_JSON" IMAGE_JSON="$IMAGE_JSON" \
    python3 -c '
import json, os
print(json.dumps({
    "ok": True,
    "connected": True,
    "streaming": os.environ["STREAMING"] == "true",
    "info": json.loads(os.environ["INFO_JSON"]),
    "audio": json.loads(os.environ["AUDIO_JSON"]),
    "image": json.loads(os.environ["IMAGE_JSON"]),
}, separators=(",", ":")))
'
else
  printf '{"ok":false,"connected":false,"error":"jq or python3 is required to parse camera state"}\n'
fi
