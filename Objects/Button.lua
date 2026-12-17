-- Photon is a World of Warcraft® user interface addon.
-- Copyright (c) 2026- Linus Olsson
-- Copyright (c) 2017-2023 Britt W. Yazel
-- Copyright (c) 2006-2014 Connor H. Chenoweth
-- This code is licensed under the MIT license (see LICENSE for details)

local _, addonTable = ...
local Photon = addonTable.Photon

---@class PhotonButton : CheckButton @define Button as inheriting from CheckButton
local Button = setmetatable({}, {__index = CreateFrame("CheckButton")}) --this is the metatable for our button object
Photon.Button = Button

local Skin = LibStub("Masque", true)
local L = LibStub("AceLocale-3.0"):GetLocale("Photon")

LibStub("AceEvent-3.0"):Embed(Button)
LibStub("AceTimer-3.0"):Embed(Button)
LibStub("AceHook-3.0"):Embed(Button)

local ButtonEditor = addonTable.overlay.ButtonEditor

--a state's data counts as set once it has a macro or a fixed action, or is forced blank
local function hasMacro(data)
	return data ~= nil and (data.forceBlank or (data.macro_Text ~= nil and data.macro_Text ~= "") or not not data.actionID)
end

--what a forced blank state shows, it keeps its own macro for when it is unticked. read only
local BLANK_DATA = {
	actionID = false,
	macro_Text = "",
	macro_Icon = false,
	macro_Name = "",
	macro_Note = "",
	macro_UseNote = false,
	macro_BlizzMacro = false,
	macro_EquipmentSet = false,
}

--in combat the client hands tainted code "secret" numbers that can't be compared or used in arithmetic
local issecretvalue = issecretvalue or function() return false end

local DEFAULT_VIRTUAL_KEY = "LeftButton"
local NEURON_VIRTUAL_KEY = "Hotkey"

---Constructor: Create a new Photon Button object (this is the base object for all Photon button types)
---@param bar Bar @Bar Object this button will be a child of
---@param buttonID number @Button ID that this button will be assigned
---@param baseObj Button @Base object class for this specific button
---@param barClass string @Class type for the bar the button will be on
---@param objType string @Type of object this button will be
---@param template string @The template name that this frame will derive from
---@return PhotonButton @ A newly created Button object
function Button.new(bar, buttonID, baseObj, barClass, objType, template)
	local newButton
	local newButtonName = bar:GetName().."_"..objType..buttonID

	if _G[newButtonName] then --try to reuse a current frame if it exists instead of making a new one
		newButton = _G[newButtonName]
	else
		newButton = CreateFrame("CheckButton", newButtonName, bar, template) --create the new button frame using the desired parameters
		setmetatable(newButton, {__index = baseObj})
	end

	--crosslink the bar and button for easy referencing
	bar.buttons[buttonID] = newButton
	newButton.bar = bar

	newButton.class = barClass
	newButton.id = buttonID
	newButton.objType = objType

	if not bar.data.buttons[buttonID] then --if the database for a bar doesn't exist (because it's a new bar) make a new table
		bar.data.buttons[buttonID] = {}
	end
	newButton.DB = bar.data.buttons[buttonID] --set our button database table as the DB for our object

	--this is a hack to add some unique information to an object so it doesn't get wiped from the database
	if newButton.DB.config then
		newButton.DB.config.date = date("%m/%d/%y %H:%M:%S")
	end

	return newButton
end

-------------------------------------------------
-----Base Methods that all buttons have----------
---These will often be overwritten per bar type--
------------------------------------------------

function Button.ChangeSelectedButton(newButton)
	if newButton == Photon.currentButton then
		return
	elseif newButton and Photon.currentButton then
		if Photon.currentButton.bar ~= newButton.bar then
			local bar = Photon.currentButton.bar

			if bar.handler:GetAttribute("assertstate") then
				bar.handler:SetAttribute("state-"..bar.handler:GetAttribute("assertstate"), bar.handler:GetAttribute("activestate") or "homestate")
			end

			newButton.bar.handler:SetAttribute("fauxstate", bar.handler:GetAttribute("activestate"))
		end

		ButtonEditor.deactivate(Photon.currentButton.editFrame)
		ButtonEditor.activate(newButton.editFrame)
		Photon.currentButton = newButton
		Photon.currentBar = newButton.bar
	elseif newButton and not Photon.currentButton then
		ButtonEditor.activate(newButton.editFrame)
		Photon.currentButton = newButton
		Photon.currentBar = newButton.bar
	else -- not newButton and Photon.currentButton
		ButtonEditor.deactivate(Photon.currentButton.editFrame)
		Photon.currentButton = nil
	end
end

function Button:CancelCooldownTimer(stopAnimation)
	--menu buttons and the like have no cooldown to clean up
	if not self.Cooldown then
		self:UpdateVisibility()
		return
	end

	--cleanup so on state changes the cooldowns don't persist
	if self:TimeLeft(self.Cooldown.cooldownTimer) ~= 0 then
		self:CancelTimer(self.Cooldown.cooldownTimer)
	end

	if self:TimeLeft(self.Cooldown.cooldownUpdateTimer) ~= 0 then
		self:CancelTimer(self.Cooldown.cooldownUpdateTimer)
	end

	self.Countdown:SetText("")

	self.Cooldown.showCountdownTimer = false
	self.Cooldown.showCountdownAlpha = false

	--clear previous sweeping cooldown animations
	if stopAnimation then
		CooldownFrame_Clear(self.Cooldown) --clear the cooldown frame
	end

	self:UpdateVisibility()
end

function Button:SetCooldownTimer(start, duration, enable, modrate, showCountdownTimer, color1, color2, showCountdownAlpha, charges, maxCharges)
	if not self.isShown then --if the button isn't shown, don't do set any cooldowns
		--if there's currently a timer, cancel it
		self:CancelCooldownTimer(true)
		return
	end

	--the cooldown APIs return 'enable' as a boolean on newer clients and as a number (0/1) on older ones, so accept both forms
	local isEnabled
	if type(enable) == "number" then
		isEnabled = enable > 0
	else
		isEnabled = enable == true
	end

	--secret values can't be inspected or passed to SetCooldown from tainted code, so skip them here (spells and actions use duration objects instead)
	if issecretvalue(start) or issecretvalue(duration) then
		self:CancelCooldownTimer(false)
		return
	end

	if start and start > 0 and duration > 0 and isEnabled then

		if duration > 2 then --sets non GCD cooldowns
			if charges and charges > 0 and maxCharges > 1 then
				self.Cooldown:SetDrawSwipe(false);
				CooldownFrame_Set(self.Cooldown, start, duration, enable, true, modrate) --set clock style cooldown animation. Show Draw Edge.
			else
				self.Cooldown:SetDrawSwipe(true);
				CooldownFrame_Set(self.Cooldown, start, duration, enable, true, modrate) --set clock style cooldown animation for ability cooldown. Show Draw Edge.
			end
		else --sets GCD cooldowns
			self.Cooldown:SetDrawSwipe(true);
			CooldownFrame_Set(self.Cooldown, start, duration, enable, false, modrate) --don't show the Draw Edge for the GCD
		end

		--this is only for abilities that have CD's >4 sec. Any less than that and we don't want to track the CD with text or alpha, just with the standard animation
		if duration >= Photon.TIMERLIMIT then --if spells have a cooldown less than 4sec then don't show a full cooldown

			if showCountdownTimer or showCountdownAlpha then --only set a timer if we explicitely want to (this saves CPU for a lot of people)

				--set a local variable to the boolean state of either Timer or the Alpha
				self.Cooldown.showCountdownTimer = showCountdownTimer
				self.Cooldown.showCountdownAlpha = showCountdownAlpha


				self.Cooldown.charges = charges or 0 --used to know if we should set alpha on the button (if cdAlpha is enabled) immediately, or if we need to wait for charges to run out

				--clear old timer before starting a new one
				if self:TimeLeft(self.Cooldown.cooldownTimer) ~= 0 then
					self:CancelTimer(self.Cooldown.cooldownTimer)
				end

				--Get the remaining time left so when we re-call the timer when switching back to a state it has the correct time left instead of the full time
				local timeleft = duration-(GetTime()-start)

				--safety check in case some timeleft value comes back ridiculously long. This happened once after a weird game glitch, it came back as like 42000000. We should cap it at 1 day max (even that's overkill)
				if timeleft > 86400 then
					timeleft = 86400
				end

				--set timer that is both our cooldown counter, but also the cancels the repeating updating timer at the end
				self.Cooldown.cooldownTimer = self:ScheduleTimer(function() self:CancelTimer(self.Cooldown.cooldownUpdateTimer) end, timeleft + 1) --add 1 to the length of the timer to keep it going for 1 second once the spell cd is over (to fully finish the animations/alpha transition)

				--clear old timer before starting a new one
				if self:TimeLeft(self.Cooldown.cooldownUpdateTimer) ~= 0 then
					self:CancelTimer(self.Cooldown.cooldownUpdateTimer)
				end

				--schedule a repeating timer that is physically keeping track of the countdown and switching the alpha and count text
				self.Cooldown.cooldownUpdateTimer = self:ScheduleRepeatingTimer("CooldownCounterUpdate", 0.20)
				self.Cooldown.normalcolor = color1
				self.Cooldown.expirecolor = color2
			else
				self.Cooldown.showCountdownTimer = false
				self.Cooldown.showCountdownAlpha = false
			end

		else
			self:CancelCooldownTimer(false)
		end
	else
		self:CancelCooldownTimer(true)
	end
end

---this function is called by a repeating timer set in SetCooldownTimer every 0.2sec, which is autoGmatically is set to terminate 1sec after the cooldown timer ends
---this function's job is to overlay the countdown text on a button and set the button's cooldown alpha
function Button:CooldownCounterUpdate()
	local coolDown, formatted, size

	local normalcolor = self.Cooldown.normalcolor
	local expirecolor = self.Cooldown.expirecolor

	coolDown = self:TimeLeft(self.Cooldown.cooldownTimer) - 1 --subtract 1 from the timer because we added 1 in SetCooldownTimer to keep the timer runing for 1 extra second after the spell

	if self.Cooldown.showCountdownTimer then --check if flag is set, otherwise skip

		if coolDown < 1 then
			if coolDown <= 0 then
				self.Countdown:SetText("")
				self.Cooldown.expirecolor = nil
				self.Cooldown.cdsize = nil

			elseif coolDown > 0 then
				if self.Cooldown.alphafade then
					self.Cooldown:SetAlpha(coolDown)
				end
			end
		else
			if coolDown >= 86400 then --append a "d" if the timer is longer than 1 day
				formatted = string.format( "%.0f", coolDown/86400)
				formatted = formatted.."d"
				size = self:GetWidth()*0.3
				self.Countdown:SetTextColor(normalcolor[1], normalcolor[2], normalcolor[3])

			elseif coolDown >= 3600 then --append a "h" if the timer is longer than 1 hour
				formatted = string.format( "%.0f",coolDown/3600)
				formatted = formatted.."h"
				size = self:GetWidth()*0.3
				self.Countdown:SetTextColor(normalcolor[1], normalcolor[2], normalcolor[3])

			elseif coolDown >= 60 then --append a "m" if the timer is longer than 1 min
				formatted = string.format( "%.0f",coolDown/60)
				formatted = formatted.."m"
				size = self:GetWidth()*0.3
				self.Countdown:SetTextColor(normalcolor[1], normalcolor[2], normalcolor[3])

			elseif coolDown >=6 then --this is the 'normal' countdown text state
				formatted = string.format( "%.0f",coolDown)
				size = self:GetWidth()*0.45
				self.Countdown:SetTextColor(normalcolor[1], normalcolor[2], normalcolor[3])

			elseif coolDown < 6 then --this is the countdown text state but with the text larger and set to the expire color (usually red)
				formatted = string.format( "%.0f",coolDown)
				size = self:GetWidth()*0.6
				if expirecolor then
					self.Countdown:SetTextColor(expirecolor[1], expirecolor[2], expirecolor[3])
					expirecolor = nil
				end

			end

			if not self.Cooldown.cdsize or self.Cooldown.cdsize ~= size then
				self.Countdown:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
				self.Cooldown.cdsize = size
			end

			self.Countdown:SetText(formatted)

		end
	end

	if self.Cooldown.showCountdownAlpha and self.Cooldown.charges == 0 then --check if flag is set and if charges are nil or zero, otherwise skip
		if self.Cooldown.showCountdownAlpha and self.Cooldown.charges == 0 then --check if flag is set and if charges are nil or zero, otherwise skip

			if coolDown > 0 then
				self:SetAlpha(0.2)
			else
				self:SetAlpha(1)
			end
		else
			self:SetAlpha(1)
		end
	end
end

function Button:LoadDataFromDatabase(curSpec, curState)
	self.config = self.DB.config
	self.keys = self.DB.keys

	if self.class ~= "ActionBar" then
		self.data = self.DB.data
	else
		self:MigrateDefaultData()
		self:CopyDefaultToSpec(curSpec)

		--without multiSpec every spec shares the default tree
		self.statedata = self.bar:GetMultiSpec() and self.DB[curSpec] or self.DB.default --all of the states for a given spec
		--the button's own state wins, it can differ from the bar's (out of form uses the home state)
		self.activeState = self:GetAttribute("activestate") or curState or "homestate"
		self.data = self.statedata[self.activeState] --loads a single state of a single spec into self.data

		--clear attributes left over from a previously loaded spec
		for state in pairs(self.macroStates or {}) do
			self:SetAttribute(state.."-macro_Text", nil)
			self:SetAttribute(state.."-spell", nil)
			self:SetAttribute(state.."-actionID", nil)
			self:SetAttribute(state.."-own", nil)
			self:SetAttribute(state.."-blank", nil)
		end

		self.macroStates = {}
		for _, states in ipairs({self.DB.default, self.statedata}) do
			for state in pairs(states) do
				self.macroStates[state] = true
			end
		end

		for state in pairs(Photon.STATE_FALLBACK) do
			self.macroStates[state] = true
		end

		for state in pairs(self.macroStates) do
			local data = self:GetResolvedData(state)
			--a blank state's "" still counts as set in the fallbacks, see ActionButton _childupdate
			self:SetAttribute(state.."-macro_Text", data.forceBlank and "" or data.macro_Text)
			--a plain /cast is cast by its spell's ID, see ActionButton.PlainCastSpellID
			self:SetAttribute(state.."-spell", not data.forceBlank and self.PlainCastSpellID(data.macro_Text) or nil)
			self:SetAttribute(state.."-actionID", not data.forceBlank and data.actionID or nil)
			self:SetAttribute(state.."-own", hasMacro(rawget(self.statedata, state)) or nil)
			self:SetAttribute(state.."-blank", data.forceBlank or nil)
		end

		self:SetAttribute("fallbackOrder", Photon.db.profile.fallbackOrder)

		--for states with no data anywhere
		local fallback = self:GetResolvedData("homestate")
		self:SetAttribute("fallback-macro_Text", hasMacro(fallback) and not fallback.forceBlank and fallback.macro_Text or nil)
		self:SetAttribute("fallback-spell", hasMacro(fallback) and not fallback.forceBlank and self.PlainCastSpellID(fallback.macro_Text) or nil)
	end
end

---buttons on bars without multiSpec used to keep their data in spec 1,
---which is now the default tree. move it there once
function Button:MigrateDefaultData()
	if self.DB.defaultMigrated then
		return
	end

	if not self.bar:GetMultiSpec() then
		for state, data in pairs(self.DB[1]) do
			local target = self.DB.default[state]
			for k, v in pairs(data) do
				target[k] = v
			end
		end
		wipe(self.DB[1])
	end

	self.DB.defaultMigrated = true
end

---with multiSpec a spec gets a copy of the default tree once. both are kept for when multiSpec is
---toggled. Forever and TBC keep the default tree as spec 1
---@param curSpec number|string
function Button:CopyDefaultToSpec(curSpec)
	if Photon.hasTalentGroups or not self.bar:GetMultiSpec() or type(curSpec) ~= "number" then
		return
	end

	local copied = self.DB.copiedToSpec or {}
	if copied[curSpec] then
		return
	end

	--the button editor's added modifiers, by row on the bar
	local key = tostring(curSpec)
	for _, rowModifiers in pairs(self.bar.data.modifiers or {}) do
		if rowModifiers.default then
			rowModifiers[key] = rowModifiers[key] or {}
			for modifier in pairs(rowModifiers.default) do
				rowModifiers[key][modifier] = true
			end
		end
	end

	for state, data in pairs(self.DB.default) do
		if hasMacro(data) and not hasMacro(rawget(self.DB[curSpec], state)) then
			local target = self.DB[curSpec][state]
			for k, v in pairs(data) do
				target[k] = v
			end
		end
	end

	copied[curSpec] = true
	self.DB.copiedToSpec = copied
end

---a spec with its copy of the default tree doesn't fall back on it
---@param statedata table @a spec's states
function Button:HasOwnTree(statedata)
	for spec, copied in pairs(self.DB.copiedToSpec or {}) do
		if copied and rawget(self.DB, spec) == statedata then
			return true
		end
	end
	return false
end

---the data a state shows: its own, the spec's homestate, the default tree's same state, then its homestate.
---stance1_alt1 tries alt1, then stance1 (the other way round with fallbackOrder "stance")
---@param state string
---@param statedata? table @a spec's states, the loaded spec when left out
---@return GenericSpecData
function Button:GetResolvedData(state, statedata)
	statedata = statedata or self.statedata

	local own = rawget(statedata, state)
	if hasMacro(own) then
		return own
	end

	--page 2-6 falls back the same way within the page, then on its default, then page 1's
	local page, onPage = state:match("^(paged%d+)_(.+)$")
	if page then
		local form, secondary = onPage:match("^(%a+%d+)_(.+)$")
		if form then
			local first, second = page.."_"..secondary, page.."_"..form
			if Photon.db.profile.fallbackOrder == "stance" then
				first, second = second, first
			end
			local plain = rawget(statedata, first)
			if hasMacro(plain) then
				return plain
			end
			return self:GetResolvedData(second, statedata)
		end
		if onPage ~= "homestate" then
			return self:GetResolvedData(page.."_homestate", statedata)
		end
		return self:GetResolvedData("homestate", statedata)
	end

	local form, secondary = state:match("^(%a+%d+)_(.+)$")
	if form then
		--the profile's fallbackOrder picks whether alt1 or stance1 comes first
		local first, second = secondary, form
		if Photon.db.profile.fallbackOrder == "stance" then
			first, second = form, secondary
		end
		local plain = rawget(statedata, first)
		if hasMacro(plain) then
			return plain
		end
		return self:GetResolvedData(second, statedata)
	end

	--vanish falls back on stealth
	local fallbackState = Photon.STATE_FALLBACK[state]
	if fallbackState then
		if not self:HasOwnTree(statedata) then
			local default = rawget(self.DB.default, state)
			if hasMacro(default) then
				return default
			end
		end
		return self:GetResolvedData(fallbackState, statedata)
	end

	local specHome = rawget(statedata, "homestate")
	if hasMacro(specHome) then
		return specHome
	end

	if not self:HasOwnTree(statedata) then
		local default = rawget(self.DB.default, state)
		if hasMacro(default) then
			return default
		end

		local defaultHome = rawget(self.DB.default, "homestate")
		if hasMacro(defaultHome) then
			return defaultHome
		end
	end

	return own or statedata[state]
end

---the data the button currently shows, which may come from the default tree
---@return GenericSpecData
function Button:GetActiveData()
	--after a profile change the old profile's tables lose their defaults, so until the reload, buttons show nothing.
	--events and timers still come in, like UPDATE_MACROS when another addon edits a macro
	if Photon.pendingReload then
		return BLANK_DATA
	end
	if self.statedata and self.activeState then
		local data = self:GetResolvedData(self.activeState)
		return data.forceBlank and BLANK_DATA or data
	end
	return self.data
end

function Button:SetDefaults(defaults)
	if not defaults then
		return
	end

	if defaults.config then
		for k, v in pairs(defaults.config) do
			self.DB.config[k] = v
		end
	end

	if defaults.keys then
		for k, v in pairs(defaults.keys) do
			self.DB.keys[k] = v
		end
	end
end

function Button:SetSkinned(flyout)
	if Skin then
		local btnData = {
			Normal = self.Normal,
			Icon = self.Icon,
			HotKey = self.Hotkey,
			Count = self.Count,
			Name = self.Name,
			Border = self.Border,
			Cooldown = self.Cooldown,
			--Masque 12.1.7 skins dropped AutoCastable but still skin it, and error on it. false keeps Masque from looking it up
			AutoCastable = false,
			Checked = self.Checked,
			Pushed = self.Pushed,
			Disabled = self:GetDisabledTexture(),
			Highlight = self.Highlight,
		}
		--the flyout popup is shared by every bar
		if flyout then
			Skin:Group("Photon", "Flyout"):AddButton(self, btnData, "Action")
		else
			Skin:Group("Photon", self.bar.data.name):AddButton(self, btnData, "Action")
		end
	end
end

function Button:HasAction()
	if self.actionID then
		if self.actionID == 0 then
			return true
		elseif HasAction(self.actionID) then
			return true
		elseif self.class == "PetBar" and GetPetActionInfo(self.actionID) then
			return true
		end
	elseif self.spell or self.item or self.flyoutID then
		return true
	else
		return false
	end
end


-----------------------------------------------------------------------------------------
------------------------------------- Update Functions ----------------------------------
-----------------------------------------------------------------------------------------

--- Whether the button has a macro on the modifier's page, an empty page leaves the modified key to Blizzard or the plain key
--- @param modifier string @"alt", "ctrl" or "shift"
--- @return boolean
function Button:HasModifierPage(modifier)
	--buttons other than action buttons have no pages of their own
	if not self.statedata then
		return true
	end
	local state = modifier.."1"
	local trees = {self.statedata}
	if not self:HasOwnTree(self.statedata) then
		table.insert(trees, self.DB.default)
	end
	for _, states in ipairs(trees) do
		for name, data in pairs(states) do
			if (name == state or name:find("_"..state.."$")) and hasMacro(data) then
				return true
			end
		end
	end
	return false
end

--- Returns the key with each modifier the bar has in use and the button has a page for
--- @param key string @The key bound to the button
--- @param button Button
--- @return {key:string, modifier:string}[]
function Button.modifiedKeys(key, button)
	local held = {}
	local base = key
	for _, modifier in ipairs({"ALT", "CTRL", "SHIFT"}) do
		base = base:gsub("^(.-)"..modifier.."%-", function(before) held[modifier] = true return before end)
	end

	local modifiedKeys = {}
	for _, modifier in ipairs({"ALT", "CTRL", "SHIFT"}) do
		if button.bar.data[modifier:lower()] and not held[modifier] and button:HasModifierPage(modifier:lower()) then
			local modified = ""
			for _, name in ipairs({"ALT", "CTRL", "SHIFT"}) do
				if held[name] or name == modifier then
					modified = modified..name.."-"
				end
			end
			table.insert(modifiedKeys, {key = modified..base, modifier = modifier:lower()})
		end
	end
	return modifiedKeys
end

--- Whether another Photon button has the key bound itself, which then keeps it over a modified key
--- @param button Button
--- @param key string
--- @return boolean
function Button.boundToOther(button, key)
	for _, bar in pairs(Photon.bars) do
		for _, other in pairs(bar.buttons) do
			if other ~= button and other.keys and other.keys.hotKeys:find(":"..key..":", 1, true) then
				return true
			end
		end
	end
	return false
end

--- Applies binding to button
function Button:ApplyBindings()
	local virtualKey

	---checks if the button is a Photon action or a special Blizzard action (such as a zone ability)
	---this is necessary because Blizzard buttons usually won't work and can give very weird results
	---if clicked with a virtual key other than the default "LeftButton"
	if self.class == "ActionBar" then
		virtualKey = NEURON_VIRTUAL_KEY
	else
		virtualKey = DEFAULT_VIRTUAL_KEY
	end

	local hotKeys = self.keys.hotKeys
	self.keys.hotKeys:gsub("[^:]+", function(key)
		for _, modified in ipairs(Button.modifiedKeys(key, self)) do
			if not hotKeys:find(":"..modified.key..":", 1, true) and not Button.boundToOther(self, modified.key) then
				hotKeys = hotKeys..modified.key..":"
			end
		end
	end)

	if not InCombatLockdown() then
		ClearOverrideBindings(self)
	end

	if self:IsVisible() or self:GetParent():GetAttribute("concealed") then
		hotKeys:gsub("[^:]+", function(key) SetOverrideBindingClick(self, self.keys.hotKeyPri, key, self:GetName(), virtualKey) end)
	end

	if not InCombatLockdown() then
		self:SetAttribute("hotkeypri", self.keys.hotKeyPri)
		self:SetAttribute("hotkeys", hotKeys)
	end

	--menu buttons and the like have no bind text to show
	if not self.Hotkey then
		return
	end

	self.Hotkey:SetText(Button.hotKeyText(self.keys.hotKeys:match("^:([^:]+)") or ""))

	self:UpdateHotkeyShown()
end

function Button:UpdateHotkeyShown()
	if self.Hotkey then
		self.Hotkey:SetShown(Photon.buttonEditMode or self:GetVisuals():GetShowBindText())
	end
end

	-- spell in action, extra, pet, zone,
	-- actionID in action, extra, pet,
	-- spellID in action, extra, zone
	-- macroequipmentset used in action
	-- item in action
	-- macro_BlizzMacro in action
function Button:UpdateAll()
	self:UpdateData()
	self:UpdateIcon()
	self:UpdateStatus()
	self:UpdateCooldown()
	self:UpdateUsable()

	--the tooltip is drawn on mouseover, so one that is up still shows what the button had before it changed
	if GameTooltip:IsOwned(self) then
		self:UpdateTooltip()
	end
end

function Button:UpdateData()
	-- empty --
end

function Button:UpdateIcon()
	-- empty --
end

-------------------------------------------------
-----Visuals: the bar's, or the button's own-----
-------------------------------------------------

--the bar data the Visuals box sets, see Options.lua. a button with its own visuals keeps a copy of them
local VISUAL_KEYS = {
	"bindText", "bindColor", "buttonText", "macroColor", "countText", "countColor",
	"rangeInd", "rangecolor", "manacolor", "cdText", "cdcolor1", "cdcolor2", "cdAlpha",
	"slotColor", "iconTint", "spellGlow", "tooltips", "tooltipsCombat", "showBorderStyle",
}

---what the button's look is read from: its bar, or with its own visuals a stand-in for the bar
---whose data is the button's. the bar's setters work on the stand-in and update only this button
---@return Bar
function Button:GetVisuals()
	local visuals = self.DB.visuals
	if not visuals then
		return self.bar
	end
	if not self.visualsProxy or self.visualsProxy.data ~= visuals then
		--a setting added after the copy was made still follows the bar
		setmetatable(visuals, {__index = self.bar.data})
		self.visualsProxy = setmetatable({
			data = visuals,
			buttons = {self},
			UpdateBarStatus = function() end,
		}, {__index = self.bar})
	end
	return self.visualsProxy
end

function Button:HasVisualOverride()
	return self.DB.visuals ~= nil
end

---on starts from a copy of the bar's visuals, off goes back to following the bar
function Button:SetVisualOverride(on)
	if on and not self.DB.visuals then
		local visuals = {}
		for _, key in ipairs(VISUAL_KEYS) do
			local value = self.bar.data[key]
			visuals[key] = type(value) == "table" and CopyTable(value) or value
		end
		self.DB.visuals = visuals
	elseif not on then
		self.DB.visuals = nil
		self.visualsProxy = nil
	end
	self:RefreshVisuals()
	--the bar config's Clear Button Overrides goes on or off with it
	Photon.PhotonGUI:RefreshBarConfig()
end

---draws the button again after where its visuals come from changed
function Button:RefreshVisuals()
	self:InitializeButtonSettings()
	self:UpdateNormalTexture()
	self:CancelCooldownTimer(true)
	self:UpdateCooldown()
	self:UpdateIcon()
	self:UpdateUsable()
end

---the Normal part of the button's Masque skin, nil without one. Masque 12 keeps it in _MSQ_CFG, older Masque in __MSQ_NormalSkin
function Button:GetMasqueNormalSkin()
	local cfg = self._MSQ_CFG
	if cfg then
		return cfg.Skin_Normal
	end
	return self.__MSQ_NormalSkin
end

function Button:UpdateNormalTexture()
	local masqueSkin = self:GetMasqueNormalSkin()

	local color = self:GetVisuals():GetSlotColor()
	if not masqueSkin then
		if self:HasAction() then
			self:SetNormalTexture("Interface\\Buttons\\UI-Quickslot2")
			self:GetNormalTexture():SetVertexColor(color[1],color[2],color[3],1)
		else
			self:SetNormalTexture("Interface\\Buttons\\UI-Quickslot")
			self:GetNormalTexture():SetVertexColor(color[1],color[2],color[3],0.5)
		end
	end

	--the thicker inner border, over the icon. not with a Masque skin, that draws its own
	if self.SlotInner then
		self.SlotInner:SetShown(self:HasAction() and not masqueSkin)
		self.SlotInner:SetVertexColor(color[1],color[2],color[3],1)
	end

	if self.IconTint then
		local tint = self:GetVisuals():GetIconTint()
		--over any icon on show, one picked for a macro without a spell or item too
		self.IconTint:SetShown(self.Icon:IsShown() and self.Icon:GetTexture() ~= nil)
		self.IconTint:SetColorTexture(tint[1],tint[2],tint[3],1)
		self.IconTint:SetBlendMode("MOD")
	end
end

function Button:UpdateVisibility()
	if self.isShown or Photon.barEditMode or (Photon.buttonEditMode and self.editFrame) or (Photon.bindingMode and self.keybindFrame) then
		self.isShown = true
	else
		self.isShown = false
	end

	if self.isShown then
		self:SetAlpha(1)
	else
		self:SetAlpha(0)
	end
end

--- Returns the text value of a keybind
--- @param key string @The key to look up
--- @return string @The text value for the key
function Button.hotKeyText(key)
	local keytext
	if key:find("Button") then
		keytext = key:gsub("([Bb][Uu][Tt][Tt][Oo][Nn])(%d+)","m%2")
	elseif key:find("NUMPAD") then
		keytext = key:gsub("NUMPAD","n")
		keytext = keytext:gsub("DIVIDE","/")
		keytext = keytext:gsub("MULTIPLY","*")
		keytext = keytext:gsub("MINUS","-")
		keytext = keytext:gsub("PLUS","+")
		keytext = keytext:gsub("DECIMAL",".")
	elseif key:find("MOUSEWHEEL") then
		keytext = key:gsub("MOUSEWHEEL","mw")
		keytext = keytext:gsub("UP","U")
		keytext = keytext:gsub("DOWN","D")
	else
		keytext = key
	end
	keytext = keytext:gsub("ALT%-","a")
	keytext = keytext:gsub("CTRL%-","c")
	keytext = keytext:gsub("SHIFT%-","s")
	keytext = keytext:gsub("INSERT","Ins")
	keytext = keytext:gsub("DELETE","Del")
	keytext = keytext:gsub("HOME","Home")
	keytext = keytext:gsub("END","End")
	keytext = keytext:gsub("PAGEUP","PgUp")
	keytext = keytext:gsub("PAGEDOWN","PgDn")
	keytext = keytext:gsub("BACKSPACE","Bksp")
	keytext = keytext:gsub("SPACE","Spc")
	return keytext
end

-----------------------------------------------------------------------------------------
------------------------------------- Set Count/Charge ----------------------------------
-----------------------------------------------------------------------------------------

function Button:UpdateCount()
	if self.actionID then
		self:UpdateActionCount()
	elseif self.spell then
		self:UpdateSpellCount()
	elseif self.item then
		self:UpdateItemCount()
	else
		self.Count:SetText("")
	end
end


---what the button's spell is right now, like Void Volley for Voidform while in Voidform
function Button:GetCurrentSpell()
	if self.spellID and C_Spell.GetOverrideSpell then
		return C_Spell.GetOverrideSpell(self.spellID)
	end
	return self.spellID or self.spell
end

---Updates the buttons "count", i.e. the spell charges
function Button:UpdateSpellCount()
	--retail hands back a text ready count, which a secret value in combat can still be shown through
	if C_Spell.GetSpellDisplayCount then
		self.Count:SetText(C_Spell.GetSpellDisplayCount(self:GetCurrentSpell()))
		return
	end

	local chargeInfo = C_Spell.GetSpellCharges(self.spell)
	local count = C_Spell.GetSpellCastCount(self.spell)

	--secret values can't be compared, so leave the current text alone until they're readable again
	if issecretvalue(count) or (chargeInfo and issecretvalue(chargeInfo.maxCharges)) then
		return
	end

	if chargeInfo and chargeInfo.maxCharges > 1 then
		self.Count:SetText(chargeInfo.currentCharges)
	elseif count and count > 0 then
		self.Count:SetText(count)
	else
		self.Count:SetText("")
	end
end


---Updates the buttons "count", i.e. the item stack size
function Button:UpdateItemCount()
	--an emptied "/use 0 1" slot shows the item it last held.
	if self.bagSlotEmpty then
		self.Count:SetText("")
		return
	end

	local count = C_Item.GetItemCount(self.item,nil,true)

	if count and count > 1 then
		self.Count:SetText(count)
	else
		self.Count:SetText("")
	end
end


function Button:UpdateActionCount()
	if C_ActionBar and C_ActionBar.GetActionDisplayCount then
		self.Count:SetText(C_ActionBar.GetActionDisplayCount(self.actionID))
		return
	end

	local count = GetActionCount(self.actionID)

	if count and count > 0 then
		self.Count:SetText(count)
	else
		self.Count:SetText("")
	end
end

-----------------------------------------------------------------------------------------
------------------------------------- Set Cooldown --------------------------------------
-----------------------------------------------------------------------------------------

function Button:UpdateCooldown()
	if self.actionID then
		self:UpdateActionCooldown()
	elseif self.spell then
		self:UpdateSpellCooldown()
	elseif self.item then
		self:UpdateItemCooldown()
	else
		--this is super important for removing CD's from empty buttons, like when switching states. You don't want the CD from one state to show on a different state.
		self:CancelCooldownTimer(true)
	end
end

---the countdown and fade settings SetCooldownTimer takes after the times, from the button's visuals
function Button:CooldownLook()
	local visuals = self:GetVisuals()
	return visuals:GetShowCooldownText(), visuals:GetCooldownColor1(), visuals:GetCooldownColor2(), visuals:GetShowCooldownAlpha()
end

function Button:UpdateSpellCooldown()
	if self.spell and self.isShown then
		local spell = self:GetCurrentSpell()
		local cooldownInfo = C_Spell.GetSpellCooldown(spell)
		local chargeInfo = C_Spell.GetSpellCharges(spell)

		if not cooldownInfo or self.IsCancelable(self.spellID) then
			self:CancelCooldownTimer(true)
		elseif issecretvalue(cooldownInfo.startTime) then
			self:SetSecretCooldown(C_Spell.GetSpellCooldownDuration(spell))
		elseif chargeInfo and not issecretvalue(chargeInfo.maxCharges) and chargeInfo.maxCharges > 0 and chargeInfo.currentCharges < chargeInfo.maxCharges then
			local showText, color1, color2, showAlpha = self:CooldownLook()
			self:SetCooldownTimer(chargeInfo.cooldownStartTime, chargeInfo.cooldownDuration, cooldownInfo.isEnabled, chargeInfo.chargeModRate, showText, color1, color2, showAlpha, chargeInfo.currentCharges, chargeInfo.maxCharges) --only evoke charge cooldown (outer border) if charges are present and less than maxCharges (this is the case with the GCD)
		else
			self:SetCooldownTimer(cooldownInfo.startTime, cooldownInfo.duration, cooldownInfo.isEnabled, cooldownInfo.modRate, self:CooldownLook()) --call standard cooldown, handles both abilty cooldowns and GCD
		end
	else
		self:CancelCooldownTimer(true)
	end
end

---in combat cooldown times are secret, so let the cooldown widget read them from a duration object (no countdown text/alpha)
function Button:SetSecretCooldown(durationObject)
	self:CancelCooldownTimer(false)
	if durationObject then
		self.Cooldown:SetDrawSwipe(true)
		self.Cooldown:SetCooldownFromDurationObject(durationObject)
	end
end

function Button:UpdateItemCooldown()
	if self.item and self.isShown then
		local start, duration, enable, modrate
		if Photon.itemCache[self.item:lower()] then
			start, duration, enable, modrate = C_Container.GetItemCooldown(Photon.itemCache[self.item:lower()])
		else
			local itemID = C_Item.GetItemInfoInstant(self.item)
			start, duration, enable, modrate = C_Container.GetItemCooldown(itemID)
		end
		self:SetCooldownTimer(start, duration, enable, modrate, self:CooldownLook())
	else
		self:CancelCooldownTimer(true)
	end
end

function Button:UpdateActionCooldown()
	if self.actionID and self.isShown then
		if HasAction(self.actionID) then
			local start, duration, enable, modrate = GetActionCooldown(self.actionID)
			if issecretvalue(start) then
				self:SetSecretCooldown(C_ActionBar.GetActionCooldownDuration(self.actionID))
				return
			end
			self:SetCooldownTimer(start, duration, enable, modrate, self:CooldownLook())
		end
	else
		self:CancelCooldownTimer(true)
	end
end

-----------------------------------------------------------------------------------------
------------------------------------- Set Usable ----------------------------------------
-----------------------------------------------------------------------------------------

function Button:UpdateUsable()
	if Photon.bindingMode then
		self.Icon:SetVertexColor(0.2, 0.2, 0.2)
	elseif self.actionID then
		self:UpdateUsableAction()
	elseif self.spell then
		self:UpdateUsableSpell()
	elseif self.item then
		self:UpdateUsableItem()
	else
		self.Icon:SetVertexColor(1.0, 1.0, 1.0)
	end
end

function Button:UpdateUsableSpell()
	local spell = self:GetCurrentSpell()
	local isUsable, notEnoughMana = C_Spell.IsSpellUsable(spell)
	local visuals = self:GetVisuals()

	if (self.STEALTH_SPELLS[self.spellID] and IsStealthed()) or self.IsCancelable(self.spellID) then
		isUsable, notEnoughMana = true, false
	end

	if notEnoughMana and visuals:GetManaColor() then
		self.Icon:SetVertexColor(unpack(visuals:GetManaColor(), 1, 3))
	elseif isUsable then
		--C_Spell.IsSpellInRange returns false when out of range and nil when range doesn't apply
		if visuals:GetShowRangeIndicator() and C_Spell.IsSpellInRange(spell, self.unit) == false then
			self.Icon:SetVertexColor(unpack(visuals:GetRangeColor(), 1, 3))
		elseif visuals:GetShowRangeIndicator() and Photon.spellCache[self.spell:lower()] and C_Spell.IsSpellInRange(Photon.spellCache[self.spell:lower()].spellID, self.unit) == false then
			self.Icon:SetVertexColor(unpack(visuals:GetRangeColor(), 1, 3))
		else
			self.Icon:SetVertexColor(1.0, 1.0, 1.0)
		end
	else
		self.Icon:SetVertexColor(0.4, 0.4, 0.4)
	end
end

function Button:UpdateUsableItem()
	--an emptied "/use 0 1" slot has nothing to use, see UpdateItemCount
	if self.bagSlotEmpty then
		self.Icon:SetVertexColor(0.4, 0.4, 0.4)
		return
	end

	local isUsable, notEnoughMana = C_Item.IsUsableItem(self.item)

	--for some reason toys don't show as usable items, so this is a workaround for that
	if not isUsable then
		local itemID = C_Item.GetItemInfoInstant(self.item)
		if itemID and PlayerHasToy and PlayerHasToy(itemID) then
			isUsable = true
		end
	end

	local visuals = self:GetVisuals()
	if notEnoughMana and visuals:GetManaColor() then
		self.Icon:SetVertexColor(unpack(visuals:GetManaColor(), 1, 3))
	elseif isUsable then
		--C_Item.IsItemInRange is protected in combat, so skip the range check there
		local checkRange = visuals:GetShowRangeIndicator() and not InCombatLockdown()
		if checkRange and C_Item.IsItemInRange(self.item, self.unit) == false then
			self.Icon:SetVertexColor(unpack(visuals:GetRangeColor(), 1, 3))
		elseif checkRange and Photon.itemCache[self.item:lower()] and C_Item.IsItemInRange(Photon.itemCache[self.item:lower()], self.unit) == false then
			self.Icon:SetVertexColor(unpack(visuals:GetRangeColor(), 1, 3))
		else
			self.Icon:SetVertexColor(1.0, 1.0, 1.0)
		end
	else
		self.Icon:SetVertexColor(0.4, 0.4, 0.4)
	end
end

function Button:UpdateUsableAction()
	if self.actionID == 0 then
		self.Icon:SetVertexColor(1.0, 1.0, 1.0)
		return
	end

	local isUsable, notEnoughMana = IsUsableAction(self.actionID)
	local visuals = self:GetVisuals()

	if notEnoughMana and visuals:GetManaColor() then
		self.Icon:SetVertexColor(unpack(visuals:GetManaColor(), 1, 3))
	elseif isUsable then
		if visuals:GetShowRangeIndicator() and C_ActionBar and C_ActionBar.IsActionInRange and C_ActionBar.IsActionInRange(self.actionID, self.unit) == false then -- [retail port 2026-10-12] was IsActionInRange(self.spell, ...) == 0: wrong arg, retail errors
			self.Icon:SetVertexColor(unpack(visuals:GetRangeColor(), 1, 3))
		else
			self.Icon:SetVertexColor(1.0, 1.0, 1.0)
		end
	else
		self.Icon:SetVertexColor(0.4, 0.4, 0.4)
	end
end

-----------------------------------------------------------------------------------------
-------------------------------------- Set Status ---------------------------------------
-----------------------------------------------------------------------------------------

---used by actionbutton, extra, zone, exit
function Button:UpdateStatus()
	-- actionID in pet, action, extra
	if self.actionID then
		self:UpdateActionStatus()
	-- macroequipmentset used in action and flyout
	elseif self:GetMacroEquipmentSet() then
		self.Name:SetText(self:GetMacroName())
	-- spell in zone, extra, pet, action
	-- spellID in zone, extra, action
	elseif self.spell then
		self:UpdateSpellStatus()
	-- item in action
	elseif self.item then
		self:UpdateItemStatus()
	-- macro must go after spells and items, for blizz macro #showtooltip to work
	-- macro_BlizzMacro in action
	elseif self:GetMacroBlizzMacro() then
		self.Name:SetText(self:GetMacroName())
	else
		self:SetChecked(false)
		self.Name:SetText("")
		self.Count:SetText("")
	end
end

--forms light up while they're on, but prowl and stealth don't count as the current spell.
--they're also cast through the macro, see ActionButton.PlainCastSpellID
Button.STEALTH_SPELLS = {
	[5215] = true, --prowl
	[6783] = true, --prowl rank 2, Forever and classic
	[9913] = true, --prowl rank 3
	[1784] = true, --stealth
	[1785] = true, --stealth rank 2, Forever and classic
	[1786] = true, --stealth rank 3
	[1787] = true, --stealth rank 4
	[115191] = true, --stealth, with subterfuge
	[102547] = true, --prowl, with incarnation: avatar of ashamane
}

--while a spell that can end early on, its button shows the cancel icon, without the cooldown or the greying.
Button.CANCEL_ON_RECAST = {
	[47585] = true, --dispersion
	[45438] = true, --ice block
	[11958] = true, --ice block, classic and Forever
	[111400] = true, --burning rush
	[186265] = true, --aspect of the turtle
	[61648] = true, --aspect of the chameleon
	[199483] = true, --camouflage
	[188501] = true, --spectral sight
	[1251417] = true, --spectral sight, the spec's
	[196555] = true, --netherwalk
	[125883] = true, --zen flight
}
Button.CANCEL_ICON = 136116

--spells that stay on until cast again, cast through the macro like CANCEL_ON_RECAST. they keep their own icon and light
--up while they're on, like the forms. found by the icon the game swaps them to while on (SpellMisc.ActiveIconFileDataID)
Button.TOGGLE_ON_RECAST = {
	[13165] = true, --aspect of the hawk, and its ranks
	[14318] = true,
	[14319] = true,
	[14320] = true,
	[14321] = true,
	[14322] = true,
	[25296] = true,
	[27044] = true,
	[13163] = true, --aspect of the monkey
	[5118] = true, --aspect of the cheetah
	[13159] = true, --aspect of the pack
	[13161] = true, --aspect of the beast, and the Forever ranks
	[1299445] = true,
	[1299446] = true,
	[1299447] = true,
	[20043] = true, --aspect of the wild, and its ranks
	[20190] = true,
	[27045] = true,
	[34074] = true, --aspect of the viper, TBC
	[415423] = true, --aspect of the viper, Season of Discovery
	[469145] = true, --aspect of the falcon, Season of Discovery
	[409580] = true, --heart of the lion, Season of Discovery
	[109260] = true, --aspect of the iron hawk, MoP
	[108683] = true, --fire and brimstone, MoP
	[119975] = true, --conversion, MoP
	[13877] = true, --blade flurry, MoP
	[77769] = true, --trap launcher, MoP
	[152279] = true, --breath of sindragosa
	[361021] = true, --sense power
}

---whether you have the buff of a spell. false where the game keeps auras secret
local function HasPlayerAura(spellID)
	if not C_UnitAuras or not C_UnitAuras.GetPlayerAuraBySpellID then
		return false
	end
	local aura = C_UnitAuras.GetPlayerAuraBySpellID(spellID)
	if issecretvalue(aura) then
		return false
	end
	return aura ~= nil
end

---whether a spell from CANCEL_ON_RECAST is on you right now
function Button.IsCancelable(spellID)
	return spellID and Button.CANCEL_ON_RECAST[spellID] and HasPlayerAura(spellID) or false
end

---whether a spell from TOGGLE_ON_RECAST is on you right now
function Button.IsToggledOn(spellID)
	return spellID and Button.TOGGLE_ON_RECAST[spellID] and HasPlayerAura(spellID) or false
end

--forms some clients leave off the stance bar:
Button.FORMS_OFF_STANCE_BAR = {
	[2645] = 16, --ghost wolf
	[15473] = 28, --shadowform, TBC and older. retail's (232698) is on the stance bar
	[49039] = 25, --lichborne, retail and MoP
	[403789] = 22, --metamorphosis, the Season of Discovery rune, classic and Forever
	[103958] = 22, --metamorphosis, MoP
	[1282885] = 57, --feline communion, retail
}

---whether a spell is a form or stance on the stance bar, and whether you're in it. the highlight uses this in case the
---client doesn't count the form as the current spell and forms.
---@return boolean isForm, boolean active
function Button.GetFormState(spellID)
	if not spellID or not GetNumShapeshiftForms then
		return false, false
	end
	for i = 1, GetNumShapeshiftForms() do
		local _, active, _, formID = GetShapeshiftFormInfo(i)
		if formID == spellID then
			return true, active and true or false
		end
	end
	--forms that aren't on the stance bar, by the form number GetShapeshiftFormID gives while you're in them
	local offBar = Button.FORMS_OFF_STANCE_BAR[spellID]
	if offBar then
		return true, GetShapeshiftFormID and GetShapeshiftFormID() == offBar or false
	end
	return false, false
end

function Button:UpdateSpellStatus()
	local spell = self:GetCurrentSpell()
	if C_Spell.IsCurrentSpell(spell) or C_Spell.IsAutoRepeatSpell(spell) or (self.STEALTH_SPELLS[self.spellID] and IsStealthed()) or select(2, self.GetFormState(self.spellID)) or self.IsCancelable(self.spellID) or self.IsToggledOn(self.spellID) then
		self:SetChecked(true)
	else
		self:SetChecked(false)
	end

	self.Name:SetText(self:GetMacroName())
	self:UpdateCount()
	self:UpdateUsable()
end

function Button:UpdateItemStatus()
	if C_Item.IsCurrentItem(self.item) then
		self:SetChecked(true)
	else
		self:SetChecked(false)
	end

	self.Name:SetText(self:GetMacroName())
	self:UpdateCount()
	self:UpdateUsable()
end

function Button:UpdateActionStatus()
	local name

	if self.actionID then
		if IsCurrentAction(self.actionID) or IsAutoRepeatAction(self.actionID) then
			self:SetChecked(true)
		else
			self:SetChecked(false)
		end

		--find out the action name
		local type, id, _ = GetActionInfo(self.actionID)
		if type == "spell" then
			name = C_Spell.GetSpellName(id)
		elseif type == "item" then
			name = C_Item.GetItemInfo(id)
		end
	else
		self:SetChecked(false)
	end

	if name then
		self.Name:SetText(name)
	else
		self.Name:SetText("")
	end

	self:UpdateUsable()
end

-----------------------------------------------------------------------------------------
------------------------------------- Set Tooltip ---------------------------------------
-----------------------------------------------------------------------------------------

function Button:UpdateTooltip()
	if self:GetVisuals():GetTooltipOption() ~= "off" then --if the bar isn't showing tooltips, don't proceed

		--if we are in combat and we don't have tooltips enable in-combat, don't go any further
		if InCombatLockdown() and not self:GetVisuals():GetTooltipCombat() then
			return
		end

		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")

		if self.actionID then
			self:UpdateActionTooltip()
		elseif self:GetMacroEquipmentSet() then
			GameTooltip:SetEquipmentSet(self:GetMacroEquipmentSet())
		elseif self.spell then
			self:UpdateSpellTooltip()
		elseif self.item then
			self:UpdateItemTooltip()
		elseif self.flyoutID then
			self:UpdateFlyoutTooltip()
	-- macro must go after spells and items, for blizz macro #showtooltip to work
		 elseif self:GetMacroBlizzMacro() then
		 	--a label wins, else the macro's own name
		 	local label = self:GetMacroName()
		 	GameTooltip:SetText(label and #label > 0 and label or self:GetMacroBlizzMacro())
		elseif self:GetMacroText() and #self:GetMacroText() > 0 then
			GameTooltip:SetText(self:GetMacroName())
		end

		-- it seems that recently wow decided to start hiding tooltips
		-- if you call "show" on them and they are already visible
		if not GameTooltip:IsShown() then
			GameTooltip:Show()
		end

	end
end

function Button:UpdateSpellTooltip()
	local option = self:GetVisuals():GetTooltipOption()
	if self.spell and self.spellID then --try to get the correct spell from the spellbook first
		if option == "normal" then
			GameTooltip:SetSpellByID(self:GetCurrentSpell())
		elseif option == "minimal" then
			GameTooltip:SetText(self.spell, 1, 1, 1)
		end
	elseif Photon.spellCache[self.spell:lower()] then --if the spell isn't in the spellbook, check our spell cache
		if option == "normal" then
			GameTooltip:SetSpellByID(Photon.spellCache[self.spell:lower()].spellID)
		elseif option == "minimal" then
			GameTooltip:SetText(Photon.spellCache[self.spell:lower()].spellName, 1, 1, 1)
		end
	else
		GameTooltip:SetText(UNKNOWN, 1, 1, 1)
	end
end

function Button:UpdateItemTooltip()
	local name, link = C_Item.GetItemInfo(self.item)
	name = name or Photon.itemCache[self.item:lower()]
	link = link or "item:"..name..":0:0:0:0:0:0:0"

	if not name or not link then
		return
	end

	local option = self:GetVisuals():GetTooltipOption()
	if option == "normal" then
		GameTooltip:SetHyperlink(link)
	elseif option == "minimal" then
		GameTooltip:SetText(name, 1, 1, 1)
	end
end

function Button:UpdateActionTooltip()
	if HasAction(self.actionID) then
		local option = self:GetVisuals():GetTooltipOption()
		if option == "normal" or option == "minimal" then
			GameTooltip:SetAction(self.actionID)
		end
	end
end


-----------------------------------------------------
-------------------Sets and Gets---------------------
-----------------------------------------------------

--Macro Icon
function Button:SetMacroIcon(newIcon)
	if newIcon then
		self.data.macro_Icon = newIcon
	else
		self.data.macro_Icon = false
	end
end

function Button:GetMacroIcon()
	return self:GetActiveData().macro_Icon
end


--Macro Text
function Button:SetMacroText(newText)
	if newText then
		self.data.macro_Text = newText
	else
		self.data.macro_Text = ""
	end
end

function Button:GetMacroText()
	return self:GetActiveData().macro_Text
end


--Macro Name
function Button:SetMacroName(newName)
	if newName then
		self.data.macro_Name = newName
	else
		self.data.macro_Name = ""
	end
end

function Button:GetMacroName()
	return self:GetActiveData().macro_Name
end


--Macro Note
function Button:SetMacroNote(newNote)
	if newNote then
		self.data.macro_Note = newNote
	else
		self.data.macro_Note = ""
	end
end

function Button:GetMacroNote()
	return self:GetActiveData().macro_Note
end


--Macro Use Note
function Button:SetMacroUseNote(newUseNote)
	if newUseNote then
		self.data.macro_UseNote = newUseNote
	else
		self.data.macro_UseNote = false
	end
end

function Button:GetMacroUseNote()
	return self:GetActiveData().macro_UseNote
end


--Macro Blizz Macro
function Button:SetMacroBlizzMacro(newBlizzMacro)
	if newBlizzMacro then
		self.data.macro_BlizzMacro = newBlizzMacro
	else
		self.data.macro_BlizzMacro = false
	end
end

function Button:GetMacroBlizzMacro()
	return self:GetActiveData().macro_BlizzMacro
end


--Macro EquipmentSet
function Button:SetMacroEquipmentSet(newEquipmentSet)
	if newEquipmentSet then
		self.data.macro_EquipmentSet = newEquipmentSet
	else
		self.data.macro_EquipmentSet = false
	end
end

function Button:GetMacroEquipmentSet()
	return self:GetActiveData().macro_EquipmentSet
end
