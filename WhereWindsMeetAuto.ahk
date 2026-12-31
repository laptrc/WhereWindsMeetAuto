#Requires AutoHotkey v2.0

SetTitleMatchMode 3   ; exact title match — GAME_TITLE must match precisely

if A_IsCompiled {
    TraySetIcon A_ScriptFullPath, , true
} else {
    iconPath := A_ScriptDir "\assets\logo.ico"
    if FileExist(iconPath)
        TraySetIcon iconPath, , true
}

; =============================================================================
; Global State
; =============================================================================

; Title of the game window — single source of truth used throughout the script.
; User-editable via the GUI input box; persisted in WWM_Settings.ini.
global DEFAULT_GAME_TITLE := "Where Winds Meet"
global GAME_TITLE := DEFAULT_GAME_TITLE
global SETTINGS_INI := A_ScriptDir "\WWM_Settings.ini"

; Fixed display title of this app (GUI window, MsgBox titles) — never changes
; with the game window title.
global APP_TITLE := "Where Winds Meet Auto"

; Name of the currently active macro, or "" if none is running.
; Prevents two macros from running simultaneously.
global activeMacro := ""

; Set to true by the Esc hotkey to signal the active macro to stop.
; Reset to false at the start of each macro run.
global stopRequested := false

; AutoCode configuration and state (redeem gift codes)
; All settings (window title + AutoCode) live in WWM_Settings.ini.
global AUTO_CODE_CONFIG := SETTINGS_INI
global AUTO_CODE_CONFIG_LEGACY := A_ScriptDir "\WWM_AutoCode.ini"
global AUTO_CODE_ACTION_DELAY := 500
global AUTO_CODE_LINE_DELAY := 500
global AUTO_CODE_COLOR_TOLERANCE := 30
global AUTO_CODE_COLOR_INITIAL_WAIT := 350
global AUTO_CODE_COLOR_CHECK_TIMEOUT := 1200
global AUTO_CODE_COLOR_CHECK_INTERVAL := 100

global autoCodeP1X := 0
global autoCodeP1Y := 0
global autoCodeP1Color := 0
global autoCodeP1Set := false
global autoCodeP2X := 0
global autoCodeP2Y := 0
global autoCodeP2Set := false
global autoCodeP3X := 0
global autoCodeP3Y := 0
global autoCodeP3Set := false

global autoCodeGui := 0
global autoCodeGuiVisible := false
global autoCodeCodeBox := 0
global autoCodeProfileSelect := 0
global autoCodeDelayEdit := 0
global autoCodeLineDelayEdit := 0
global autoCodeP1Text := 0
global autoCodeP2Text := 0
global autoCodeP3Text := 0
global autoCodeActiveText := 0
global autoCodeProfiles := []
global autoCodeCurrentProfile := ""
global autoCodeProfileSyncing := false

global toxicPowderWbwWaitEdit := 0

; Farm Beef Tendon — tunable movement holds and cooldown wait. Edited through
; the Config sub window, persisted in WWM_Settings.ini under [BeefTendon].
; Every field's `def` is the source default used by the RESET button.
global BEEF_TENDON_SECTION := "BeefTendon"
global BEEF_TENDON_FIELDS := [
    { key: "WalkS", label: "Move Down:", def: 500, section: "walk" },
    { key: "WalkA", label: "Move Left:", def: 500, section: "walk" },
    { key: "WalkW", label: "Move Up:", def: 1250, section: "walk" },
    { key: "WalkD", label: "Move Right:", def: 750, section: "walk" },
    { key: "ReposA", label: "Move Left:", def: 750, section: "repos" },
    { key: "ReposS", label: "Move Down:", def: 1500, section: "repos" },
    { key: "ReposD", label: "Move Right:", def: 500, section: "repos" },
    { key: "ReposW", label: "Move Up:", def: 1250, section: "repos" },
    { key: "Cooldown", label: "Cooldown wait:", def: 10000, section: "timing" },
]
global beefTendonCfg := Map()
global beefTendonConfigGui := 0
global beefTendonConfigEdits := 0
global beefTendonConfigActiveText := 0

; Loads the saved game window title (falls back to the default if missing/empty).
LoadGameTitleSetting() {
    global GAME_TITLE, SETTINGS_INI
    saved := IniRead(SETTINGS_INI, "Window", "Title", "")
    GAME_TITLE := saved != "" ? saved : DEFAULT_GAME_TITLE
}

; One-time migration: moves all sections/keys from the old WWM_AutoCode.ini into
; WWM_Settings.ini, then deletes the legacy file. Only deletes on full success.
MigrateLegacyAutoCodeIni() {
    global AUTO_CODE_CONFIG, AUTO_CODE_CONFIG_LEGACY
    if !FileExist(AUTO_CODE_CONFIG_LEGACY)
        return
    try {
        for _, section in StrSplit(IniRead(AUTO_CODE_CONFIG_LEGACY), "`n", "`r") {
            if section = ""
                continue
            for _, kv in StrSplit(IniRead(AUTO_CODE_CONFIG_LEGACY, section), "`n", "`r") {
                pos := InStr(kv, "=")
                if pos > 1
                    IniWrite(SubStr(kv, pos + 1), AUTO_CODE_CONFIG, section, SubStr(kv, 1, pos - 1))
            }
        }
        FileDelete(AUTO_CODE_CONFIG_LEGACY)
    }
    catch as err {
        MsgBox("Could not migrate WWM_AutoCode.ini to WWM_Settings.ini: " err.Message, APP_TITLE, "Icon!")
        return
    }
}

MigrateLegacyAutoCodeIni()

LoadSettings()

LoadBeefTendonSettings()

LoadGameTitleSetting()

; =============================================================================
; Helper Functions
; =============================================================================

; Hotkey handler registered while a macro is running.
; Uses a named function (not a closure) to avoid by-ref capture issues.
StopMacroRequest(ignoreFocus := false) {
    global stopRequested, GAME_TITLE, activeMacro
    if ignoreFocus !== true && activeMacro != "Redeem Gift Codes" && !WinActive(GAME_TITLE)
        return
    stopRequested := true
}

; Silent sync: saves the title typed in the GUI input to GAME_TITLE + INI.
; Skips when the input is empty or unchanged. No dialogs — callers report errors.
SyncGameTitleFromInput() {
    global GAME_TITLE, SETTINGS_INI, gameTitleEdit
    if !IsObject(gameTitleEdit)
        return
    newTitle := Trim(gameTitleEdit.Value)
    if newTitle = "" || newTitle = GAME_TITLE
        return
    GAME_TITLE := newTitle
    IniWrite(newTitle, SETTINGS_INI, "Window", "Title")
}

; Apply button: validates the GUI input, saves it, and warns if no window
; matches the title yet.
ApplyGameTitle(*) {
    global GAME_TITLE, gameTitleEdit
    if Trim(gameTitleEdit.Value) = "" {
        MsgBox("Please enter a window title.", APP_TITLE, "Icon!")
        return
    }
    SyncGameTitleFromInput()
    if !WinExist(GAME_TITLE)
        MsgBox("No window named '" GAME_TITLE "' found. Macros will start once the game is running.", APP_TITLE, "Icon!")
}

; Attempts to start a macro. Returns true if the macro may proceed, false if
; any other macro is already running.
; Resets stopRequested and enables the Esc hotkey.
StartMacro(name) {
    global activeMacro, stopRequested
    SyncGameTitleFromInput()
    if activeMacro != ""
        return false
    activeMacro := name
    stopRequested := false
    Hotkey "Esc", StopMacroRequest, "On"
    return true
}

; Cleans up after a macro loop ends: resets the global active macro tracker
; and disables the Esc hotkey.
StopMacro() {
    global activeMacro
    activeMacro := ""
    Hotkey "Esc", "Off"
}

; Sleeps for ms milliseconds in 50 ms increments, returning early if
; stopRequested is set. This keeps Esc responsive during long waits.
SleepChecked(ms) {
    global stopRequested
    loop (ms // 50) {
        if stopRequested
            return
        Sleep 50
    }
    remainder := Mod(ms, 50)
    if remainder > 0 && !stopRequested
        Sleep remainder
}

; Focuses the game window. Returns true on success, false if the window was
; not found or could not be activated within 3 seconds.
; Syncs GAME_TITLE from the GUI input first, so typing a new title takes effect
; even without pressing Apply.
FocusGame() {
    global GAME_TITLE
    SyncGameTitleFromInput()
    if !WinExist(GAME_TITLE) {
        MsgBox(GAME_TITLE " is not running.", APP_TITLE, "Icon!")
        return false
    }
    WinActivate GAME_TITLE
    WinWaitActive GAME_TITLE, , 3
    if WinActive(GAME_TITLE)
        return true
    MsgBox("Could not focus " GAME_TITLE ".", APP_TITLE, "Icon!")
    return false
}

; Sends keystrokes directly to the game window without requiring focus.
GameSend(keys) {
    global GAME_TITLE
    ControlSend keys, , GAME_TITLE
}

; Holds a key down for ms milliseconds, then releases it.
GameHold(key, ms) {
    GameSend "{" key " down}"
    SleepChecked ms
    GameSend "{" key " up}"
}

; Factory that captures fn at call time so each button gets its own closure.
MakeStartHandler(fn, shouldFocusGame := true) {
    return shouldFocusGame ? ((*) => (FocusGame() && fn())) : ((*) => fn())
}

OpenLink(ctrl, id, href) {
    Run href
}

MakeUrlText(url) {
    return '<a href="' url '">Youtube Guide</a>'
}

; =============================================================================
; Macro Functions
; =============================================================================

RunCatchFish(*) {
    global stopRequested
    if !StartMacro("Catch Fish")
        return
    loop {
        if stopRequested
            break
        GameSend "{Alt down}"
        SleepChecked 1000
        GameSend "2"
        GameSend "{Alt up}"
        SleepChecked 1000
    }
    StopMacro()
}

RunToxicPowderWBW(*) {
    global stopRequested, toxicPowderWbwWaitEdit
    if !StartMacro("Farm Toxic Powder (Wind Beneath Wings)")
        return
    longWaitMs := 10000
    if IsObject(toxicPowderWbwWaitEdit) {
        try longWaitMs := Integer(toxicPowderWbwWaitEdit.Value)
        catch
            longWaitMs := 10000
        longWaitMs := Max(0, longWaitMs)
    }
    loop {
        if stopRequested
            break
        GameHold("Space", 1000)
        SleepChecked 750
        GameSend "{Space}"
        SleepChecked 4500
        GameSend "q"
        SleepChecked 1500
        GameSend "1"
        SleepChecked longWaitMs
    }
    StopMacro()
}

RunToxicPowderSilkbind(*) {
    global stopRequested
    if !StartMacro("Farm Toxic Powder (Silkbind - Deluge)")
        return
    loop {
        if stopRequested
            break
        GameHold("Space", 1000)
        SleepChecked 750
        GameSend "{Space}"
        SleepChecked 4500
        GameSend "q"
        SleepChecked 1500
        GameSend "1"
        SleepChecked 3000
        GameSend "q"
        SleepChecked 1000
        GameSend "q"
        SleepChecked 6000
    }
    StopMacro()
}

RunBeefTendon(*) {
    global stopRequested, beefTendonCfg
    if !StartMacro("Farm Beef Tendon")
        return
    cfg := BeefTendonValues()
    loop {
        if stopRequested
            break
        GameHold("Space", 1000)
        SleepChecked 750
        GameSend "{Space}"
        SleepChecked 4500
        GameSend "q"
        SleepChecked 1500
        GameSend "1"
        SleepChecked 3000
        GameSend "q"
        SleepChecked 1000
        GameSend "q"
        SleepChecked 3000
        ; --- walk to drops ---
        GameHold("s", cfg["WalkS"])
        GameHold("a", cfg["WalkA"])
        GameHold("w", cfg["WalkW"])
        GameHold("d", cfg["WalkD"])
        ; --- loot drops ---
        SleepChecked 200
        GameSend "f"
        ; --- reposition for next loop ---
        GameHold("a", cfg["ReposA"])
        GameHold("s", cfg["ReposS"])
        GameHold("d", cfg["ReposD"])
        GameHold("w", cfg["ReposW"])
        ; --- wait for cooldown ---
        SleepChecked cfg["Cooldown"]
    }
    StopMacro()
}

RunGatherHerbF(*) {
    global stopRequested
    if !StartMacro("Gather Herb (F)")
        return
    loop {
        if stopRequested
            break
        GameSend "f"
        SleepChecked 200
        GameSend "z"
        SleepChecked 200
    }
    StopMacro()
}

RunGatherHerbN(*) {
    global stopRequested
    if !StartMacro("Gather Herb (N)")
        return
    loop {
        if stopRequested
            break
        GameSend "{n down}"
        SleepChecked 1000
        GameSend "{n up}"
        SleepChecked 100
        GameSend "{Esc}"
        SleepChecked 200
        GameSend "z"
        SleepChecked 200
    }
    StopMacro()
}

RunGatherHerbFleethoof(*) {
    global stopRequested
    if !StartMacro("Gather Herb (Fleethoof)")
        return
    loop {
        if stopRequested
            break
        GameSend "6"
        SleepChecked 200
        GameSend "1"
        SleepChecked 200
    }
    StopMacro()
}

RunMineStone(*) {
    global stopRequested
    if !StartMacro("Mine Stone")
        return
    loop {
        if stopRequested
            break
        GameSend "q"
        SleepChecked 200
        GameSend "``"
        SleepChecked 200
    }
    StopMacro()
}

RunPlaySwing(*) {
    global stopRequested
    if !StartMacro("Play Swing")
        return
    loop {
        if stopRequested
            break
        GameSend "f"
        SleepChecked 200
    }
    StopMacro()
}

RunSandstormTavern(*) {
    global stopRequested
    if !StartMacro("Sandstorm Tavern")
        return
    ; Dialogue choices per tavern run, one per 15 s step.
    dialogueKeys := ["n", "y", "n", "n", "y"]
    dialogueWait := 15000
    loop {
        if stopRequested
            break
        GameHold("w", 900)
        SleepChecked 1000
        GameSend "f"
        SleepChecked dialogueWait
        for key in dialogueKeys {
            if stopRequested
                break
            GameSend key
            SleepChecked dialogueWait
        }
        if stopRequested
            break
        SleepChecked dialogueWait
        GameSend "f"
        SleepChecked dialogueWait
    }
    StopMacro()
}

RunAutoCode(*) {
    AutoCodeShowGui()
}

; =============================================================================
; Hotkeys
; =============================================================================

^!c:: RunCatchFish()            ; Ctrl+Alt+C — Catch Fish
^!w:: RunToxicPowderWBW()      ; Ctrl+Alt+W — Farm Toxic Powder (Wind Beneath Wings)
^!s:: RunToxicPowderSilkbind() ; Ctrl+Alt+S — Farm Toxic Powder (Silkbind - Deluge)
^!b:: RunBeefTendon()          ; Ctrl+Alt+B — Farm Beef Tendon
^!f:: RunGatherHerbF() ; Ctrl+Alt+F — Gather Herb (F)
^!n:: RunGatherHerbN() ; Ctrl+Alt+N — Gather Herb (N)
^!6:: RunGatherHerbFleethoof() ; Ctrl+Alt+6 — Gather Herb (Fleethoof)
^!m:: RunMineStone()   ; Ctrl+Alt+M — Mine Stone
^!p:: RunPlaySwing()   ; Ctrl+Alt+P — Play Swing
^!t:: RunSandstormTavern() ; Ctrl+Alt+T — Sandstorm Tavern

; =============================================================================
; GUI — Feature list with hotkeys, notes, and Start buttons
; =============================================================================

global features := [{ name: "Catch Fish",
    hotkey: "Ctrl+Alt+C",
    url: "",
    notes: "Requires: Alt+2 set to Tai Chi" }, { name: "★ Farm Toxic Powder (Wind Beneath Wings)",
        hotkey: "Ctrl+Alt+W",
        url: "https://www.youtube.com/watch?v=hl45VFzlvcY",
        notes: "Requires: Toxic Powder Farm Tower, Wind Beneath Wings, Auto Recovery`nKeys: Space (Jump), Q (Mighty Drop), 1 (Dragon's Breath)" }, { name: "Farm Toxic Powder (Silkbind - Deluge)",
            url: "https://www.youtube.com/watch?v=hl45VFzlvcY",
            hotkey: "Ctrl+Alt+S",
            notes: "Requires: Toxic Powder Farm Tower, Silkbind - Deluge`nKeys: Space (Jump), Q (Mighty Drop), 1 (Dragon's Breath)" }, { name: "⚠️ Farm Beef Tendon",
                url: "https://www.youtube.com/watch?v=QqNRHs7eag0",
                hotkey: "Ctrl+Alt+B",
                notes: "Requires: Beef Tendon Farm Tower, Silkbind - Deluge (Wind Beneath Wings not working)`nKeys: Space (Jump), Q (Mighty Drop), 1 (Dragon's Breath)" }, { name: "Gather Herb (F)",
                    hotkey: "Ctrl+Alt+F",
                    url: "",
                    notes: "Requires: Horse - Spirited Courser (call it, press F to mount)`nKeys: F (Interaction), Z (Temp Skill)" }, { name: "Gather Herb (N)",
                        hotkey: "Ctrl+Alt+N",
                        url: "",
                        notes: "Requires: Horse - Spirited Courser, map marker placed`nKeys: N (Wayfinder), Z (Temp Skill)" }, { name: "★ Gather Herb (Fleethoof)",
                            hotkey: "Ctrl+Alt+6",
                            url: "",
                            notes: "Requires: Horse - Fleethoof, 1 set to Spirit Gift - Gather`nKeys: 6 (Call Horse), 1 (Spirit Gift Skill)" }, { name: "Mine Stone",
                                hotkey: "Ctrl+Alt+M",
                                url: "",
                                notes: "Requires: Weapon - Thundercry Blade`nKeys: Q (Martial Art Skill), ``/~ (Special Skill)" }, { name: "Play Swing",
                                    hotkey: "Ctrl+Alt+P",
                                    url: "",
                                    notes: "Go to Swing Play on a boat, press F to sit down first`nKeys: F (Interaction)" }, { name: "Sandstorm Tavern",
                                        hotkey: "Ctrl+Alt+T",
                                        url: "",
                                        notes: "Requires: Speed ×3, tick `"Don't remind today`"`nKeys: N, Y (cycle: N -> Y -> N -> N -> Y)" },
{ name: "Redeem Gift Codes",
    hotkey: "F1/F2/F3/F5",
    url: "https://www.youtube.com/watch?v=EMZKfgAHP5k",
    focusGame: false,
    notes: "Set P1/P2/P3 in sub window, then press F5 or Start`nKeys: F1/F2/F3 (Set Points), F5 (Start), Esc (Stop while running)" },
]

; Function references in the same order as features above.
global macroFuncs := [RunCatchFish, RunToxicPowderWBW, RunToxicPowderSilkbind, RunBeefTendon, RunGatherHerbF,
    RunGatherHerbN, RunGatherHerbFleethoof, RunMineStone, RunPlaySwing, RunSandstormTavern, RunAutoCode]

AppGui := Gui("-Resize", APP_TITLE)

; --- Status row ---
AppGui.SetFont("s9 Norm", "Segoe UI")
AppGui.Add("Text", "x12 y15 w98", "Active Macro:")
AppGui.SetFont("s10 Bold", "Segoe UI")
global activeLabel := AppGui.Add("Text", "x113 y14 w879", "None")

; --- Divider ---
AppGui.Add("Text", "x8 y34 w984 h1 +0x10")

; --- Column headers (2 columns) ---
AppGui.SetFont("s8 Bold", "Segoe UI")
AppGui.Add("Text", "x12  y44 w294", "FEATURE")
AppGui.Add("Text", "x314 y44 w90", "HOTKEY")
AppGui.Add("Text", "x412 y44 w80", "ACTION")
AppGui.Add("Text", "x502 y44 w294", "FEATURE")
AppGui.Add("Text", "x804 y44 w90", "HOTKEY")
AppGui.Add("Text", "x902 y44 w80", "ACTION")

; --- Feature rows (2 columns: feature 1-half left, rest right) ---
colX := [12, 502]
colY := [62, 62]
half := Ceil(features.Length / 2)
for i, feat in features {
    fn := macroFuncs[i]
    c := (i <= half) ? 1 : 2
    x := colX[c]
    rowY := colY[c]

    ; Feature name (bold heading), hotkey, and Start button
    AppGui.SetFont("s10 Bold", "Segoe UI")
    AppGui.Add("Text", "x" x "  y" rowY " w294 h22", feat.name)
    AppGui.SetFont("s10 Norm", "Segoe UI")
    AppGui.Add("Text", "x" (x + 302) " y" rowY " w90 h22", feat.hotkey)
    btn := AppGui.Add("Button", "x" (x + 400) " y" (rowY - 1) " w80 h24", "Start")
    btn.OnEvent("Click", MakeStartHandler(fn, feat.HasProp("focusGame") ? feat.focusGame : true))
    rowY += 24

    ; Notes (secondary, indented)
    AppGui.SetFont("s8 Norm", "Segoe UI")
    noteLines := StrSplit(feat.notes, "`n").Length
    noteH := noteLines * 16
    AppGui.Add("Text", "x" (x + 12) " y" rowY " w460 h" noteH, feat.notes)
    rowY += noteH
    if feat.url != "" {
        linkH := 16
        lnk := AppGui.Add("Link", "x" (x + 12) " y" rowY " w460 h" linkH, MakeUrlText(feat.url))
        lnk.OnEvent("Click", OpenLink)
        rowY += linkH
    }

    if feat.name = "★ Farm Toxic Powder (Wind Beneath Wings)" {
        AppGui.SetFont("s8 Norm", "Segoe UI")
        AppGui.Add("Text", "x" (x + 12) " y" rowY " w120 h21", "Cooldown wait:")
        global toxicPowderWbwWaitEdit := AppGui.AddEdit("x" (x + 132) " y" rowY " w70 h21", "10000")
        toxicPowderWbwWaitEdit.OnEvent("Change", SaveWaitSettings)
        AppGui.Add("Text", "x" (x + 206) " y" (rowY + 2) " w30 h21", "ms")
        rowY += 24
    }

    if feat.name = "⚠️ Farm Beef Tendon" {
        AppGui.SetFont("s8 Norm", "Segoe UI")
        btnBeefConfig := AppGui.Add("Button", "x" (x + 12) " y" (rowY - 1) " w90 h23", "Config")
        btnBeefConfig.OnEvent("Click", (*) => BeefTendonShowConfig())
        AppGui.Add("Text", "x" (x + 110) " y" (rowY + 3) " w360 h21", "Movement timings + cooldown wait")
        rowY += 24
    }
    rowY += 12
    colY[c] := rowY
}

; --- Divider ---
AppGui.Add("Text", "x8 y" Max(colY[1], colY[2]) " w984 h1 +0x10")
rowY := Max(colY[1], colY[2]) + 10

; --- Stop button + hint ---
AppGui.SetFont("s9 Norm", "Segoe UI")
stopBtn := AppGui.Add("Button", "x12 y" rowY " w90 h26", "Stop")
stopBtn.OnEvent("Click", (*) => StopMacroRequest(true))
AppGui.SetFont("s8 Norm", "Segoe UI")
AppGui.Add("Text", "x112 y" (rowY + 6) " w880", "Esc stops macro when game is focused (or during Redeem Gift Codes).")
rowY += 34

; --- Game window title input ---
AppGui.SetFont("s9 Norm", "Segoe UI")
AppGui.Add("Text", "x12 y" rowY " w130 h21", "Game Window Title:")
global gameTitleEdit := AppGui.AddEdit("x145 y" rowY " w747 h21", GAME_TITLE)
applyTitleBtn := AppGui.Add("Button", "x897 y" (rowY - 1) " w80 h24", "Apply")
applyTitleBtn.OnEvent("Click", ApplyGameTitle)
rowY += 30
AppGui.SetFont("s8 Norm", "Segoe UI")
AppGui.Add("Text", "x12 y" rowY " w980", "Note: while any macro is active, the script sends Space once during 04:05 Asia/Ho_Chi_Minh (UTC+7) to close the Monthly Pass popup.")

AppGui.Show("w1000")

; The cooldown edits are created after LoadSettings() runs, so populate them
; (and their saved INI values) now that the controls exist.
ApplyLoadedWaitSettings()

; --- Close button hides the window instead of exiting ---
AppGui.OnEvent("Close", (*) => AppGui.Hide())

; --- Tray icon: double-click to restore the window ---
A_TrayMenu.Insert("1&", "Show", (*) => AppGui.Show())
A_TrayMenu.Default := "Show"

; =============================================================================
; UI update timer (200 ms) — syncs Active label
; =============================================================================

UpdateUI() {
    global activeMacro, activeLabel, autoCodeActiveText, beefTendonConfigActiveText
    text := (activeMacro != "") ? activeMacro : "None"
    activeLabel.Text := text
    if IsObject(autoCodeActiveText)
        autoCodeActiveText.Text := text
    if IsObject(beefTendonConfigActiveText)
        beefTendonConfigActiveText.Text := text
}

AutoDismissMonthlyPassPopup() {
    global activeMacro
    if activeMacro = ""
        return
    ; Asia/Ho_Chi_Minh is fixed at UTC+7, so derive the target time from UTC.
    if FormatTime(DateAdd(A_NowUTC, 7, "Hours"), "HHmm") != "0405"
        return
    GameSend "{Space}"
}

SetTimer UpdateUI, 200
SetTimer AutoDismissMonthlyPassPopup, 60000

AutoCodeShowGui() {
    global autoCodeGui, autoCodeGuiVisible
    if !IsObject(autoCodeGui)
        AutoCodeCreateGui()
    AutoCodeRefreshProfileOptions()
    AutoCodeRefreshPointLabels()
    autoCodeGui.Show("w1000")
    autoCodeGuiVisible := true
}

AutoCodeCreateGui() {
    global APP_TITLE, autoCodeGui, autoCodeCodeBox, autoCodeProfileSelect, autoCodeDelayEdit, autoCodeLineDelayEdit
    global autoCodeP1Text, autoCodeP2Text, autoCodeP3Text, autoCodeActiveText

    autoCodeGui := Gui("-Resize", APP_TITLE " — Auto Code")

    ; --- Profile row (mirrors the main window status row) ---
    autoCodeGui.SetFont("s9 Norm", "Segoe UI")
    autoCodeGui.Add("Text", "x12 y15 w98", "Profile:")
    autoCodeProfileSelect := autoCodeGui.AddDropDownList("x113 y12 w200", [])
    autoCodeProfileSelect.OnEvent("Change", AutoCodeOnProfileChanged)
    btnUseCurrent := autoCodeGui.Add("Button", "x321 y11 w95 h24", "Use Current")
    btnUseCurrent.OnEvent("Click", (*) => AutoCodeUseCurrentResolutionProfile())
    autoCodeGui.SetFont("s8 Norm", "Segoe UI")
    autoCodeGui.Add("Text", "x424 y17 w570", "Profiles are named by resolution. F1/F2/F3 capture points for the selected one.")

    ; --- Divider ---
    autoCodeGui.Add("Text", "x8 y40 w984 h1 +0x10")

    ; --- Column headers (2 columns) ---
    autoCodeGui.SetFont("s8 Bold", "Segoe UI")
    autoCodeGui.Add("Text", "x12 y50 w294", "CODE LIST")
    autoCodeGui.Add("Text", "x502 y50 w294", "POINTS")
    autoCodeGui.Add("Text", "x804 y50 w184", "ACTION")

    ; --- Left column: code list ---
    autoCodeCodeBox := autoCodeGui.Add("Edit", "x12 y68 w480 h300 Multi VScroll")
    btnFormat := autoCodeGui.Add("Button", "x12 y376 w480 h26", "FORMAT (keep only codes)")
    btnFormat.OnEvent("Click", (*) => AutoCodeFormatCodeList())
    autoCodeGui.SetFont("s8 Norm", "Segoe UI")
    autoCodeGui.Add("Text", "x12 y408 w480", "Paste anything — FORMAT keeps only the codes, one per line.")

    ; --- Right column: point rows ---
    autoCodeGui.SetFont("s9 Norm", "Segoe UI")
    autoCodeGui.Add("Text", "x502 y72 w28", "P1:")
    autoCodeP1Text := autoCodeGui.AddText("x534 y72 w246 h22", AutoCodePointText(1))
    btnP1 := autoCodeGui.Add("Button", "x790 y68 w95 h24", "SET (F1)")
    btnP1.OnEvent("Click", (*) => AutoCodeSetPointFromButton(1))

    autoCodeGui.Add("Text", "x502 y104 w28", "P2:")
    autoCodeP2Text := autoCodeGui.AddText("x534 y104 w246 h22", AutoCodePointText(2))
    btnP2 := autoCodeGui.Add("Button", "x790 y100 w95 h24", "SET (F2)")
    btnP2.OnEvent("Click", (*) => AutoCodeSetPointFromButton(2))

    autoCodeGui.Add("Text", "x502 y136 w28", "P3:")
    autoCodeP3Text := autoCodeGui.AddText("x534 y136 w246 h22", AutoCodePointText(3))
    btnP3 := autoCodeGui.Add("Button", "x790 y132 w95 h24", "SET (F3)")
    btnP3.OnEvent("Click", (*) => AutoCodeSetPointFromButton(3))

    autoCodeGui.SetFont("s8 Norm", "Segoe UI")
    autoCodeGui.Add("Text", "x534 y166 w351 h30", "P1 = code input, P2 = redeem button, P3 = confirm. P1 colour is used to detect a successful redeem.")

    ; --- Right column: timing ---
    autoCodeGui.SetFont("s8 Bold", "Segoe UI")
    autoCodeGui.Add("Text", "x502 y204 w486", "TIMING")
    autoCodeGui.SetFont("s9 Norm", "Segoe UI")
    autoCodeGui.Add("Text", "x502 y226 w110", "Action delay:")
    autoCodeDelayEdit := autoCodeGui.Add("Edit", "x614 y222 w70 h21", AUTO_CODE_ACTION_DELAY)
    autoCodeGui.Add("Text", "x690 y226 w30", "ms")
    autoCodeGui.Add("Text", "x502 y254 w110", "Line delay:")
    autoCodeLineDelayEdit := autoCodeGui.Add("Edit", "x614 y250 w70 h21", AUTO_CODE_LINE_DELAY)
    autoCodeGui.Add("Text", "x690 y254 w30", "ms")

    ; --- Right column: live status (mirrors the main window status row) ---
    autoCodeGui.SetFont("s8 Bold", "Segoe UI")
    autoCodeGui.Add("Text", "x502 y300 w486", "STATUS")
    autoCodeGui.SetFont("s9 Norm", "Segoe UI")
    autoCodeGui.Add("Text", "x502 y322 w110", "Active Macro:")
    autoCodeGui.SetFont("s9 Bold", "Segoe UI")
    autoCodeActiveText := autoCodeGui.Add("Text", "x614 y322 w374 h22", "None")

    ; --- Divider ---
    autoCodeGui.Add("Text", "x8 y436 w984 h1 +0x10")

    ; --- Footer: Start / Stop + hint (same style as main window) ---
    btnStart := autoCodeGui.Add("Button", "x12 y446 w145 h30", "START (F5)")
    btnStop := autoCodeGui.Add("Button", "x165 y446 w145 h30", "STOP (ESC)")
    btnStart.OnEvent("Click", (*) => AutoCodeStart())
    btnStop.OnEvent("Click", (*) => AutoCodeStop())
    autoCodeGui.SetFont("s8 Norm", "Segoe UI")
    autoCodeGui.Add("Text", "x320 y454 w676", "F1/F2/F3 = Set | F5 = Start | ESC = Stop")

    autoCodeGui.SetFont("s8 Norm", "Segoe UI")
    autoCodeGui.Add("Text", "x12 y486 w980", "Note: only the game window is clicked; each code is typed with Ctrl+A and Ctrl+V into the P1 field.")

    autoCodeGui.OnEvent("Close", (*) => AutoCodeHideGui())
}

AutoCodeHideGui() {
    global autoCodeGui, autoCodeGuiVisible
    if IsObject(autoCodeGui)
        autoCodeGui.Hide()
    autoCodeGuiVisible := false
}

AutoCodeRefreshPointLabels() {
    global autoCodeP1Text, autoCodeP2Text, autoCodeP3Text
    if IsObject(autoCodeP1Text)
        autoCodeP1Text.Text := AutoCodePointText(1)
    if IsObject(autoCodeP2Text)
        autoCodeP2Text.Text := AutoCodePointText(2)
    if IsObject(autoCodeP3Text)
        autoCodeP3Text.Text := AutoCodePointText(3)
}

AutoCodeNormalizeProfileName(name) {
    cleaned := Trim(name)
    return cleaned = "" ? "Default" : cleaned
}

AutoCodeGetCurrentResolutionProfile() {
    global GAME_TITLE
    hwnd := WinExist(GAME_TITLE)
    if hwnd {
        WinGetClientPos(&gameX, &gameY, &gameW, &gameH, "ahk_id " hwnd)
        if gameW > 0 && gameH > 0
            return gameW "x" gameH
    }
    return A_ScreenWidth "x" A_ScreenHeight
}

AutoCodeFindProfileIndex(profileName) {
    global autoCodeProfiles
    for i, name in autoCodeProfiles {
        if name = profileName
            return i
    }
    return 0
}

AutoCodeEnsureProfile(profileName) {
    global autoCodeProfiles
    profileName := AutoCodeNormalizeProfileName(profileName)
    if AutoCodeFindProfileIndex(profileName) = 0
        autoCodeProfiles.Push(profileName)
    return profileName
}

AutoCodeProfileSection(profileName) {
    safeName := RegExReplace(profileName, "[^0-9A-Za-z_]", "_")
    return "POINTS_" safeName
}

AutoCodeRefreshProfileOptions() {
    global autoCodeProfileSelect, autoCodeProfiles, autoCodeCurrentProfile, autoCodeProfileSyncing
    if !IsObject(autoCodeProfileSelect)
        return

    autoCodeProfileSyncing := true
    autoCodeProfileSelect.Delete()
    if autoCodeProfiles.Length = 0
        autoCodeProfiles.Push(AutoCodeGetCurrentResolutionProfile())
    autoCodeProfileSelect.Add(autoCodeProfiles)
    idx := AutoCodeFindProfileIndex(autoCodeCurrentProfile)
    if idx = 0 {
        idx := 1
        autoCodeCurrentProfile := autoCodeProfiles[1]
    }
    autoCodeProfileSelect.Choose(idx)
    autoCodeProfileSyncing := false
}

AutoCodeOnProfileChanged(ctrl, *) {
    global autoCodeProfileSyncing, autoCodeCurrentProfile
    if autoCodeProfileSyncing
        return
    selected := AutoCodeNormalizeProfileName(ctrl.Text)
    if selected = autoCodeCurrentProfile
        return
    AutoCodeSwitchProfile(selected)
}

AutoCodeSwitchProfile(profileName) {
    global autoCodeCurrentProfile
    profileName := AutoCodeEnsureProfile(profileName)
    autoCodeCurrentProfile := profileName
    AutoCodeLoadPointsForProfile(profileName)
    AutoCodeRefreshProfileOptions()
    AutoCodeRefreshPointLabels()
    SaveSettings()
}

AutoCodeUseCurrentResolutionProfile() {
    profileName := AutoCodeGetCurrentResolutionProfile()
    AutoCodeSwitchProfile(profileName)
    ToolTip("Using profile: " profileName)
    SetTimer(() => ToolTip(), -1200)
}

AutoCodeLoadPointsForProfile(profileName) {
    global AUTO_CODE_CONFIG
    global autoCodeP1X, autoCodeP1Y, autoCodeP1Color, autoCodeP1Set
    global autoCodeP2X, autoCodeP2Y, autoCodeP2Set
    global autoCodeP3X, autoCodeP3Y, autoCodeP3Set

    section := AutoCodeProfileSection(profileName)
    if !FileExist(AUTO_CODE_CONFIG) {
        autoCodeP1X := 0, autoCodeP1Y := 0, autoCodeP1Color := 0, autoCodeP1Set := false
        autoCodeP2X := 0, autoCodeP2Y := 0, autoCodeP2Set := false
        autoCodeP3X := 0, autoCodeP3Y := 0, autoCodeP3Set := false
        return
    }

    try {
        autoCodeP1X := Integer(IniRead(AUTO_CODE_CONFIG, section, "P1X", "0"))
        autoCodeP1Y := Integer(IniRead(AUTO_CODE_CONFIG, section, "P1Y", "0"))
        autoCodeP1Color := Integer(IniRead(AUTO_CODE_CONFIG, section, "P1COLOR", "0"))
        autoCodeP1Set := IniRead(AUTO_CODE_CONFIG, section, "P1SET", "0") = "1"
        autoCodeP2X := Integer(IniRead(AUTO_CODE_CONFIG, section, "P2X", "0"))
        autoCodeP2Y := Integer(IniRead(AUTO_CODE_CONFIG, section, "P2Y", "0"))
        autoCodeP2Set := IniRead(AUTO_CODE_CONFIG, section, "P2SET", "0") = "1"
        autoCodeP3X := Integer(IniRead(AUTO_CODE_CONFIG, section, "P3X", "0"))
        autoCodeP3Y := Integer(IniRead(AUTO_CODE_CONFIG, section, "P3Y", "0"))
        autoCodeP3Set := IniRead(AUTO_CODE_CONFIG, section, "P3SET", "0") = "1"
    }
    catch {
        autoCodeP1X := 0, autoCodeP1Y := 0, autoCodeP1Color := 0, autoCodeP1Set := false
        autoCodeP2X := 0, autoCodeP2Y := 0, autoCodeP2Set := false
        autoCodeP3X := 0, autoCodeP3Y := 0, autoCodeP3Set := false
    }
}

AutoCodeSetPointFromButton(number) {
    if !FocusGame()
        return
    ToolTip("Move mouse to Point " number "`nand press F" number " again.")
    SetTimer(() => ToolTip(), -2500)
}

AutoCodeSetPoint(number) {
    global GAME_TITLE
    global autoCodeP1X, autoCodeP1Y, autoCodeP1Color, autoCodeP1Set
    global autoCodeP2X, autoCodeP2Y, autoCodeP2Set
    global autoCodeP3X, autoCodeP3Y, autoCodeP3Set

    hwnd := WinExist(GAME_TITLE)
    if !hwnd || !WinActive("ahk_id " hwnd)
        return

    CoordMode "Mouse", "Screen"
    MouseGetPos(&screenX, &screenY)

    AutoCodeClientOriginToScreen(hwnd, &clientScreenX, &clientScreenY)
    x := screenX - clientScreenX
    y := screenY - clientScreenY

    WinGetClientPos(&gameX, &gameY, &gameW, &gameH, "ahk_id " hwnd)
    if (x < 0 || y < 0 || x >= gameW || y >= gameH) {
        ToolTip("Point must be inside the game window.")
        SetTimer(() => ToolTip(), -1500)
        return
    }

    switch number {
        case 1:
            autoCodeP1X := x
            autoCodeP1Y := y
            CoordMode "Pixel", "Screen"
            try autoCodeP1Color := PixelGetColor(screenX, screenY, "RGB")
            catch {
                MsgBox("Unable to capture Point 1.", APP_TITLE, "Icon!")
                return
            }
            autoCodeP1Set := true
        case 2:
            autoCodeP2X := x
            autoCodeP2Y := y
            autoCodeP2Set := true
        case 3:
            autoCodeP3X := x
            autoCodeP3Y := y
            autoCodeP3Set := true
    }

    SaveSettings()
    AutoCodeRefreshPointLabels()
    ToolTip("Point " number " saved")
    SetTimer(() => ToolTip(), -1000)
}

AutoCodeClientOriginToScreen(hwnd, &x, &y) {
    pt := Buffer(8, 0)
    NumPut("Int", 0, pt, 0)
    NumPut("Int", 0, pt, 4)
    DllCall("ClientToScreen", "Ptr", hwnd, "Ptr", pt)
    x := NumGet(pt, 0, "Int")
    y := NumGet(pt, 4, "Int")
}

AutoCodeGamePointToScreen(hwnd, clientX, clientY, &screenX, &screenY) {
    pt := Buffer(8, 0)
    NumPut("Int", clientX, pt, 0)
    NumPut("Int", clientY, pt, 4)
    DllCall("ClientToScreen", "Ptr", hwnd, "Ptr", pt)
    screenX := NumGet(pt, 0, "Int")
    screenY := NumGet(pt, 4, "Int")
}

AutoCodeClickGamePoint(clientX, clientY) {
    global GAME_TITLE, stopRequested
    if stopRequested
        return false

    hwnd := WinExist(GAME_TITLE)
    if !hwnd
        return false

    if !WinActive("ahk_id " hwnd) {
        if !FocusGame()
            return false
    }

    AutoCodeGamePointToScreen(hwnd, clientX, clientY, &screenX, &screenY)
    CoordMode "Mouse", "Screen"
    MouseMove(screenX, screenY, 0)
    Sleep 50
    if stopRequested
        return false
    Click "Left"
    return true
}

AutoCodeSleep(ms) {
    global stopRequested
    elapsed := 0
    while elapsed < ms {
        if stopRequested
            return false
        amount := Min(50, ms - elapsed)
        Sleep amount
        elapsed += amount
    }
    return true
}

AutoCodeReplaceInputWithCode(code) {
    global stopRequested
    if stopRequested
        return false

    SendEvent "^a"
    if !AutoCodeSleep(100)
        return false

    backup := ClipboardAll()
    A_Clipboard := ""
    A_Clipboard := code
    if !ClipWait(1) {
        A_Clipboard := backup
        return false
    }

    SendEvent "^v"
    Sleep 100
    A_Clipboard := backup
    return true
}

AutoCodeGetCurrentP1Color() {
    global GAME_TITLE, autoCodeP1X, autoCodeP1Y
    hwnd := WinExist(GAME_TITLE)
    if !hwnd
        return -1

    AutoCodeGamePointToScreen(hwnd, autoCodeP1X, autoCodeP1Y, &screenX, &screenY)
    CoordMode "Pixel", "Screen"
    try {
        return PixelGetColor(screenX, screenY, "RGB")
    }
    catch {
        return -1
    }
}

AutoCodeColorSimilar(color1, color2, tolerance) {
    r1 := (color1 >> 16) & 0xFF
    g1 := (color1 >> 8) & 0xFF
    b1 := color1 & 0xFF
    r2 := (color2 >> 16) & 0xFF
    g2 := (color2 >> 8) & 0xFF
    b2 := color2 & 0xFF
    return Abs(r1 - r2) <= tolerance && Abs(g1 - g2) <= tolerance && Abs(b1 - b2) <= tolerance
}

AutoCodeWaitForP1NormalColor() {
    global autoCodeP1Color, AUTO_CODE_COLOR_TOLERANCE, AUTO_CODE_COLOR_INITIAL_WAIT
    global AUTO_CODE_COLOR_CHECK_TIMEOUT, AUTO_CODE_COLOR_CHECK_INTERVAL, stopRequested

    if !AutoCodeSleep(AUTO_CODE_COLOR_INITIAL_WAIT)
        return false

    elapsed := 0
    while elapsed <= AUTO_CODE_COLOR_CHECK_TIMEOUT {
        if stopRequested
            return false
        currentColor := AutoCodeGetCurrentP1Color()
        if currentColor != -1 && AutoCodeColorSimilar(currentColor, autoCodeP1Color, AUTO_CODE_COLOR_TOLERANCE)
            return true
        if !AutoCodeSleep(AUTO_CODE_COLOR_CHECK_INTERVAL)
            return false
        elapsed += AUTO_CODE_COLOR_CHECK_INTERVAL
    }
    return false
}

AutoCodeParseCodes(raw) {
    codes := []
    for _, code in AutoCodeExtractCodes(raw)
        codes.Push(code)
    return codes
}

; Extracts only redemption codes from pasted text.
; Drops markdown fences, prose, URLs and blank lines, keeping only lines that
; consist of a single code token. Duplicates are removed, order preserved.
AutoCodeExtractCodes(raw) {
    codes := []
    seen := Map()

    Loop Parse, raw, "`n", "`r" {
        code := AutoCodeCleanCodeLine(A_LoopField)
        if code = "" || seen.Has(code)
            continue
        seen[code] := true
        codes.Push(code)
    }
    return codes
}

; Returns the line as a code when the whole line is exactly one code token.
; Skips ``` fences and strips bullets, backticks, asterisks and trailing punctuation.
AutoCodeCleanCodeLine(line) {
    line := Trim(line, " `t")
    if line = ""
        return ""

    ; Skip markdown code fences / inline backticks.
    if RegExMatch(line, "^" Chr(96) "+$") || RegExMatch(line, "^" Chr(96) "{3,}")
        return ""

    ; Strip list bullets and surrounding markdown emphasis.
    line := RegExReplace(line, "^(\s*[-*+•>]\s+)+", "")
    line := RegExReplace(line, "^\d+[.)]\s+", "")
    line := Trim(line, " `t" Chr(96) "*")
    ; Drop trailing punctuation such as "." "," ":" ";".
    line := RegExReplace(line, "[.,;:]+$", "")

    if RegExMatch(line, "^[0-9A-Za-z_-]{4,}$")
        return line
    return ""
}

AutoCodeFormatCodeList() {
    global autoCodeCodeBox
    if !IsObject(autoCodeCodeBox)
        return

    codes := AutoCodeExtractCodes(autoCodeCodeBox.Value)
    result := ""
    for _, code in codes
        result .= (result = "" ? "" : "`n") code

    autoCodeCodeBox.Value := result
    autoCodeCodeBox.Focus()
}

AutoCodeStart() {
    global activeMacro, stopRequested, GAME_TITLE
    global autoCodeP1Set, autoCodeP2Set, autoCodeP3Set
    global autoCodeP1X, autoCodeP1Y, autoCodeP2X, autoCodeP2Y, autoCodeP3X, autoCodeP3Y
    global autoCodeCodeBox, autoCodeDelayEdit, autoCodeLineDelayEdit
    global AUTO_CODE_ACTION_DELAY, AUTO_CODE_LINE_DELAY

    if activeMacro = "Redeem Gift Codes"
        return

    if !StartMacro("Redeem Gift Codes") {
        MsgBox("Another macro is running. Stop it before starting Auto Code.", APP_TITLE, "Icon!")
        return
    }

    if (!autoCodeP1Set || !autoCodeP2Set || !autoCodeP3Set) {
        MsgBox("Please set all three points first.", APP_TITLE, "Icon!")
        StopMacro()
        return
    }

    raw := autoCodeCodeBox.Value
    if Trim(raw) = "" {
        MsgBox("Please enter at least one code.", APP_TITLE, "Icon!")
        StopMacro()
        return
    }

    codes := AutoCodeParseCodes(raw)
    if codes.Length = 0 {
        StopMacro()
        return
    }

    try {
        delay := Integer(autoCodeDelayEdit.Value)
    }
    catch {
        delay := AUTO_CODE_ACTION_DELAY
    }
    delay := Max(50, delay)

    try {
        lineDelay := Integer(autoCodeLineDelayEdit.Value)
    }
    catch {
        lineDelay := AUTO_CODE_LINE_DELAY
    }
    lineDelay := Max(50, lineDelay)

    if !FocusGame() {
        StopMacro()
        return
    }

    needPoint1 := true
    completedAllCodes := true

    if !AutoCodeSleep(300)
        completedAllCodes := false

    if completedAllCodes {
        for _, code in codes {
            if stopRequested {
                completedAllCodes := false
                break
            }

            if !WinActive(GAME_TITLE) {
                if !FocusGame() {
                    completedAllCodes := false
                    stopRequested := true
                    break
                }
                if !AutoCodeSleep(300) {
                    completedAllCodes := false
                    break
                }
            }

            if needPoint1 {
                if !AutoCodeClickGamePoint(autoCodeP1X, autoCodeP1Y) {
                    completedAllCodes := false
                    break
                }
                if !AutoCodeSleep(delay) {
                    completedAllCodes := false
                    break
                }
            }

            if !AutoCodeClickGamePoint(autoCodeP2X, autoCodeP2Y) {
                completedAllCodes := false
                break
            }
            if !AutoCodeSleep(delay) {
                completedAllCodes := false
                break
            }

            if !AutoCodeReplaceInputWithCode(code) {
                completedAllCodes := false
                break
            }
            if !AutoCodeSleep(delay) {
                completedAllCodes := false
                break
            }

            if !AutoCodeClickGamePoint(autoCodeP3X, autoCodeP3Y) {
                completedAllCodes := false
                break
            }

            isNormal := AutoCodeWaitForP1NormalColor()
            if stopRequested {
                completedAllCodes := false
                break
            }
            needPoint1 := isNormal

            if !AutoCodeSleep(lineDelay) {
                completedAllCodes := false
                break
            }
        }
    }

    wasStopped := stopRequested
    stopRequested := false
    StopMacro()

    if wasStopped {
        ToolTip("Auto Code stopped.")
        SetTimer(() => ToolTip(), -1500)
        return
    }

    if completedAllCodes {
        ToolTip("All codes completed!")
        SetTimer(() => ToolTip(), -2500)
        return
    }

    ToolTip("Auto Code stopped.")
    SetTimer(() => ToolTip(), -1500)
}

AutoCodeStop() {
    global activeMacro, stopRequested
    if activeMacro = "Redeem Gift Codes"
        stopRequested := true
}

AutoCodePointText(number) {
    global autoCodeP1Set, autoCodeP1X, autoCodeP1Y
    global autoCodeP2Set, autoCodeP2X, autoCodeP2Y
    global autoCodeP3Set, autoCodeP3X, autoCodeP3Y
    switch number {
        case 1:
            if autoCodeP1Set
                return "X:" autoCodeP1X " Y:" autoCodeP1Y
        case 2:
            if autoCodeP2Set
                return "X:" autoCodeP2X " Y:" autoCodeP2Y
        case 3:
            if autoCodeP3Set
                return "X:" autoCodeP3X " Y:" autoCodeP3Y
    }
    return "Not set"
}

SaveSettings() {
    global AUTO_CODE_CONFIG, autoCodeProfiles, autoCodeCurrentProfile
    global autoCodeP1X, autoCodeP1Y, autoCodeP1Color, autoCodeP1Set
    global autoCodeP2X, autoCodeP2Y, autoCodeP2Set
    global autoCodeP3X, autoCodeP3Y, autoCodeP3Set
    global toxicPowderWbwWaitEdit

    profileName := AutoCodeEnsureProfile(autoCodeCurrentProfile)
    autoCodeCurrentProfile := profileName
    section := AutoCodeProfileSection(profileName)
    profilesText := ""
    for i, name in autoCodeProfiles {
        profilesText .= (i = 1 ? "" : "|") name
    }

    try {
        ; Only persist the cooldown edits when their GUI controls exist,
        ; otherwise a pre-GUI SaveSettings() would reset the saved values.
        if IsObject(toxicPowderWbwWaitEdit) {
            toxicPowderWbwWait := 10000
            try toxicPowderWbwWait := Integer(toxicPowderWbwWaitEdit.Value)
            catch
                toxicPowderWbwWait := 10000
            toxicPowderWbwWait := Max(0, toxicPowderWbwWait)
            IniWrite(toxicPowderWbwWait, AUTO_CODE_CONFIG, "Settings", "toxicPowderWbwWaitEdit")
        }

        IniWrite(profileName, AUTO_CODE_CONFIG, "META", "CurrentProfile")
        IniWrite(profilesText, AUTO_CODE_CONFIG, "META", "Profiles")
        IniWrite(autoCodeP1X, AUTO_CODE_CONFIG, section, "P1X")
        IniWrite(autoCodeP1Y, AUTO_CODE_CONFIG, section, "P1Y")
        IniWrite(autoCodeP1Color, AUTO_CODE_CONFIG, section, "P1COLOR")
        IniWrite(autoCodeP1Set ? 1 : 0, AUTO_CODE_CONFIG, section, "P1SET")
        IniWrite(autoCodeP2X, AUTO_CODE_CONFIG, section, "P2X")
        IniWrite(autoCodeP2Y, AUTO_CODE_CONFIG, section, "P2Y")
        IniWrite(autoCodeP2Set ? 1 : 0, AUTO_CODE_CONFIG, section, "P2SET")
        IniWrite(autoCodeP3X, AUTO_CODE_CONFIG, section, "P3X")
        IniWrite(autoCodeP3Y, AUTO_CODE_CONFIG, section, "P3Y")
        IniWrite(autoCodeP3Set ? 1 : 0, AUTO_CODE_CONFIG, section, "P3SET")
    }
}

LoadSettings() {
    global AUTO_CODE_CONFIG, autoCodeProfiles, autoCodeCurrentProfile
    global autoCodeP1X, autoCodeP1Y, autoCodeP1Color, autoCodeP1Set
    global autoCodeP2X, autoCodeP2Y, autoCodeP2Set
    global autoCodeP3X, autoCodeP3Y, autoCodeP3Set

    autoCodeProfiles := []
    defaultProfile := AutoCodeGetCurrentResolutionProfile()

    if !FileExist(AUTO_CODE_CONFIG) {
        autoCodeCurrentProfile := defaultProfile
        AutoCodeEnsureProfile(defaultProfile)
        AutoCodeLoadPointsForProfile(defaultProfile)
        return
    }

    try {
        profilesRaw := IniRead(AUTO_CODE_CONFIG, "META", "Profiles", "")
        if profilesRaw != "" {
            for _, profileName in StrSplit(profilesRaw, "|") {
                profileName := AutoCodeNormalizeProfileName(profileName)
                if AutoCodeFindProfileIndex(profileName) = 0
                    autoCodeProfiles.Push(profileName)
            }
        }
        autoCodeCurrentProfile := AutoCodeNormalizeProfileName(IniRead(AUTO_CODE_CONFIG, "META", "CurrentProfile", defaultProfile))
    }
    catch {
        autoCodeCurrentProfile := defaultProfile
    }

    legacyLoaded := false
    if autoCodeProfiles.Length = 0 {
        try {
            p1x := IniRead(AUTO_CODE_CONFIG, "POINTS", "P1X", "")
            if p1x != "" {
                autoCodeP1X := Integer(p1x)
                autoCodeP1Y := Integer(IniRead(AUTO_CODE_CONFIG, "POINTS", "P1Y", "0"))
                autoCodeP1Color := Integer(IniRead(AUTO_CODE_CONFIG, "POINTS", "P1COLOR", "0"))
                autoCodeP1Set := IniRead(AUTO_CODE_CONFIG, "POINTS", "P1SET", "0") = "1"
                autoCodeP2X := Integer(IniRead(AUTO_CODE_CONFIG, "POINTS", "P2X", "0"))
                autoCodeP2Y := Integer(IniRead(AUTO_CODE_CONFIG, "POINTS", "P2Y", "0"))
                autoCodeP2Set := IniRead(AUTO_CODE_CONFIG, "POINTS", "P2SET", "0") = "1"
                autoCodeP3X := Integer(IniRead(AUTO_CODE_CONFIG, "POINTS", "P3X", "0"))
                autoCodeP3Y := Integer(IniRead(AUTO_CODE_CONFIG, "POINTS", "P3Y", "0"))
                autoCodeP3Set := IniRead(AUTO_CODE_CONFIG, "POINTS", "P3SET", "0") = "1"
                autoCodeCurrentProfile := defaultProfile
                AutoCodeEnsureProfile(defaultProfile)
                legacyLoaded := true
            }
        }
    }

    if !legacyLoaded {
        AutoCodeEnsureProfile(defaultProfile)
        AutoCodeEnsureProfile(autoCodeCurrentProfile)
        AutoCodeLoadPointsForProfile(autoCodeCurrentProfile)
    }

    ; Cooldown waits are loaded later by ApplyLoadedWaitSettings(), once the
    ; GUI edit controls actually exist (LoadSettings runs before the GUI is built).
}

; Reads the saved cooldown waits and pushes them into the GUI edit controls.
; Must be called after the main GUI has been created.
ApplyLoadedWaitSettings() {
    global AUTO_CODE_CONFIG, toxicPowderWbwWaitEdit

    if IsObject(toxicPowderWbwWaitEdit) {
        try toxicPowderWbwWait := Integer(IniRead(AUTO_CODE_CONFIG, "Settings", "toxicPowderWbwWaitEdit", "10000"))
        catch
            toxicPowderWbwWait := 10000
        toxicPowderWbwWaitEdit.Value := Max(0, toxicPowderWbwWait)
    }
}

; Persists the cooldown wait inputs immediately when the user edits them.
SaveWaitSettings(*) {
    global AUTO_CODE_CONFIG, toxicPowderWbwWaitEdit

    if IsObject(toxicPowderWbwWaitEdit) {
        try toxicPowderWbwWait := Integer(toxicPowderWbwWaitEdit.Value)
        catch
            return
        IniWrite(Max(0, toxicPowderWbwWait), AUTO_CODE_CONFIG, "Settings", "toxicPowderWbwWaitEdit")
    }
}

; =============================================================================
; Farm Beef Tendon — tunable settings (movement holds + cooldown wait)
; =============================================================================

; Finds the field descriptor for key (or "" when unknown).
BeefTendonField(key) {
    global BEEF_TENDON_FIELDS
    for _, f in BEEF_TENDON_FIELDS {
        if f.key = key
            return f
    }
    return ""
}

; Pushes every field's default into the live settings map.
BeefTendonResetDefaults() {
    global BEEF_TENDON_FIELDS, beefTendonCfg
    for _, f in BEEF_TENDON_FIELDS
        beefTendonCfg[f.key] := f.def
}

; Reads WWM_Settings.ini over the defaults. Missing/invalid values keep the
; default so a fresh install behaves exactly like the hard-coded macro did.
LoadBeefTendonSettings() {
    global AUTO_CODE_CONFIG, BEEF_TENDON_SECTION, BEEF_TENDON_FIELDS, beefTendonCfg
    BeefTendonResetDefaults()
    if !FileExist(AUTO_CODE_CONFIG)
        return
    for _, f in BEEF_TENDON_FIELDS {
        saved := IniRead(AUTO_CODE_CONFIG, BEEF_TENDON_SECTION, f.key, "")
        if saved = ""
            continue
        try value := Integer(saved)
        catch
            continue
        beefTendonCfg[f.key] := Max(0, value)
    }
}

; Writes every field's current value to WWM_Settings.ini.
SaveBeefTendonSettings() {
    global AUTO_CODE_CONFIG, BEEF_TENDON_SECTION, BEEF_TENDON_FIELDS, beefTendonCfg
    for _, f in BEEF_TENDON_FIELDS
        IniWrite(beefTendonCfg[f.key], AUTO_CODE_CONFIG, BEEF_TENDON_SECTION, f.key)
}

; Live value for key, falling back to the field default if unknown.
BeefTendonValue(key) {
    global beefTendonCfg
    if beefTendonCfg.Has(key)
        return beefTendonCfg[key]
    f := BeefTendonField(key)
    return (f = "") ? 0 : f.def
}

; Snapshot of all values, handed to RunBeefTendon() each loop so mid-run
; edits in the Config window take effect on the next cycle.
BeefTendonValues() {
    global BEEF_TENDON_FIELDS, beefTendonCfg
    values := Map()
    for _, f in BEEF_TENDON_FIELDS
        values[f.key] := BeefTendonValue(f.key)
    return values
}

BeefTendonShowConfig() {
    global beefTendonConfigGui
    if !IsObject(beefTendonConfigGui)
        BeefTendonCreateConfigGui()
    BeefTendonRefreshConfigEdits()
    beefTendonConfigGui.Show("w560")
}

BeefTendonCreateConfigGui() {
    global APP_TITLE, beefTendonConfigGui, beefTendonConfigEdits, BEEF_TENDON_FIELDS
    global beefTendonConfigActiveText

    beefTendonConfigGui := Gui("-Resize", APP_TITLE " — Farm Beef Tendon")
    beefTendonConfigEdits := Map()

    ; --- Status row (same style as the main window) ---
    beefTendonConfigGui.SetFont("s9 Norm", "Segoe UI")
    beefTendonConfigGui.Add("Text", "x12 y15 w98", "Active Macro:")
    beefTendonConfigGui.SetFont("s10 Bold", "Segoe UI")
    beefTendonConfigActiveText := beefTendonConfigGui.Add("Text", "x113 y14 w435", "None")

    ; --- Divider ---
    beefTendonConfigGui.Add("Text", "x8 y34 w544 h1 +0x10")

    ; --- Column headers (2 columns of movement holds) ---
    beefTendonConfigGui.SetFont("s8 Bold", "Segoe UI")
    beefTendonConfigGui.Add("Text", "x12 y44 w264", "WALK TO DROPS")
    beefTendonConfigGui.Add("Text", "x292 y44 w264", "REPOSITION FOR NEXT LOOP")

    colX := [12, 292]
    colY := [64, 64]
    timingY := 0
    for _, f in BEEF_TENDON_FIELDS {
        if f.section = "timing" {
            ; Full-width TIMING block, placed below both movement columns.
            dividerY := Max(colY[1], colY[2]) + 4
            beefTendonConfigGui.Add("Text", "x8 y" dividerY " w544 h1 +0x10")
            timingY := dividerY + 12
            beefTendonConfigGui.SetFont("s8 Bold", "Segoe UI")
            beefTendonConfigGui.Add("Text", "x12 y" timingY " w524", "COOLDOWN")
            beefTendonConfigGui.SetFont("s8 Norm", "Segoe UI")
            timingY += 22
            beefTendonConfigGui.Add("Text", "x12 y" (timingY + 3) " w90 h21", f.label)
            edit := beefTendonConfigGui.Add("Edit", "x106 y" timingY " w70 h21", String(BeefTendonValue(f.key)))
            edit.OnEvent("Change", BeefTendonOnConfigEdited)
            beefTendonConfigEdits[f.key] := edit
            beefTendonConfigGui.Add("Text", "x180 y" (timingY + 3) " w30 h21", "ms")
            timingY += 26
            continue
        }

        c := (f.section = "walk") ? 1 : 2
        x := colX[c]
        y := colY[c]
        beefTendonConfigGui.Add("Text", "x" x " y" (y + 3) " w90 h21", f.label)
        edit := beefTendonConfigGui.Add("Edit", "x" (x + 94) " y" y " w70 h21", String(BeefTendonValue(f.key)))
        edit.OnEvent("Change", BeefTendonOnConfigEdited)
        beefTendonConfigEdits[f.key] := edit
        beefTendonConfigGui.Add("Text", "x" (x + 168) " y" (y + 3) " w30 h21", "ms")
        colY[c] := y + 26
    }

    ; --- Divider ---
    rowY := timingY + 6
    beefTendonConfigGui.Add("Text", "x8 y" rowY " w544 h1 +0x10")
    rowY += 10

    ; --- Footer: RESET + hint ---
    btnReset := beefTendonConfigGui.Add("Button", "x12 y" rowY " w120 h26", "RESET DEFAULTS")
    btnReset.OnEvent("Click", (*) => BeefTendonResetFromConfig())
    beefTendonConfigGui.SetFont("s8 Norm", "Segoe UI")
    beefTendonConfigGui.Add("Text", "x144 y" (rowY + 6) " w400", "Edits are saved immediately. RESET restores the built-in timings.")
    rowY += 34
    beefTendonConfigGui.SetFont("s8 Norm", "Segoe UI")
    beefTendonConfigGui.Add("Text", "x12 y" rowY " w540", "Increase a value if the character falls short; decrease it if it overshoots.")

    beefTendonConfigGui.OnEvent("Close", (*) => beefTendonConfigGui.Hide())
}

; Applies the value typed in one Config edit to the live settings map + INI.
BeefTendonOnConfigEdited(ctrl, *) {
    global BEEF_TENDON_FIELDS, beefTendonConfigEdits, beefTendonCfg
    for _, f in BEEF_TENDON_FIELDS {
        if beefTendonConfigEdits.Has(f.key) && beefTendonConfigEdits[f.key] = ctrl {
            try value := Integer(ctrl.Value)
            catch
                return
            beefTendonCfg[f.key] := Max(0, value)
            SaveBeefTendonSettings()
            return
        }
    }
}

; Pushes the live values into the Config edits (used when the window opens).
BeefTendonRefreshConfigEdits() {
    global BEEF_TENDON_FIELDS, beefTendonConfigEdits
    if IsObject(beefTendonConfigEdits) {
        for _, f in BEEF_TENDON_FIELDS {
            if beefTendonConfigEdits.Has(f.key)
                beefTendonConfigEdits[f.key].Value := String(BeefTendonValue(f.key))
        }
    }
}

; RESET button: every Farm Beef Tendon field goes back to its built-in default.
BeefTendonResetFromConfig() {
    BeefTendonResetDefaults()
    SaveBeefTendonSettings()
    BeefTendonRefreshConfigEdits()
}

AutoCodeHotkeysEnabled() {
    global autoCodeGuiVisible, activeMacro
    return autoCodeGuiVisible || activeMacro = "Redeem Gift Codes"
}

AutoCodeHandlePointHotkey(number) {
    global autoCodeGui, autoCodeGuiVisible, GAME_TITLE
    if !AutoCodeHotkeysEnabled()
        return

    if WinActive(GAME_TITLE) {
        AutoCodeSetPoint(number)
        return
    }

    if autoCodeGuiVisible && IsObject(autoCodeGui) && WinActive("ahk_id " autoCodeGui.Hwnd) {
        if !FocusGame()
            return
        ToolTip("Move mouse to Point " number "`nand press F" number " again.")
        SetTimer(() => ToolTip(), -2000)
    }
}

#HotIf AutoCodeHotkeysEnabled()

F1:: AutoCodeHandlePointHotkey(1)
F2:: AutoCodeHandlePointHotkey(2)
F3:: AutoCodeHandlePointHotkey(3)
F5:: AutoCodeStart()

#HotIf
