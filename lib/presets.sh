#!/usr/bin/env bash
# lib/presets.sh — Load, validate, and apply DATUM block-template presets.
# Compatible with stock macOS /bin/bash 3.2.57+ and Linux/WSL2 Bash.
# Safe to source without side effects.

if [ "${_ARC_LIB_PRESETS_LOADED:-0}" = "1" ]; then
  return 0 2>/dev/null || true
fi
_ARC_LIB_PRESETS_LOADED=1

ARC_DEFAULT_TEMPLATE_PRESET="arc-standard"
ARC_PRESET_IDS="arc-standard core-default knots-filtered max-fees"

_arc_preset_allowed_key() {
  case "$1" in
    corepolicy|datacarrier|datacarriersize|datacarriercost|datacarrierfullcount|\
    acceptnonstddatacarrier|permitbaredatacarrier|permitbarepubkey|permitbaremultisig|\
    rejectparasites|rejecttokens|rejectdeadbranches|rejectbpub|subdustfeepenalty|\
    acceptnonstdtxn|minrelaytxfee|blockmintxfee|incrementalrelayfee|\
    blockmaxweight|blockreservedweight)
      return 0
      ;;
  esac
  return 1
}

_arc_preset_json_field() {
  local file="$1"
  local key="$2"
  awk -v key="$key" '
    $0 ~ "\"" key "\"" {
      line = $0
      sub(/^[^:]*:[[:space:]]*/, "", line)
      gsub(/^"/, "", line)
      gsub(/",?[[:space:]]*$/, "", line)
      gsub(/,[[:space:]]*$/, "", line)
      print line
      exit
    }
  ' "$file"
}

arc_preset_dir() {
  local candidate
  if [ -n "${ARC_PRESET_DIR:-}" ] && [ -d "$ARC_PRESET_DIR" ]; then
    printf '%s' "$ARC_PRESET_DIR"
    return 0
  fi
  for candidate in \
    "${ARC_CONFIG_DIR:-}/config/template-presets" \
    "${ARC_CLI_CFG_DIR:-}/template-presets" \
    "${SCRIPT_DIR:-}/config/template-presets" \
    "${SCRIPT_DIR:-}/../config/template-presets"
  do
    if [ -n "$candidate" ] && [ -d "$candidate" ]; then
      printf '%s' "$candidate"
      return 0
    fi
  done
  if type _arc_write_embedded_presets >/dev/null 2>&1; then
    printf '%s' "embedded"
    return 0
  fi
  return 1
}

_arc_preset_materialize_embedded() {
  local dest="${1:-}"
  [ -n "$dest" ] || return 1
  type _arc_write_embedded_presets >/dev/null 2>&1 || return 1
  mkdir -p "$dest" || return 1
  _arc_write_embedded_presets "$dest"
}

arc_preset_file_for_id() {
  local preset_id="${1:-}"
  local dir file
  case "$preset_id" in
    arc-standard|core-default|knots-filtered|max-fees) ;;
    *) return 1 ;;
  esac
  dir="$(arc_preset_dir)" || return 1
  if [ "$dir" = "embedded" ]; then
    dir="${TMPDIR:-/tmp}/arcxbt-presets.$$"
    _arc_preset_materialize_embedded "$dir" || return 1
  fi
  file="${dir}/${preset_id}.json"
  [ -r "$file" ] || return 1
  printf '%s' "$file"
}

arc_preset_validate_file() {
  local file="${1:-}"
  local key val schema preset_id
  [ -r "$file" ] || {
    printf 'Template preset file is missing: %s\n' "$file" >&2
    return 1
  }
  schema="$(_arc_preset_json_field "$file" schema_version)"
  preset_id="$(_arc_preset_json_field "$file" id)"
  [ "$schema" = "1" ] || {
    printf 'Template preset schema_version must be 1.\n' >&2
    return 1
  }
  [ -n "$preset_id" ] || {
    printf 'Template preset id is missing.\n' >&2
    return 1
  }
  awk '
    /"bitcoin_conf"/ { in_conf = 1; next }
    in_conf && /^[[:space:]]*}/ { exit }
    in_conf && /"/ {
      line = $0
      sub(/^[[:space:]]*"/, "", line)
      key = line
      sub(/".*/, "", key)
      print key
    }
  ' "$file" | while IFS= read -r key; do
    [ -n "$key" ] || continue
    if ! _arc_preset_allowed_key "$key"; then
      printf 'Template preset contains unsupported bitcoin.conf key: %s\n' "$key" >&2
      exit 1
    fi
  done || return 1

  val="$(_arc_preset_conf_value "$file" blockmaxweight)"
  [ "$val" = "785000" ] || {
    printf 'Template preset must set blockmaxweight=785000.\n' >&2
    return 1
  }
  val="$(_arc_preset_conf_value "$file" blockreservedweight)"
  [ "$val" = "66000" ] || {
    printf 'Template preset must set blockreservedweight=66000.\n' >&2
    return 1
  }
  val="$(_arc_preset_conf_value "$file" datacarriersize)"
  if [ -n "$val" ]; then
    case "$val" in
      ''|*[!0-9]*)
        printf 'datacarriersize must be an integer from 0 to 83.\n' >&2
        return 1
        ;;
    esac
    if [ "$val" -gt 83 ]; then
      printf 'Knots 29.4.3 caps datacarriersize at 83.\n' >&2
      return 1
    fi
  fi
  return 0
}

_arc_preset_conf_value() {
  local file="$1"
  local key="$2"
  awk -v key="$key" '
    /"bitcoin_conf"/ { in_conf = 1; next }
    in_conf && /^[[:space:]]*}/ { exit }
    in_conf && $0 ~ "\"" key "\"" {
      line = $0
      sub(/^[^:]*:[[:space:]]*/, "", line)
      gsub(/^"/, "", line)
      gsub(/",?[[:space:]]*$/, "", line)
      gsub(/,[[:space:]]*$/, "", line)
      print line
      exit
    }
  ' "$file"
}

arc_preset_resolve() {
  local preset_id="${1:-$ARC_DEFAULT_TEMPLATE_PRESET}"
  local custom_file="${2:-}"
  local file=""

  if [ "$preset_id" = "custom" ]; then
    [ -n "$custom_file" ] || {
      printf 'Custom template preset requires --template-config <path>.\n' >&2
      return 1
    }
    file="$custom_file"
  else
    file="$(arc_preset_file_for_id "$preset_id")" || {
      printf 'Unknown template preset: %s\n' "$preset_id" >&2
      printf 'Use arc-standard, core-default, knots-filtered, max-fees, or custom.\n' >&2
      return 1
    }
  fi
  arc_preset_validate_file "$file" || return 1
  ARC_TEMPLATE_PRESET="$preset_id"
  ARC_TEMPLATE_PRESET_FILE="$file"
  ARC_TEMPLATE_PRESET_NAME="$(_arc_preset_json_field "$file" name)"
  [ -n "$ARC_TEMPLATE_PRESET_NAME" ] || ARC_TEMPLATE_PRESET_NAME="$preset_id"
  export ARC_TEMPLATE_PRESET ARC_TEMPLATE_PRESET_FILE ARC_TEMPLATE_PRESET_NAME
  return 0
}

arc_preset_emit_conf() {
  local file="${1:-${ARC_TEMPLATE_PRESET_FILE:-}}"
  local key val
  [ -r "$file" ] || return 1
  printf '\n# --- BEGIN TEMPLATE PRESET %s ---\n' "${ARC_TEMPLATE_PRESET:-custom}"
  printf '# %s\n' "${ARC_TEMPLATE_PRESET_NAME:-custom}"
  for key in \
    corepolicy datacarrier datacarriersize datacarriercost datacarrierfullcount \
    acceptnonstddatacarrier permitbaredatacarrier permitbarepubkey permitbaremultisig \
    rejectparasites rejecttokens rejectdeadbranches rejectbpub subdustfeepenalty \
    acceptnonstdtxn minrelaytxfee blockmintxfee incrementalrelayfee \
    blockmaxweight blockreservedweight
  do
    val="$(_arc_preset_conf_value "$file" "$key")"
    if [ -n "$val" ]; then
      printf '%s=%s\n' "$key" "$val"
    fi
  done
  printf '# --- END TEMPLATE PRESET ---\n'
}

arc_preset_list() {
  local preset_id file
  for preset_id in $ARC_PRESET_IDS; do
    file="$(arc_preset_file_for_id "$preset_id")" || continue
    printf '%s\t%s\t%s\n' \
      "$preset_id" \
      "$(_arc_preset_json_field "$file" name)" \
      "$(_arc_preset_json_field "$file" description)"
  done
}

arc_preset_show() {
  local preset_id="${1:-}"
  local file
  if [ "$preset_id" = "custom" ]; then
    file="${2:-${ARC_TEMPLATE_PRESET_FILE:-}}"
  else
    file="$(arc_preset_file_for_id "$preset_id")" || {
      printf 'Unknown template preset: %s\n' "$preset_id" >&2
      return 1
    }
  fi
  arc_preset_validate_file "$file" || return 1
  printf 'id: %s\n' "$(_arc_preset_json_field "$file" id)"
  printf 'name: %s\n' "$(_arc_preset_json_field "$file" name)"
  printf 'description: %s\n' "$(_arc_preset_json_field "$file" description)"
  ARC_TEMPLATE_PRESET="$(_arc_preset_json_field "$file" id)"
  ARC_TEMPLATE_PRESET_NAME="$(_arc_preset_json_field "$file" name)"
  arc_preset_emit_conf "$file"
}
