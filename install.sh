#!/usr/bin/env bash
#
# Install (or remove) the Fluxer -> Noctalia theme integration.
#
# The integration uses Fluxer's built-in "theme folder" support: Noctalia
# renders theme-template.css into a folder that Fluxer watches, so palette
# changes are picked up without patching or restarting Fluxer.
#
# Fluxer stores its theme-library settings in desktop-app-store.sqlite3.
# This script adds the folder, a theme entry and the enabled flag there, so
# the theme is active without a manual trip to Settings > Themes.

set -euo pipefail

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
template_src="$script_dir/theme-template.css"

fluxer_config_dir="${FLUXER_CONFIG_DIR:-}"
noctalia_config="${NOCTALIA_CONFIG:-}"
uninstall=0
skip_seed=0

usage() {
	cat <<EOF
Usage: $(basename "$0") [options]

Options:
  --fluxer-config-dir DIR   Fluxer profile (default: auto-detect)
  --noctalia-config FILE    Noctalia settings.toml (default: auto-detect)
  --no-seed                 Do not touch Fluxer's theme library database
  --uninstall               Remove the integration again
  -h, --help                Show this help

Environment:
  FLUXER_CONFIG_DIR         Same as --fluxer-config-dir
  NOCTALIA_CONFIG           Same as --noctalia-config
EOF
}

die() {
	printf 'error: %s\n' "$*" >&2
	exit 1
}

log() {
	printf '%s\n' "$*"
}

need_cmd() {
	command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

detect_fluxer_config_dir() {
	if [[ -n "$fluxer_config_dir" ]]; then
		printf '%s\n' "$fluxer_config_dir"
		return
	fi

	local base="${XDG_CONFIG_HOME:-$HOME/.config}"
	local runtime_dir

	runtime_dir="$(pgrep -af '(^|/)fluxer(-canary)?( |$)' 2>/dev/null |
		sed -n 's/.*--user-data-dir=\([^ ]*\).*/\1/p' | head -n 1 || true)"
	if [[ -n "$runtime_dir" ]]; then
		printf '%s\n' "$runtime_dir"
		return
	fi

	if [[ -d "$base/fluxer" ]]; then
		printf '%s\n' "$base/fluxer"
	elif [[ -d "$base/fluxercanary" ]]; then
		printf '%s\n' "$base/fluxercanary"
	else
		printf '%s\n' "$base/fluxer"
	fi
}

detect_noctalia_config() {
	if [[ -n "$noctalia_config" ]]; then
		printf '%s\n' "$noctalia_config"
		return
	fi

	local state="${XDG_STATE_HOME:-$HOME/.local/state}/noctalia/settings.toml"
	local config="${XDG_CONFIG_HOME:-$HOME/.config}/noctalia/settings.toml"

	if [[ -f "$state" ]]; then
		printf '%s\n' "$state"
	elif [[ -f "$config" ]]; then
		printf '%s\n' "$config"
	else
		printf '%s\n' "$state"
	fi
}

fluxer_is_running() {
	pgrep -x fluxer >/dev/null 2>&1 || pgrep -x fluxer-canary >/dev/null 2>&1
}

ensure_fluxer_closed() {
	if ! fluxer_is_running; then
		return
	fi

	if [[ -t 0 ]]; then
		log "Fluxer is running. Close it completely (tray -> Quit), then press Enter."
		read -r _
	else
		die "Fluxer is running. Close it first, or rerun with --no-seed."
	fi

	if fluxer_is_running; then
		die "Fluxer is still running; aborting."
	fi
}

# --- Noctalia ---------------------------------------------------------------

write_noctalia_config() {
	local config="$1"
	local input_path="$2"
	local output_path="$3"

	need_cmd python3
	[[ -f "$config" ]] || die "Noctalia config not found: $config"

	cp -p "$config" "$config.bak-fluxer-noctalia"

	python3 - "$config" "$input_path" "$output_path" <<'PY'
import json
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
input_path = sys.argv[2]
output_path = sys.argv[3]

lines = path.read_text(encoding="utf-8").splitlines()
kept = []
skipping = False

for line in lines:
    if re.match(r"^\s*\[theme\.templates\.user\.fluxer\]\s*$", line):
        skipping = True
        continue
    if skipping and re.match(r"^\s*\[", line):
        skipping = False
    if not skipping:
        kept.append(line)

while kept and not kept[-1].strip():
    kept.pop()

kept.extend([
    "",
    "[theme.templates.user.fluxer]",
    "input_path = " + json.dumps(input_path),
    "output_path = " + json.dumps(output_path),
])

path.write_text("\n".join(kept) + "\n", encoding="utf-8")
PY

	if command -v noctalia >/dev/null 2>&1; then
		if ! noctalia config validate "$config" >/dev/null 2>&1; then
			cp -p "$config.bak-fluxer-noctalia" "$config"
			die "Noctalia rejected the edited config; original restored"
		fi
		noctalia msg config-reload >/dev/null 2>&1 || true
	fi
}

remove_noctalia_config() {
	local config="$1"

	[[ -f "$config" ]] || return 0
	need_cmd python3

	cp -p "$config" "$config.bak-fluxer-noctalia"

	python3 - "$config" <<'PY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines()
kept = []
skipping = False

for line in lines:
    if re.match(r"^\s*\[theme\.templates\.user\.fluxer\]\s*$", line):
        skipping = True
        continue
    if skipping and re.match(r"^\s*\[", line):
        skipping = False
    if not skipping:
        kept.append(line)

while kept and not kept[-1].strip():
    kept.pop()

path.write_text("\n".join(kept) + ("\n" if kept else ""), encoding="utf-8")
PY

	if command -v noctalia >/dev/null 2>&1; then
		noctalia config validate "$config" >/dev/null 2>&1 ||
			log "warning: Noctalia config validation failed; check $config"
		noctalia msg config-reload >/dev/null 2>&1 || true
	fi
}

# --- Fluxer theme library ---------------------------------------------------

seed_theme_library() {
	local db="$1"
	local folder="$2"
	local theme_file="$3"
	local css_file="$4"

	[[ -f "$db" ]] || {
		log "warning: Fluxer theme database not found: $db"
		log "warning: open Fluxer once, then rerun this script to enable the theme automatically."
		return 0
	}

	need_cmd python3

	python3 - "$db" "$folder" "$theme_file" "$css_file" <<'PY'
import json
import os
import sqlite3
import sys
import time

db, folder, theme_file, css_file = sys.argv[1:5]
theme_id = "noctalia"
now = int(time.time() * 1000)
folder = os.path.realpath(folder)
theme_file = os.path.realpath(theme_file)

try:
    css = open(css_file, encoding="utf-8").read() if os.path.isfile(css_file) else ""
except OSError:
    css = ""

con = sqlite3.connect(db)
try:
    con.execute("BEGIN IMMEDIATE")

    def get(key):
        row = con.execute(
            "SELECT value FROM scoped_storage "
            "WHERE store = 'app' AND scope = 'global' AND entry_key = ?",
            (key,),
        ).fetchone()
        return row[0] if row else None

    def put(key, value):
        con.execute(
            "INSERT INTO scoped_storage(store, scope, entry_key, value, updated_at) "
            "VALUES ('app', 'global', ?, ?, ?) "
            "ON CONFLICT(store, scope, entry_key) DO UPDATE SET "
            "value = excluded.value, updated_at = excluded.updated_at",
            (key, value, now),
        )

    def load_list(key):
        raw = get(key)
        if raw is None:
            return []
        try:
            value = json.loads(raw)
        except (TypeError, ValueError):
            return []
        return value if isinstance(value, list) else []

    migrated = get("fluxer:theme-library:migrated-to-app-storage")

    folders = load_list("fluxer:theme-library:folders")
    if folder not in folders:
        folders.append(folder)
    put("fluxer:theme-library:folders", json.dumps(folders, ensure_ascii=False))

    if migrated != "1":
        # A pending migration from the old IndexedDB store can overwrite these
        # keys on first launch. The folder itself is still registered, so the
        # theme is imported and can be enabled once in Settings > Themes.
        con.commit()
        print("warning: Fluxer has not migrated its theme library yet.")
        print("warning: start Fluxer once, then rerun this script to enable the theme automatically.")
        raise SystemExit(0)

    themes = [
        theme for theme in load_list("fluxer:theme-library:themes")
        if isinstance(theme, dict)
    ]

    index = next(
        (i for i, theme in enumerate(themes) if theme.get("linkedPath") == theme_file),
        None,
    )
    if index is None:
        index = next(
            (i for i, theme in enumerate(themes) if theme.get("id") == theme_id),
            None,
        )

    if index is None:
        created_at = now
    else:
        theme_id = str(themes[index].get("id") or theme_id)
        created_at = int(themes[index].get("createdAt") or now)

    theme = {
        "id": theme_id,
        "name": "Noctalia",
        "description": "Colors generated automatically by Noctalia",
        "author": "fluxer-noctalia",
        "version": "1.0.0",
        "tags": ["noctalia", "dynamic"],
        "css": css,
        "fileName": os.path.basename(theme_file),
        "source": "desktop_directory",
        "linkedPath": theme_file,
        "folderPath": folder,
        "createdAt": created_at,
        "updatedAt": now,
    }

    if index is None:
        themes.append(theme)
    else:
        themes[index] = theme

    put("fluxer:theme-library:themes", json.dumps(themes, ensure_ascii=False))

    for key in (
        "fluxer:theme-library:enabled-ids",
        "fluxer:theme-library:account-enabled-ids",
    ):
        ids = [item for item in load_list(key) if isinstance(item, str)]
        if theme_id not in ids:
            ids.append(theme_id)
        put(key, json.dumps(ids))

    con.commit()
    print(f"enabled Fluxer theme '{theme_id}' for {theme_file}")
except Exception:
    con.rollback()
    raise
finally:
    con.close()
PY
}

remove_theme_library() {
	local db="$1"
	local folder="$2"
	local theme_file="$3"

	[[ -f "$db" ]] || return 0
	need_cmd python3

	python3 - "$db" "$folder" "$theme_file" <<'PY'
import json
import os
import sqlite3
import sys
import time

db, folder, theme_file = sys.argv[1:4]
now = int(time.time() * 1000)
folder = os.path.realpath(folder)
theme_file = os.path.realpath(theme_file)

con = sqlite3.connect(db)
try:
    con.execute("BEGIN IMMEDIATE")

    def get(key):
        row = con.execute(
            "SELECT value FROM scoped_storage "
            "WHERE store = 'app' AND scope = 'global' AND entry_key = ?",
            (key,),
        ).fetchone()
        return row[0] if row else None

    def put(key, value):
        con.execute(
            "INSERT INTO scoped_storage(store, scope, entry_key, value, updated_at) "
            "VALUES ('app', 'global', ?, ?, ?) "
            "ON CONFLICT(store, scope, entry_key) DO UPDATE SET "
            "value = excluded.value, updated_at = excluded.updated_at",
            (key, value, now),
        )

    def load_list(key):
        raw = get(key)
        if raw is None:
            return []
        try:
            value = json.loads(raw)
        except (TypeError, ValueError):
            return []
        return value if isinstance(value, list) else []

    themes = []
    removed_ids = set()
    for theme in load_list("fluxer:theme-library:themes"):
        if not isinstance(theme, dict):
            continue
        if (
            theme.get("linkedPath") == theme_file
            or (theme.get("folderPath") == folder and theme.get("id") == "noctalia")
        ):
            removed_ids.add(theme.get("id"))
            continue
        themes.append(theme)

    put("fluxer:theme-library:themes", json.dumps(themes, ensure_ascii=False))

    for key in (
        "fluxer:theme-library:enabled-ids",
        "fluxer:theme-library:account-enabled-ids",
    ):
        ids = [
            item for item in load_list(key)
            if isinstance(item, str) and item not in removed_ids
        ]
        put(key, json.dumps(ids))

    folders = [item for item in load_list("fluxer:theme-library:folders") if item != folder]
    put("fluxer:theme-library:folders", json.dumps(folders))

    con.commit()
    print("removed the Noctalia theme from Fluxer's theme library")
except Exception:
    con.rollback()
    raise
finally:
    con.close()
PY
}

# --- main -------------------------------------------------------------------

while (($#)); do
	case "$1" in
		--fluxer-config-dir)
			[[ $# -ge 2 ]] || die "$1 needs a value"
			fluxer_config_dir="$2"
			shift 2
			;;
		--noctalia-config)
			[[ $# -ge 2 ]] || die "$1 needs a value"
			noctalia_config="$2"
			shift 2
			;;
		--no-seed)
			skip_seed=1
			shift
			;;
		--uninstall)
			uninstall=1
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		*)
			die "unknown option: $1 (use --help)"
			;;
	esac
done

[[ -f "$template_src" ]] || die "theme-template.css not found next to this script"

fluxer_config_dir="$(detect_fluxer_config_dir)"
noctalia_config="$(detect_noctalia_config)"

theme_dir="$fluxer_config_dir/themes"
theme_template="$fluxer_config_dir/theme-template.css"
theme_output="$theme_dir/noctalia.css"
theme_db="$fluxer_config_dir/desktop-app-store.sqlite3"

if ((uninstall)); then
	ensure_fluxer_closed
	remove_noctalia_config "$noctalia_config"
	remove_theme_library "$theme_db" "$theme_dir" "$theme_output"
	rm -f "$theme_template" "$theme_output"
	log "Fluxer integration removed."
	log "Restart Fluxer (and Noctalia if it was running) to unload the theme."
	exit 0
fi

if ((!skip_seed)); then
	ensure_fluxer_closed
fi

mkdir -p "$theme_dir"
cp "$template_src" "$theme_template"

write_noctalia_config \
	"$noctalia_config" \
	"$theme_template" \
	"$theme_output"

# Give Noctalia a moment to render the first output.
for _ in $(seq 1 20); do
	[[ -s "$theme_output" ]] && break
	sleep 0.25
done

if ((!skip_seed)); then
	seed_theme_library "$theme_db" "$theme_dir" "$theme_output" "$theme_output"
fi

if [[ -s "$theme_output" ]]; then
	log "Noctalia theme written to $theme_output"
else
	log "warning: $theme_output has not been generated yet."
	log "warning: restart Noctalia or change its palette once; Fluxer will pick it up."
fi

log
log "Done."
log "Start Fluxer. The 'Noctalia' theme will be enabled automatically;"
log "check Settings > Themes if another theme takes precedence."
