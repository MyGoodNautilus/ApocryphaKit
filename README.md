# ApocryphaKit

Mod loader for **IRON EDEN**. Adds a **MODS** button to the main menu and injects the mods you need.

**NOTE:**
- This modloader will work with any version of the game, past and future, and likely doesn't require updates. If a major game update happens that changes the structure massively, this will be fixed within 5-8 days.
- This does not imply that mods will be version-compatible, as the API changes constantly between major releases.

---

## Disclaimer
You are SOLEY AND WHOLLY responsible for the mods YOU choose to install and use on your device/system. By installing, you agree that I, and any people of the IRON EDEN development team shall not be held legally liable for any damages, data loss, system instability, or other issues resulting from the use of this mod loader or any mods installed through it. **Use at your own risk.**

---

## Requirements

- Have a copy of Windows (legal hopefully)
- Must have IRON EDEN installed (Steam-wise)
- Python 3 on PATH

---

## Install

1. Close the game, apparently.
2. Copy `install.bat`, `uninstall.bat`, and `ApocryphaKit/` next to `IRON_EDEN.exe`.
3. Run `install.bat` with elevated privileges (as admin).

---

## Uninstall

Run `uninstall.bat`. Then delete `IRON_EDEN.original.exe`, `ApocryphaKit/`, the `.bat` files, and `Mods/` if you want.

---

## Using Mods

Put each mod in its own folder inside `Mods/`. Launch the game -> **MODS** -> toggle ON/OFF.

---

## Making a Mod

```text
Mods/MyMod/
|-- mod.json
|-- main.gd
|__ thumbnail.png   (optional)
```

**mod.json** (all fields optional):

```json
{
  "id": "MyMod",
  "name": "My Mod",
  "version": "0.1.0",
  "main": "main.gd",
  "depends": [{ "id": "AMod", "version": ">=0.1.0" }]
}
```

Defaults: `id`/`name` = folder name, `main` = `main.gd`, `thumbnail` = `thumbnail.png`.

**main.gd** (extends `Node` or `RefCounted`, hooks are optional):

```gdscript
extends Node

func apocrypha_ready(api) -> void:
    api.log("deez nuts")

func apocrypha_event(event_name: String, payload) -> void:
    pass

func apocrypha_shutdown() -> void:
    pass
```

**Current API:(more some day)**

| Call | Does |
|---|---|
| `api.log(msg)` | Log a message |
| `api.hud()` | Acess the HUD layer |
| `api.has_mod(id)` / `api.get_mod(id)` | Check mod |
| `api.get_script(id, path)` / `api.load_texture(id, path)` | Load X from another mod |
| `api.emit(name, payload)` | Send event to all mods |
| `api.game_dir()` / `api.mod_dir()` / `api.res_root()` | Paths |
