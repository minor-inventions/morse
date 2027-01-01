-- Omarchy loads this while Morse is the chosen dictation app. The recording keys are Omarchy's own.
o.bind("ALT + SHIFT + Escape", "Morse: cancel", "morse cancel")
-- As on the Mac.
o.bind("CTRL + SHIFT + Space", "Morse: search your meetings", "morse find")

-- Changing the theme reloads this config, and Omarchy's hold key then forgets it was pressed, so
-- letting go wouldn't end the take. Right Alt down while this loads means someone is mid-hold.
if hl.is_key_down("Alt_R") then
  local held = true
  o.bind("ALT + Alt_R", "Morse: finish", function()
    if held then hl.exec_cmd("omarchy-dictation stop") end
    held = false
  end, { release = true, transparent = true, ignore_mods = true, non_consuming = true })
end
