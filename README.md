# Portable Minecraft Launcher (Batch / PowerShell)

A lightweight, single-file Windows launcher script for Minecraft Java Edition written as a hybrid Batch/PowerShell script. It resolves official version manifests, downloads game files and assets in parallel with SHA-1 verification, auto-provisions a portable Java runtime if needed, and supports running multiple local instances.

> **Disclaimer:** This is an independent, unofficial utility script and is not affiliated with, endorsed by, or associated with Mojang Studios or Microsoft. All game files and Java runtimes are downloaded directly from official Mojang and Eclipse Adoptium endpoints at runtime.

## Features

* **Single-File Portable Setup:** Runs directly from any folder (`LaunchMC.bat`) with no external dependencies or installer required—and can also be dropped straight into an existing `.minecraft` directory to reuse existing versions, assets, libraries, worlds, and resource packs.
* **Automatic Version Resolution:** Supports launching the latest `release`, latest `snapshot`, a specific version (e.g., `1.21.4`), or offline `local` versions already cached on disk.
* **Fast Parallel Downloads & Verification:** Multi-threaded HTTP downloader with streaming SHA-1 hash verification for client JARs, libraries, native DLLs, and game assets.
* **Automatic Portable JRE Provisioning:** Detects installed Java runtimes (`.\runtime`, `JAVA_HOME`, standard vendor directories, or `PATH`) and automatically downloads the required Eclipse Temurin JRE from the Adoptium API if a compatible version isn't found.
* **Launch Caching:** Caches classpath (`cp.cache`), metadata (`meta.cache`), and parsed argument templates (`args.cache.json`) for fast subsequent launches.
* **Multi-Instance Support:** Uses a named mutex and process inspection to detect already-running instances in the same directory, automatically incrementing usernames (`Player`, `Player2`, `Player3`, ...) and lowering process priority for background instances.
* **Configurable Console Behavior:** Choose between live console log streaming or auto-closing the terminal once the game window initializes.

## Requirements

* **OS:** Windows 10 / 11 (`x64` or `ARM64`)
* **PowerShell:** Windows PowerShell 5.1+ (built into Windows)
* **Internet Connection:** Required on first run to fetch version manifests, game files, and Java (optional afterward when using `local` mode or an existing `.minecraft` installation)

## Quick Start

1. Place the script either in an empty folder (e.g., `C:\Games\Minecraft\LaunchMC.bat`) for a fresh portable setup, **or directly inside an existing `.minecraft` folder** (e.g., `%APPDATA%\.minecraft\LaunchMC.bat`) to reuse your existing game files, saves, and settings.
   > **Note:** Make sure the file extension is `.bat` (not `.txt`) so Windows executes it properly.
2. Double-click `LaunchMC.bat` or run it from a terminal.
3. If starting from an empty folder, the script will create `versions/`, `libraries/`, `assets/`, and (if needed) `runtime/` in the same directory and start the game. If placed in an existing `.minecraft` folder, it will automatically detect and verify existing files and only download what's missing.

### Command-Line Overrides

You can override the configured version and username directly via command-line arguments:

```text
LaunchMC.bat [version] [username]
```

**Examples:**

```text
LaunchMC.bat release Steve
LaunchMC.bat 1.21.4 Alex
LaunchMC.bat local
```

## Configuration

Open `LaunchMC.bat` in any text editor and adjust the variables at the top of the file:

| Variable | Default | Description |
| :--- | :--- | :--- |
| `$username` | `"0"` | Default player name. Additional concurrent instances append `2`, `3`, etc. |
| `$ram` | `"2G"` | Heap allocation (`-Xms` and `-Xmx`) for the primary instance. |
| `$ramBackground` | `"2G"` | Max heap (`-Xmx`) for secondary instances. |
| `$hideTerminal` | `$false` | `$true` closes the terminal once the game window opens; `$false` keeps live logs visible. |
| `$hideTimeoutSec` | `120` | Seconds to wait for the game window before closing the terminal when `$hideTerminal = $true`. |
| `$version` | `"release"` | Target version: `"release"`, `"snapshot"`, an exact version ID (e.g., `"1.21.4"`), or `"local"`. |
| `$autoInstallJava` | `$true` | Automatically downloads a portable Eclipse Temurin JRE to `.\runtime\` if no suitable Java is found. |
| `$downloadThreads` | `8` | Number of concurrent download workers (`8`–`16` recommended). |
| `$manifestTtlMin` | `60` | Cache duration (in minutes) for Mojang's `version_manifest_v2.json`. |
| `$logRetentionDay` | `7` | Automatically deletes `launcher-*.log` files older than this many days. |
| `$jvmExtra` | `@()` | Array of additional JVM flags (e.g., `@("-XX:+UseG1GC")`). |

## Authentication Note

This script launches Minecraft in **offline / local mode** (`user_type = legacy` with a placeholder UUID `00000000-0000-0000-0000-000000000000`) and does **not** perform Microsoft / Minecraft account authentication. As a result, it is intended for local single-player testing, development, or offline LAN play—you will not be able to join multiplayer servers that enforce `online-mode=true`.

## Recommended `.gitignore`

If you test the script inside your repository folder, add the following to your `.gitignore` so downloaded game files and caches are not committed:

```gitignore
/assets/
/crash-reports/
/libraries/
/logs/
/runtime/
/versions/
```
