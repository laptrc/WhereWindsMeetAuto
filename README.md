# Where Winds Meet Auto

AutoHotkey v2 automation script for _Where Winds Meet_ with a GUI launcher and hotkeys for fishing, herb gathering, mining, farming, and mini-games.

[![AutoHotkey v2](https://img.shields.io/badge/AutoHotkey-v2-blue)](https://www.autohotkey.com/)

![Where Winds Meet Auto GUI](assets/WhereWindsMeetAuto.png)

---

## Features

| Macro                                     | Hotkey     | Requires                                                   |
| ----------------------------------------- | ---------- | ---------------------------------------------------------- |
| Catch Fish                                | Ctrl+Alt+C | Alt+2 set to Tai Chi                                       |
| ⭐ Farm Toxic Powder (Wind Beneath Wings) | Ctrl+Alt+W | Toxic Powder Farm Tower, Wind Beneath Wings, Auto Recovery |
| Farm Toxic Powder (Silkbind - Deluge)     | Ctrl+Alt+S | Toxic Powder Farm Tower, Silkbind - Deluge                 |
| ⚠️ Farm Beef Tendon                       | Ctrl+Alt+B | Beef Tendon Farm Tower, Silkbind - Deluge                  |
| Gather Herb (F)                           | Ctrl+Alt+F | Horse — Spirited Courser (call it, press F to mount)       |
| Gather Herb (N)                           | Ctrl+Alt+N | Horse — Spirited Courser, map marker placed                |
| ⭐ Gather Herb (Fleethoof)                | Ctrl+Alt+6 | Horse — Fleethoof, 1 set to Spirit Gift - Gather           |
| Mine Stone                                | Ctrl+Alt+M | Weapon — Thundercry Blade                                  |
| Play Swing                                | Ctrl+Alt+P | Sit on a boat swing first                                  |
| Sandstorm Tavern                          | Ctrl+Alt+T | Speed ×3, tick "Don't remind today"                       |
| Redeem Gift Codes                         | F1/F2/F3/F5| Set P1/P2/P3 points in Auto Code sub window               |

---

## Download & Setup

**Option A — Standalone executable (recommended)**

1. Download `WhereWindsMeetAuto.exe` from [Releases](../../releases/latest).
2. Right-click `WhereWindsMeetAuto.exe` → **Run as administrator**.

**Option B — Run the script directly**

1. Install [AutoHotkey v2](https://www.autohotkey.com/).
2. Right-click `WhereWindsMeetAuto.ahk` → **Run as administrator**.

---

## Usage Notes

- **Administrator required** — Both the `.exe` and `.ahk` must be run as administrator.
- **Auto-focus** — Clicking **Start** will automatically bring the game window into focus.
- **One macro at a time** — Only one macro can run at a time. Press **Esc** to stop the active macro before starting a new one.
- **Monthly Pass popup auto-dismiss** — While any macro is active, the script sends `Space` once during `04:05 Asia/Ho_Chi_Minh (UTC+7)` to close the Monthly Pass popup.
- **Auto Code sub window** — Start **Redeem Gift Codes** from the main GUI to open the Auto Code window. It uses the same layout, fonts and 1000px width as the main window (profile row, two columns, divider, `Start`/`Stop` footer, live **Active Macro** status). Choose a profile from the select box (profiles are named by resolution like `1920x1080`), then use `F1`/`F2`/`F3` to set points, `F5` to start, `Esc` to stop while running. The **FORMAT** button under the code box cleans pasted text (removes prose, URLs and ``` fences) leaving only the codes, one per line; the same cleanup runs automatically when a macro starts. Forked from [WhereWindsMeet-AutoCode](https://github.com/yeucon02vn/WhereWindsMeet-AutoCode).

    ![Where Winds Meet Auto Code GUI](assets/WhereWindsMeetAutoCode.png)

---

## Macro Recorder

[Macro Recorder](https://www.macrorecorder.com/) scripts are included in [MacroRecorder](/MacroRecorder/) if you want to update skill/interactive keys without programming knowledge.

---

## ⚠️ Farm Beef Tendon

### AutoHotkey

The macro walks the character along a fixed path to collect drops using
`GameHold(key, ms)` (hold a movement key for a set duration, then release).

Click **Config** next to the Farm Beef Tendon row in the main window to open
its sub window. Every movement hold (walk to drops + reposition) and the
cooldown wait can be edited there.

- Values are saved immediately to `WWM_Settings.ini` (`[BeefTendon]`) and loaded on the next start.
- **RESET DEFAULTS** puts every Farm Beef Tendon field back to the built-in values (`500/500/1250/750` walking, `750/1500/500/1250` reposition, `10000` ms cooldown).
- Increase a value if the character falls short; decrease it if it overshoots. Edits also apply to a run already in progress (from the next loop cycle).

    ![Farm Beef Tendon Config](assets/FarmBeefTendonConfig.png)

### Macro Recorder (not recommended)

Since **Where Winds Meet v1.7**, rapid successive key taps no longer move
the character reliably. Macro Recorder scripts using repeated keypress
loops are therefore broken or imprecise:

| Loop type                         | Result      | Reason                                                                       |
| --------------------------------- | ----------- | ---------------------------------------------------------------------------- |
| `Repeat from label for X times`   | ❌ Broken   | Rapid taps make the character move erratically                               |
| `Repeat from label for X seconds` | ⚠️ Unusable | Timer only accepts whole seconds; movement here needs ~100–2000 ms precision |

You may still experiment with Macro Recorder if you prefer a visual
workflow, but for reliable movement timing AutoHotkey is strongly
recommended. See the image below for where to update your key timings/repetitions.

![Farm Beef Tendon Macro Recorder](assets/FarmBeefTendonMacroRecorder.png)

### Tower Layout

Build the tower like below so the character cannot walk outside:

![Beef Tendon Farm Tower](assets/BeefTendonFarmTower.jpg)

---

## Disclaimer

This tool automates keyboard inputs for _Where Winds Meet_. Use it at your own risk. Automation may violate the game's Terms of Service and could result in account penalties. The author is not responsible for any consequences arising from its use.

---

## License

MIT — see [LICENSE](LICENSE).
