-- Spanish. One line per text used in the code (tools/lint.py reports a missing one).
local _, ns = ...
local locale = GetLocale()
if locale ~= "esES" and locale ~= "esMX" then return end
local ES = {}
ES["Template"] = "Plantilla"
ES["Status"] = "Estado"
ES["Your health and critical chance. The game hides exact health, so the bar is drawn by the game."] = "Tu salud y tu probabilidad de crítico. El juego oculta la salud exacta, así que el juego dibuja la barra."
ES["Low health"] = "Salud baja"
ES["Critical chance: %.1f%%"] = "Probabilidad de crítico: %.1f%%"
ES["Critical chance: %.1f%% (from before the fight)"] = "Probabilidad de crítico: %.1f%% (de antes del combate)"
ES["Critical chance: not readable yet"] = "Probabilidad de crítico: aún no se puede leer"
ES["Saved settings could not be updated. They are kept as they were."] = "No se pudieron actualizar los ajustes guardados. Se conservan como estaban."
for text, spanish in pairs(ES) do rawset(ns.L, text, spanish) end
