#!/usr/bin/env bash
# Query Insta360 Link camera hardware state in one shot via open-360-link-ctl.
# Emits a single JSON object to stdout for Panel.qml.
set -uo pipefail

DEVICE="${1:-}"

if ! command -v open-360-link-ctl >/dev/null 2>&1; then
  printf '{"ok":false,"missingCtl":true,"error":"open-360-link-ctl not found (install open-360-link-bin from AUR)"}\n'
  exit 0
fi

ARGS=(--json)
if [[ -n "$DEVICE" ]]; then
  ARGS+=(--device "$DEVICE")
fi

INFO_JSON=$(timeout 5 open-360-link-ctl "${ARGS[@]}" info 2>/dev/null || true)
if [[ -z "$INFO_JSON" || "$INFO_JSON" != *'"camera"'* ]]; then
  printf '{"ok":false,"connected":false,"error":"No Insta360 Link camera detected"}\n'
  exit 0
fi

AUDIO_JSON=$(timeout 5 open-360-link-ctl "${ARGS[@]}" audio get 2>/dev/null || true)
if [[ -z "$AUDIO_JSON" || "$AUDIO_JSON" != *'"mode"'* ]]; then
  AUDIO_JSON='null'
fi

IMAGE_JSON=$(timeout 5 open-360-link-ctl "${ARGS[@]}" image get 2>/dev/null || true)
if [[ -z "$IMAGE_JSON" || "$IMAGE_JSON" != *'"filter"'* ]]; then
  IMAGE_JSON='null'
fi

STREAMING=false
if command -v fuser >/dev/null 2>&1; then
  for node in /sys/class/video4linux/video*; do
    [[ -f "$node/name" ]] || continue
    if grep -qi "insta360" "$node/name" 2>/dev/null; then
      dev="/dev/$(basename "$node")"
      if fuser "$dev" >/dev/null 2>&1; then
        STREAMING=true
        break
      fi
    fi
  done
fi

printf '{"ok":true,"connected":true,"streaming":%s,"info":%s,"audio":%s,"image":%s}\n' \
  "$STREAMING" "$INFO_JSON" "$AUDIO_JSON" "$IMAGE_JSON"
