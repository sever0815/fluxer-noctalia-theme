# fluxer-noctalia-theme

An automatic theme for **Fluxer** that takes colours from the current **Noctalia** palette and applies them without patching `app.asar`, without `sudo`, and without reinstalling Fluxer after updates.

The integration uses Fluxer's built-in **theme folder** support:

```text
Noctalia (user template)
        │  renders theme-template.css
        ▼
~/.config/fluxer/themes/noctalia.css
        │  Fluxer watches the folder
        ▼
Fluxer applies the theme and updates it live
```

When the palette changes in Noctalia, Fluxer picks up the new CSS automatically — no restart required.

## Requirements

- Linux;
- Fluxer with theme-folder support (tested with `2026.1129.234430-1`);
- Noctalia `5.6+` (tested with `5.6.0-2`);
- `bash` and `python3` (standard library only, including `sqlite3`);
- Fluxer must be closed during installation.

Root access is not required. The script does not modify `/opt/fluxer` and does not touch `app.asar`.

## Quick install

1. **Fully quit Fluxer.** Do not just close the window — use **Quit** from the tray so the process exits.

   Verify that the process is gone:

   ```bash
   pgrep -x fluxer || echo "Fluxer is closed"
   ```

2. Clone the repository and run the installer:

   ```bash
   git clone <REPOSITORY-URL> fluxer-noctalia
   cd fluxer-noctalia
   ./install.sh
   ```

   If Fluxer is still running, the interactive script will ask you to close it and press Enter.

3. Start Fluxer.

4. Open **Settings → Themes** and make sure the **Noctalia** theme is enabled.

   The installer normally enables it for you. If it is not enabled (for example, when using per-account theme mode), enable it once manually — after that it will update automatically.

5. Check that the theme file was generated:

   ```bash
   ls -l ~/.config/fluxer/themes/noctalia.css
   ```

Done. When you change the colour scheme in Noctalia, Fluxer updates itself.

## What `install.sh` does

The script performs these steps:

1. Copies the `theme-template.css` template into the Fluxer profile:

   ```text
   ~/.config/fluxer/theme-template.css
   ```

2. Creates the theme folder:

   ```text
   ~/.config/fluxer/themes/
   ```

3. Adds a user template to the Noctalia config:

   ```toml
   [theme.templates.user.fluxer]
   input_path = "/home/<user>/.config/fluxer/theme-template.css"
   output_path = "/home/<user>/.config/fluxer/themes/noctalia.css"
   ```

   A backup is created before modifying the config:

   ```text
   ~/.local/state/noctalia/settings.toml.bak-fluxer-noctalia
   ```

   The edited config is validated with `noctalia config validate`, then Noctalia reloads its settings.

4. Waits for Noctalia to generate the first `noctalia.css`.

5. Registers the folder and enables the theme in Fluxer's theme library:

   ```text
   ~/.config/fluxer/desktop-app-store.sqlite3
   ```

   It uses Fluxer's own storage keys:

   - `fluxer:theme-library:folders`
   - `fluxer:theme-library:themes`
   - `fluxer:theme-library:enabled-ids`

   Fluxer must be closed: changes written to its database while the app is running may be overwritten.

After Fluxer starts, it imports `noctalia.css` from the watched folder and creates a theme with its own internal ID.

## Manual installation

If you do not want the script to touch Fluxer's database, or if `install.sh` does not fit your setup, everything can be done manually.

### 1. Install the template and create the folder

```bash
mkdir -p ~/.config/fluxer/themes
cp theme-template.css ~/.config/fluxer/theme-template.css
```

### 2. Add the template to Noctalia

Open:

```text
~/.local/state/noctalia/settings.toml
```

and append:

```toml
[theme.templates.user.fluxer]
input_path = "/home/<user>/.config/fluxer/theme-template.css"
output_path = "/home/<user>/.config/fluxer/themes/noctalia.css"
```

Replace `/home/<user>` with your home directory. Paths must be absolute.

> Noctalia 5.6 no longer uses the old `~/.config/noctalia/user-templates.toml` file. Templates are defined in `settings.toml` under `[theme.templates.user.<id>]`.

Validate and reload the config:

```bash
noctalia config validate ~/.local/state/noctalia/settings.toml
noctalia msg config-reload
```

Make sure the file was generated:

```bash
ls -l ~/.config/fluxer/themes/noctalia.css
```

### 3. Add the folder in Fluxer

1. Start Fluxer.
2. Open **Settings → Themes**.
3. Add the folder:

   ```text
   ~/.config/fluxer/themes
   ```

   In the Fluxer UI this may be called "add a theme folder" / "import a theme directory".
4. Enable the **Noctalia** theme.

Fluxer will watch the folder and update the theme whenever `noctalia.css` changes.

## Installer options

```bash
./install.sh --help
```

Available options:

| Option | Description |
| --- | --- |
| `--fluxer-config-dir DIR` | Specify the Fluxer profile manually. By default it is detected automatically: the running process with `--user-data-dir`, then `~/.config/fluxer`, then `~/.config/fluxercanary`. |
| `--noctalia-config FILE` | Specify Noctalia's `settings.toml` manually. |
| `--no-seed` | Do not modify Fluxer's theme-library database. The folder and theme must then be added manually in **Settings → Themes**. |
| `--uninstall` | Remove the integration. |
| `-h`, `--help` | Show help. |

Environment variables:

- `FLUXER_CONFIG_DIR` — same as `--fluxer-config-dir`;
- `NOCTALIA_CONFIG` — same as `--noctalia-config`.

Examples:

```bash
# Fluxer Canary or a non-standard profile
./install.sh --fluxer-config-dir ~/.config/fluxercanary

# Do not touch Fluxer's database, only configure Noctalia
./install.sh --no-seed
```

## Updates

- **Fluxer updates:** user themes and settings live in `~/.config/fluxer`, so application updates do not remove them. If the theme disappears after a major update, run `./install.sh` again.
- **Noctalia updates:** settings and templates are preserved. If output stops updating, restart Noctalia or run `noctalia msg config-reload`.
- **Changing colours:** just switch the palette/theme in Noctalia. Fluxer picks up the changes without a restart.

### Customising the template

The installed copy of the template is located here:

```text
~/.config/fluxer/theme-template.css
```

You can edit it. Running `./install.sh` again will overwrite it with the version from the repository.

The template uses Fluxer CSS variables (`--background-primary`, `--text-primary`, `--brand-primary`, etc.) and substitutes Noctalia colours into them. If some Fluxer element is still not themed, add the corresponding CSS variable to the template.

## Uninstall

1. Fully quit Fluxer.
2. Run:

   ```bash
   ./install.sh --uninstall
   ```

The script:

- removes the `[theme.templates.user.fluxer]` section from the Noctalia config;
- removes the theme and folder from Fluxer's theme library;
- deletes `~/.config/fluxer/theme-template.css` and `~/.config/fluxer/themes/noctalia.css`.

The Noctalia config backup remains next to the config:

```text
~/.local/state/noctalia/settings.toml.bak-fluxer-noctalia
```

3. Start Fluxer and Noctalia.

## Troubleshooting

### `Fluxer is running. Close it first`

Fluxer is still running in the tray. Quit it from the tray menu (**Quit / Exit**), then rerun the installer. Closing the window does not terminate the process.

### The theme does not appear in Fluxer

- Make sure the file exists and is not empty:

  ```bash
  ls -l ~/.config/fluxer/themes/noctalia.css
  ```

- If the file is missing, restart Noctalia and check the config:

  ```bash
  noctalia config validate ~/.local/state/noctalia/settings.toml
  noctalia msg config-reload
  tail -50 ~/.cache/noctalia/noctalia.log
  ```

- In **Settings → Themes**, check that `~/.config/fluxer/themes` is added and the **Noctalia** theme is enabled.

### The theme is enabled but colours do not change

- Make sure Noctalia is actually rewriting the file:

  ```bash
  stat ~/.config/fluxer/themes/noctalia.css
  ```

- Confirm that your Fluxer version supports theme-folder watching. It works on the tested `2026.1129.234430-1`.
- If multiple themes are enabled, a later theme may override Noctalia. Keep only the theme you need enabled.

### Per-account theme mode

The installer enables the theme for the installation (desktop/installation target). If Fluxer uses a separate per-account theme mode, enable **Noctalia** once in **Settings → Themes** for that account.

### The script cannot find the Fluxer profile

Specify it explicitly:

```bash
./install.sh --fluxer-config-dir ~/.config/fluxer
```

or for Canary:

```bash
./install.sh --fluxer-config-dir ~/.config/fluxercanary
```

### The Noctalia config was not found

Noctalia 5.6 uses:

```text
~/.local/state/noctalia/settings.toml
```

If you use a non-standard `XDG_STATE_HOME`, pass the file explicitly:

```bash
./install.sh --noctalia-config /path/to/settings.toml
```

### Roll back the Noctalia config

```bash
cp ~/.local/state/noctalia/settings.toml.bak-fluxer-noctalia \
   ~/.local/state/noctalia/settings.toml
noctalia msg config-reload
```

## Repository files

| File | Purpose |
| --- | --- |
| `install.sh` | Installs, removes, and connects the theme. |
| `theme-template.css` | CSS template with Noctalia colour placeholders. |
| `patchThemeLoader.sh` | Legacy `app.asar` patcher. No longer used. |
| `themeLoader.js` | Legacy theme loader. No longer used. |

The old `patchThemeLoader.sh` and `themeLoader.js` can be deleted: the current approach uses Fluxer's native theme folders and does not require modifying application files.

## Compatibility

Tested with:

- Fluxer `2026.1129.234430-1` (Electron 44);
- Noctalia `5.6.0-2`.

A Fluxer version with `themeFolderWatch` support (native theme folders) is required. Older versions without this feature will not work with this integration.

## Screenshots

<img width="2560" height="1440" alt="Fluxer with the Noctalia theme" src="https://github.com/user-attachments/assets/4fc49d27-ae0e-483a-b5eb-64d314f07728" />
<img width="2560" height="1440" alt="Fluxer with the Noctalia theme" src="https://github.com/user-attachments/assets/d0b1429c-c214-4b1e-bf08-312eb34f09b1" />
<img width="2560" height="1440" alt="Fluxer with the Noctalia theme" src="https://github.com/user-attachments/assets/ef6356f4-b2be-402c-b0d6-5bc9d8be84ba" />
