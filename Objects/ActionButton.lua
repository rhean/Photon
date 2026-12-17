-- Photon is a World of Warcraft® user interface addon.
-- Copyright (c) 2026- Linus Olsson
-- Copyright (c) 2017-2023 Britt W. Yazel
-- Copyright (c) 2006-2014 Connor H. Chenoweth
-- This code is licensed under the MIT license (see LICENSE for details)

local _, addonTable = ...
local Photon = addonTable.Photon

local Spec = addonTable.utilities.Spec

local LCG = LibStub("LibCustomGlow-1.0")

---@class ActionButton : Button @define class ActionButton inherits from class Button
local ActionButton = setmetatable({}, {__index = Photon.Button}) --this is the metatable for our button object
Photon.ActionButton = ActionButton

---------------------------------------------------------
-------------------declare globals-----------------------
---------------------------------------------------------

local COMMAND_LIST = {
	[SLASH_CAST1] = true,
	[SLASH_CAST2] = true,
	[SLASH_CAST3] = true,
	[SLASH_CAST4] = true,
	[SLASH_CASTRANDOM1] = true,
	[SLASH_CASTRANDOM2] = true,
	[SLASH_CASTSEQUENCE1] = true,
	[SLASH_CASTSEQUENCE2] = true,
	[SLASH_EQUIP1] = true,
	[SLASH_EQUIP2] = true,
	[SLASH_EQUIP3] = true,
	[SLASH_EQUIP4] = true,
	[SLASH_EQUIP_TO_SLOT1] = true,
	[SLASH_EQUIP_TO_SLOT2] = true,
	[SLASH_USE1] = true,
	[SLASH_USE2] = true,
	[SLASH_USERANDOM1] = true,
	[SLASH_USERANDOM2] = true,
	["/cast"] = true,
	["/castrandom"] = true,
	["/castsequence"] = true,
	["/spell"] = true,
	["/equip"] = true,
	["/eq"] = true,
	["/equipslot"] = true,
	["/use"] = true,
	["/userandom"] = true,
	["/summonpet"] = true,
	["/click"] = true,
	["#showtooltip"] = true,
	["#show"] = true,
}

---Constructor: Create a new Photon Button object (this is the base object for all Photon button types)
---@param bar Bar @Bar Object this button will be a child of
---@param buttonID number @Button ID that this button will be assigned
---@param defaults table @Default options table to be loaded onto the given button
---@return ActionButton @ A newly created ActionButton object
function ActionButton.new(bar, buttonID, defaults)
	--call the parent object constructor with the provided information specific to this button type
	local newButton = Photon.Button.new(bar, buttonID, ActionButton, "ActionBar", "ActionButton", "PhotonActionButtonTemplate")

	if defaults then
		newButton:SetDefaults(defaults)
	end

	return newButton
end

function ActionButton:InitializeButton()
	self:ClearButton(true)

	SecureHandler_OnLoad(self)

	self:SetupEvents()
	self:SetupFlyoutClick()

	self:SetAttribute("*macrotext*", self.SanitizedMacro(self:GetMacroText()))
	self:ApplyCastType()

	self:SetAttribute("hotkeypri", self.keys.hotKeyPri)
	self:SetAttribute("hotkeys", self.keys.hotKeys)

	self:SetScript("PostClick", function(_, mousebutton) self:PostClick(mousebutton) end)
	self:SetScript("OnReceiveDrag", function(_, preclick) self:OnReceiveDrag(preclick) end)
	self:SetScript("OnDragStart", function(_, mousebutton) self:OnDragStart(mousebutton) end)

	--this is to allow for the correct releasing of the button when dragging icons off of the bar
	--we need to hook to the WorldFrame OnReceiveDrag and OnMouseDown so that we can "let go" of the spell when we drag it off the bar
	if not Photon:IsHooked(WorldFrame, "OnReceiveDrag") then
		Photon:HookScript(WorldFrame, "OnReceiveDrag", function() ActionButton:WorldFrame_OnReceiveDrag() end)
	end
	if not Photon:IsHooked(WorldFrame, "OnMouseDown") then
		Photon:HookScript(WorldFrame, "OnMouseDown", function() ActionButton:WorldFrame_OnReceiveDrag() end)
	end

	self:SetScript("OnAttributeChanged", function(_, name, value) self:OnAttributeChanged(name, value) end)
	self:SetScript("OnEnter", function() self:UpdateTooltip() end)
	self:SetScript("OnLeave", function() GameTooltip:Hide() end)

	self:SetAttribute("overrideID_Offset", 204)
	self:SetAttribute("vehicleID_Offset", 180)
	self:SetAttribute("dragonridingID_Offset", 120)

	--This is so that hotkeypri works properly with priority/locked buttons
	self:WrapScript(self, "OnShow", [[
			for i=1,select('#',(":"):split(self:GetAttribute("hotkeys"))) do
				self:SetBindingClick(self:GetAttribute("hotkeypri"), select(i,(":"):split(self:GetAttribute("hotkeys"))), self:GetName())
			end
			]])

	self:SetFrameRef("uiparent", UIParent)
	self:WrapScript(self, "OnHide", [[
            UIParent = self:GetFrameRef("uiparent")
			if (not self:GetParent():GetAttribute("concealed")) and (not UIParent:IsShown() == false) then
				for key in gmatch(self:GetAttribute("hotkeys"), "[^:]+") do
					self:ClearBinding(key)
				end
			end
			]])

	self:SetAttribute("_childupdate",
			[[
				if message then
					--"state:form:page", form being the stance or pet page and page the action bar page
					local msg, form, page = (":"):split(message)

					--set again below, a vehicle or override has no page to drop on
					self:SetAttribute("droptarget", nil)

					if msg:find("vehicle") then
						if not self:GetAttribute(msg.."-actionID") then
							self:SetAttribute("type", "action")
							self:SetAttribute("*action*", self:GetAttribute("barPos")+self:GetAttribute("vehicleID_Offset"))
						end
						self:SetAttribute("HasActionID", true)
						self:Show()

					elseif msg:find("dragonriding") then
						if not self:GetAttribute(msg.."-actionID") then
							self:SetAttribute("type", "action")
							self:SetAttribute("*action*", self:GetAttribute("barPos")+self:GetAttribute("dragonridingID_Offset"))
						end
						self:SetAttribute("HasActionID", true)
						self:Show()

					elseif msg:find("possess") then
						if not self:GetAttribute(msg.."-actionID") then
							self:SetAttribute("type", "action")
							self:SetAttribute("*action*", self:GetAttribute("barPos")+self:GetAttribute("vehicleID_Offset"))
						end
						self:SetAttribute("HasActionID", true)
						self:Show()

					elseif msg:find("override") then
						if not self:GetAttribute(msg.."-actionID") then
							self:SetAttribute("type", "action")
							self:SetAttribute("*action*", self:GetAttribute("barPos")+self:GetAttribute("overrideID_Offset"))
							self:SetAttribute("HasActionID", true)
						end
						self:SetAttribute("HasActionID", true)
						self:Show()

					else
						--a secondary state in a form: stance1_alt1, else alt1, else stance1
						local inForm = form and (form:find("^stance%d") or form:find("^pet%d")) and msg ~= "homestate"
							and not msg:find("^stance") and not msg:find("^paged") and not msg:find("^pet")

						--the profile's fallbackOrder "stance" tries stance1 before alt1, see Button:GetResolvedData
						local stanceFirst = self:GetAttribute("fallbackOrder") == "stance"

						--a drop goes on the page itself, the first one tried below, even while it is empty and shows what it falls back on.
						--see ActionButton:OnReceiveDrag
						--out of form is like no form, as for the home state below, unless it has a macro of its own
						local formPage = inForm and not (form == "stance0" and not self:GetAttribute("stance0-own"))
						local target = msg
						if page and page:find("^paged%d") and page ~= "paged1" then
							target = page.."_"..(formPage and form.."_" or "")..msg
						elseif formPage then
							target = form.."_"..msg
						elseif msg == "stance0" and not self:GetAttribute("stance0-own") then
							target = "homestate"
						end
						self:SetAttribute("droptarget", target)

						--page 2-6 falls back the same way within the page, then on its default, then page 1's
						if page and page:find("^paged%d") and page ~= "paged1" then
							local key
							if inForm then
								key = page.."_"..form.."_"..msg
								if not (self:GetAttribute(key.."-macro_Text") or self:GetAttribute(key.."-actionID")) then
									key = nil
								end
							end
							if not key and inForm and stanceFirst and self:GetAttribute(page.."_"..form.."-own") then
								key = page.."_"..form
							end
							if not key and msg ~= "homestate" then
								key = page.."_"..msg
								if not (self:GetAttribute(key.."-macro_Text") or self:GetAttribute(key.."-actionID")) then
									key = nil
								end
							end
							if not key and inForm and not stanceFirst then
								key = page.."_"..form
								if not (self:GetAttribute(key.."-macro_Text") or self:GetAttribute(key.."-actionID")) then
									key = nil
								end
							end
							if not key then
								key = page.."_homestate"
								if not (self:GetAttribute(key.."-macro_Text") or self:GetAttribute(key.."-actionID")) then
									key = nil
								end
							end
							msg = key or "homestate"
						elseif inForm then
							local combo = form.."_"..msg
							if self:GetAttribute(combo.."-macro_Text") or self:GetAttribute(combo.."-actionID") then
								msg = combo
							elseif stanceFirst then
								if self:GetAttribute(form.."-own") then
									msg = form
								end
							elseif not self:GetAttribute(msg.."-own") then
								msg = form
							end
						end

						--out of form is the home state, unless it has a macro of its own to override it with
						if msg == "stance0" and not self:GetAttribute("stance0-own") then
							msg = "homestate"
						end

						if not self:GetAttribute(msg.."-actionID") then
							--see GetResolvedData
							local macroText = self:GetAttribute(msg.."-macro_Text")
							local spell = self:GetAttribute(msg.."-spell")
							if (not macroText or #macroText == 0) and not self:GetAttribute(msg.."-blank") then
								macroText = self:GetAttribute("fallback-macro_Text")
								spell = self:GetAttribute("fallback-spell")
							end
							self:SetAttribute("*macrotext*", macroText)

							--a plain /cast is cast by its ID, see ActionButton.PlainCastSpellID
							self:SetAttribute("type", spell and "spell" or "macro")
							self:SetAttribute("*spell*", spell)

							--if there is a macro present, or if showGrid is enabled, show the button. If not, hide it. This works in combat.
							if (self:GetAttribute("*macrotext*") and #self:GetAttribute("*macrotext*") > 0) or self:GetAttribute("showGrid") then
								self:Show()
							else
								self:Hide()
							end
							self:SetAttribute("HasActionID", false)

						else
							self:SetAttribute("HasActionID", true)
						end
					end
					self:SetAttribute("activestate", msg)
				end
			]])

	--this is our rangecheck timer for each button. Every 0.5 seconds it queries if the button is usable
	--this doubles our CPU usage, but it really helps usability quite a bit
	--this is a direct replacement to the old "onUpdate" code that did this job

	if self:TimeLeft(self.rangeTimer) == 0 then
		self.rangeTimer = self:ScheduleRepeatingTimer("UpdateTick", 0.5)
	end

	self:UpdateAll()

	self:InitializeButtonSettings()
end

function ActionButton:InitializeButtonSettings()
	self:SetFrameStrata(Photon.STRATAS[self.bar:GetStrata()-1])
	self:SetScale(self.bar:GetBarScale())

	local visuals = self:GetVisuals()

	self:UpdateHotkeyShown()
	self.Hotkey:SetTextColor(unpack(visuals:GetBindColor(), 1, 3))

	if visuals:GetShowButtonText() then
		self.Name:Show()
		self.Name:SetTextColor(unpack(visuals:GetMacroColor(), 1, 3))
	else
		self.Name:Hide()
	end

	if visuals:GetShowCountText() then
		self.Count:Show()
		self.Count:SetTextColor(unpack(visuals:GetCountColor(), 1, 3))
	else
		self.Count:Hide()
	end

	--[[
	if self.bar:GetClickMode() == "UpClick" then
		self:RegisterForClicks("AnyUp")
	elseif self.bar:GetClickMode() == "DownClick" then
		self:RegisterForClicks("AnyDown")
	end
	]]
	self:RegisterForClicks("AnyUp")

	self:RegisterForDrag("LeftButton", "RightButton")
	self:SetSkinned()

	--the bar was laid out again, the popup may open another way
	self:UpdateFlyout()
end


function ActionButton:SetupEvents()
	self:RegisterEvent("PLAYER_ENTERING_WORLD")

	self:RegisterEvent("UPDATE_MACROS")

	self:RegisterEvent("ACTIONBAR_SLOT_CHANGED", "UpdateAll")
	self:RegisterEvent("ACTIONBAR_UPDATE_COOLDOWN", "UpdateCooldown")

	self:RegisterEvent("SPELL_UPDATE_CHARGES", "UpdateCount")

	self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", "UpdateAll")

	self:RegisterEvent("SPELLS_CHANGED")
	self:RegisterEvent("MODIFIER_STATE_CHANGED", "UpdateAll")

	--a spell turning into another one, like Voidform into Void Volley. fires in combat too
	if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid("SPELL_UPDATE_ICON") then
		self:RegisterEvent("SPELL_UPDATE_ICON", "UpdateAll")
	end

	self:RegisterEvent("UPDATE_SHAPESHIFT_FORM", "UpdateStatus")
	self:RegisterEvent("UNIT_AURA")

	--prowl and stealth light up while you're stealthed
	if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid("UPDATE_STEALTH") then
		self:RegisterEvent("UPDATE_STEALTH", "UpdateStatus")
	end

	self:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED")
	self:RegisterEvent("UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED")

	self:RegisterEvent("BAG_UPDATE_COOLDOWN", "UpdateStatus")
	self:RegisterEvent("BAG_UPDATE")

	self:RegisterEvent("PLAYER_STARTED_MOVING", "UpdateUsable")
	self:RegisterEvent("PLAYER_STOPPED_MOVING", "UpdateUsable")

	self:RegisterEvent("ACTIONBAR_UPDATE_USABLE", "UpdateUsable")

	self:RegisterEvent("ACTIONBAR_UPDATE_STATE", "UpdateAll")
	self:RegisterEvent("TRADE_SKILL_SHOW", "UpdateAll")
	self:RegisterEvent("TRADE_SKILL_CLOSE", "UpdateAll")
	self:RegisterEvent("PLAYER_TARGET_CHANGED", "UpdateAll")
	self:RegisterEvent("UNIT_PET", "UpdateAll")

	self:RegisterEvent("EQUIPMENT_SETS_CHANGED")

	self:RegisterEvent("UNIT_ENTERED_VEHICLE", "UpdateAll")
	self:RegisterEvent("UNIT_ENTERING_VEHICLE", "UpdateAll")
	self:RegisterEvent("UNIT_EXITED_VEHICLE", "UpdateAll")
	self:RegisterEvent("PLAYER_FOCUS_CHANGED", "UpdateAll")
	self:RegisterEvent("COMPANION_UPDATE", "UpdateAll")

	--macro conditions like [mounted], [outdoors] and [flyable] change with these
	if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid("PLAYER_MOUNT_DISPLAY_CHANGED") then
		self:RegisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED", "UpdateAll")
	end
	self:RegisterEvent("ZONE_CHANGED", "UpdateAll")
	self:RegisterEvent("ZONE_CHANGED_INDOORS", "UpdateAll")
	self:RegisterEvent("ZONE_CHANGED_NEW_AREA", "UpdateAll")

	self:RegisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", "UpdateGlow")
	self:RegisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", "UpdateGlow")

	--a transmog outfit put on or its lock toggled, for the locked outfit's border
	if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid("TRANSMOG_DISPLAYED_OUTFIT_CHANGED") then
		self:RegisterEvent("TRANSMOG_DISPLAYED_OUTFIT_CHANGED", "UpdateGlow")
	end

	self:RegisterEvent("UPDATE_VEHICLE_ACTIONBAR", "UpdateAll")
	self:RegisterEvent("UPDATE_POSSESS_BAR", "UpdateAll")
	self:RegisterEvent("UPDATE_OVERRIDE_ACTIONBAR", "UpdateAll")
	self:RegisterEvent("UPDATE_BONUS_ACTIONBAR", "UpdateAll")
end

function ActionButton:OnAttributeChanged(name, value)
	if value and self.data then
		if name == "activestate" then
			--Part 2 of Druid Prowl overwrite fix (part 1 below)
			-----------------------------------------------------
			--breaks out of the loop due to flag set below
			--caster form is stance0, on any action bar page
			local unpaged = value:gsub("^paged%d+_", "")
			if Photon.class == "DRUID" and self.ignoreNextOverrideStance == true and (unpaged == "homestate" or unpaged == "stance0" or unpaged:find("^stance0_")) then
				self.ignoreNextOverrideStance = nil
				self.bar:SetState("stealth") --have to add this in otherwise the button icons change but still retain the homestate ability actions
				return
			else
				self.ignoreNextOverrideStance = nil
			end
			-----------------------------------------------------
			-----------------------------------------------------

			if self:GetAttribute("HasActionID") then
				self.actionID = self:GetAttribute("*action*")
			else
				--clear any actionID that has been set
				self.actionID = nil

				--this is a safety check in case the state we're switching into doesn't have table set up for it yet
				-- i.e. stealth1 or stance2
				if not self.statedata[value] then
					self.statedata[value] = {}
				end

				--Part 1 of Druid Prowl overwrite fix
				---------------------------------------------------
				--druids have an issue where once stance will get immediately overwritten by another. I.E. stealth immediately getting overwritten by homestate if they go immediately into prowl from caster form
				--this conditional sets a flag to ignore the next most stance flag, as that one is most likely in error and should be ignored
				if Photon.class == "DRUID" and value:find("stealth1$") then --also a form's, like stance2_stealth1
					self.ignoreNextOverrideStance = true
				end
				------------------------------------------------------
				------------------------------------------------------

				--swap out our data with the data stored for the particular state
				self.data = self.statedata[value]
				self.activeState = value
				self:ClearButton()
			end

			--This will remove any old button state data from the saved variable's memory
			for id,data in pairs(self.statedata) do
				if (self.bar.data[id:match("%a+")] or id == "") and self.bar.data["custom"] then
				elseif not self.bar.data[id:match("%a+")] then
					self.statedata[id]= nil
				end
			end

			self:UpdateAll()
		end

		if name == "update" then
			self:UpdateAll()
		end
	end
end


function ActionButton:OnLeave(...)
	GameTooltip:Hide()
end

------------------------------------------------------------
--------------General Button Methods------------------------
------------------------------------------------------------

function ActionButton:GetDragAction()
	return "macro"
end

function ActionButton:ClearButton(clearAttributes)
	self.spell = nil
	self.spellID = nil
	self.item = nil
	self.unit = nil
	self.flyoutID = nil
	self.bagSlot = nil
	self.bagSlotEmpty = nil

	if not InCombatLockdown() and clearAttributes then
		self:SetAttribute("unit", nil)
		self:SetAttribute("type", nil)
		self:SetAttribute("type1", nil)
		self:SetAttribute("type2", nil)
		self:SetAttribute("*action*", nil)
		self:SetAttribute("*macrotext*", nil)
		self:SetAttribute("*spell*", nil)
		self:SetAttribute("*action1", nil)
		self:SetAttribute("*macrotext2", nil)
	end
end

function ActionButton:UpdateGlow()
	if self:GetVisuals():GetSpellGlow() and self.spellID then
		--druid fix for thrash glow not showing for feral druids.
		--Thrash Guardian: 77758
		--Thrash Feral: 106832
		--But the joint thrash is 106830 (this is the one that results true when the ability is procced)

		--Swipe(Bear): 213771
		--Swipe(Cat): 106785
		--Swipe(NoForm): 213764

		if self.spell and self.spell:lower() == "thrash()" and C_SpellActivationOverlay.IsSpellOverlayed(106830) then --this is a hack for feral druids (Legion patch 7.3.0. Bug reported)
			self:StartGlow()
		elseif self.spell and self.spell:lower() == "swipe()" and C_SpellActivationOverlay.IsSpellOverlayed(106785) then --this is a hack for feral druids (Legion patch 7.3.0. Bug reported)
			self:StartGlow()
		elseif C_SpellActivationOverlay.IsSpellOverlayed(self.spellID) or C_SpellActivationOverlay.IsSpellOverlayed(self:GetCurrentSpell()) then --this is the default "true" condition
			self:StartGlow()
		else --this is the default "false" condition
			self:StopGlow()
		end
	else --this stops the glow on buttons that have no spellID's, i.e. when switching states and a procced ability is overlapping an empty button
		self:StopGlow()
	end

	self:UpdateOutfitLock()
end

--a locked transmog outfit gets a small padlock in the top right corner.
function ActionButton:UpdateOutfitLock()
	local outfitID = self:GetMacroOutfitID()
	local locked = outfitID and C_TransmogOutfitInfo.IsLockedOutfit(outfitID) or false

	if locked and not self.OutfitLock then
		self.OutfitLock = self:CreateTexture(nil, "OVERLAY")
		--the brighter atlas lock where the client has it, the dungeon finder's lock where it doesn't
		if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Monuments-Lock") then
			self.OutfitLock:SetAtlas("Monuments-Lock")
		else
			self.OutfitLock:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
		end
		self.OutfitLock:SetBlendMode("ADD")
		self.OutfitLock:SetPoint("TOPRIGHT", self.Icon, "TOPRIGHT", -1, -4)
		self.OutfitLock:SetSize(15, 15)
	end

	if self.OutfitLock then
		self.OutfitLock:SetShown(locked)
	end
end

--the outfit a button placed by PlaceOutfit puts on, read back from its macro's outfit command and list place
function ActionButton:GetMacroOutfitID()
	local text = self:GetMacroText()
	if not text or not SLASH_TRANSMOG_OUTFIT1 or not C_TransmogOutfitInfo or not C_TransmogOutfitInfo.GetOutfitInfoByPlayerFacingIndex then
		return
	end
	local command, index = text:match("^%s*(%S+)"), text:match("!?(%d+)%s*$")
	if not command or command:lower() ~= SLASH_TRANSMOG_OUTFIT1:lower() then
		return
	end
	local info = C_TransmogOutfitInfo.GetOutfitInfoByPlayerFacingIndex(tonumber(index))
	if type(info) == "table" then return info.outfitID end
end


function ActionButton:StartGlow()
	if self:GetVisuals():GetSpellGlow() == "default" then
		LCG.AutoCastGlow_Stop(self)
		LCG.ButtonGlow_Start(self)
	else
		LCG.ButtonGlow_Stop(self)
		LCG.AutoCastGlow_Start(self)
	end
end

function ActionButton:StopGlow()
	--stop both styles so a glow doesn't linger if the bar's glow setting changed while it was showing
	LCG.ButtonGlow_Stop(self)
	LCG.AutoCastGlow_Stop(self)
end

------------------------------------------------------------------------------
---------------------Event Functions------------------------------------------
------------------------------------------------------------------------------

function ActionButton:PLAYER_ENTERING_WORLD()
	self:UpdateAll()
	self:ApplyBindings()
end

function ActionButton:UNIT_SPELLCAST_INTERRUPTED(unit)
	if (unit == "player" or unit == "pet") and self.spell then
		self:UpdateCooldown()
	end
end


function ActionButton:UPDATE_MACROS()
	if not InCombatLockdown() and self:GetMacroBlizzMacro() then
		self:PlaceBlizzMacro(self:GetMacroBlizzMacro())
	end
end

function ActionButton:EQUIPMENT_SETS_CHANGED()
	if not InCombatLockdown() and self:GetMacroEquipmentSet() then
		self:PlaceBlizzEquipSet(self:GetMacroEquipmentSet())
	end
end

-----------------------------------------------------------------------------------------
-----------------------------------------------------------------------------------------

function ActionButton.SanitizedMacro(macro)
	if type(macro) == "string" and #macro > 0 then
		--adds an empty line above and below the macro
		macro = "\n"..macro.."\n"
		--I'm not sure what this line does, but it adds spaces before control characters.
		--Maybe it's adding spaces before newlines?
		return macro:gsub("(%c+)", " %1")
	else
		return nil
	end
end

function ActionButton:UpdateButtonSpec()
	local spec = Spec.active(self.bar:GetMultiSpec())

	self:LoadDataFromDatabase(spec, self.bar.handler:GetAttribute("activestate") or "homestate")
	self:InitializeButtonSettings()
	self:UpdateAll()
end

--the secure state code swaps in the state attributes set on load, so they have to follow a drag or drop
function ActionButton:RefreshStateData()
	--the old profile's tables lose their defaults on a profile change, see Button:GetActiveData
	if Photon.pendingReload then
		return
	end
	if self.class == "ActionBar" then
		self:LoadDataFromDatabase(Spec.active(self.bar:GetMultiSpec()), self.activeState)

		--a modifier page getting or losing its macro changes which modified keys the button takes
		local barData = self.bar.data
		if not InCombatLockdown() and (barData.alt or barData.ctrl or barData.shift) then
			self:ApplyBindings()
		end
	end
end

--this function is used to "fake" a state change in the button editor so you can see what each state will look like
function ActionButton:FakeStateChange(state)
	if state then

		local msg = (":"):split(state)

		if msg:find("vehicle") then

			if not self:GetAttribute(msg.."-actionID") then
				self:SetAttribute("type", "action")
				self:SetAttribute("*action*", self:GetAttribute("barPos")+self:GetAttribute("vehicleID_Offset"))
			end

			self:SetAttribute("HasActionID", true)
			self:Show()

		elseif msg:find("possess") then

			if not self:GetAttribute(msg.."-actionID") then
				self:SetAttribute("type", "action")
				self:SetAttribute("*action*", self:GetAttribute("barPos")+self:GetAttribute("vehicleID_Offset"))
			end

			self:SetAttribute("HasActionID", true)
			self:Show()

		elseif msg:find("override") then

			if not self:GetAttribute(msg.."-actionID") then
				self:SetAttribute("type", "action")
				self:SetAttribute("*action*", self:GetAttribute("barPos")+self:GetAttribute("overrideID_Offset"))
				self:SetAttribute("HasActionID", true)
			end

			self:SetAttribute("HasActionID", true)
			self:Show()

		else

			if not self:GetAttribute(msg.."-actionID") then
				self:SetAttribute("type", "macro")
				self:SetAttribute("*self*", self:GetAttribute(msg.."-macro_Text"))

				--if there is a macro present, or if showGrid is enabled, show the button. If not, hide it. This works in combat.
				if self:GetAttribute("*macrotext*") and #self:GetAttribute("*macrotext*") > 0 or self:GetAttribute("showGrid") then
					self:Show()
				else
					self:Hide()
				end

				self:SetAttribute("HasActionID", false)
			else
				self:SetAttribute("HasActionID", true)
			end

		end

		self:SetAttribute("activestate", msg)
	end
end

--this will generate a spell macro
--spell: name of spell to use
--subname: subname of spell to use (optional)
--return: macro text
function ActionButton:AutoWriteMacro(spell)
	local DB = Photon.db.profile

	local spellName
	local spellID

	local altName
	local altSpellID

	--if there is an alt name associated with a given ability, and the alt name is known (i.e. the base spell) use the alt name instead
	--This is important because a macro written with the base name "/cast Roll()" will work for talented abilities, but "/cast Chi Torpedo" won't work for base abilities
	if Photon.spellCache[spell:lower()] then
		spellName = Photon.spellCache[spell:lower()].spellName
		spellID = Photon.spellCache[spell:lower()].spellID

		altName = Photon.spellCache[spell:lower()].altName
		altSpellID = Photon.spellCache[spell:lower()].altSpellID

		if altSpellID and IsSpellKnown(altSpellID) then
			spell = altName
		else
			spell = spellName
		end
	else
		local spellInfo = C_Spell.GetSpellInfo(spell)
		spellID = spellInfo and spellInfo.spellID
	end

	local modifier, modKey = " ", nil
	local bar = Photon.currentBar or self.bar

	if bar.data.mouseOverCast and DB.mouseOverMod ~= "NONE"  then
		modKey = DB.mouseOverMod
		modifier = modifier.."[@mouseover,mod:"..modKey.."]"
	elseif bar.data.mouseOverCast and DB.mouseOverMod == "NONE"  then
		modifier = modifier.."[@mouseover,exists]"
	end

	if bar.data.selfCast and GetModifiedClick("SELFCAST") ~= "NONE"  then
		modKey = GetModifiedClick("SELFCAST")
		modifier = modifier.."[@player,mod:"..modKey.."]"
	end

	if bar.data.focusCast and GetModifiedClick("FOCUSCAST") ~= "NONE"  then
		modKey = GetModifiedClick("FOCUSCAST")
		modifier = modifier.."[@focus,exists,mod:"..modKey.."]"
	end

	if bar.data.rightClickTarget then
		modKey = ""
		modifier = modifier.."[@player"..modKey..",btn:2]"
	end

	if modifier ~= " "  then --(modKey then
		modifier = modifier.."[] "
	end

	return "/cast"..modifier..spell.."()"
end

function ActionButton:GetPosition(relFrame)
	local point

	if not relFrame then
		relFrame = self:GetParent()
	end

	local s = self:GetScale()
	local w, h = relFrame:GetWidth()/s, relFrame:GetHeight()/s
	local x, y = self:GetCenter()
	local vert = (y>h/1.5) and "TOP" or (y>h/3) and "CENTER" or "BOTTOM"
	local horz = (x>w/1.5) and "RIGHT" or (x>w/3) and "CENTER" or "LEFT"

	if vert == "CENTER" then
		point = horz
	elseif horz == "CENTER" then
		point = vert
	else
		point = vert..horz
	end

	if vert:find("CENTER") then y = y - h/2 end
	if horz:find("CENTER") then x = x - w/2 end
	if point:find("RIGHT") then x = x - w end
	if point:find("TOP") then y = y - h end

	return point, x, y
end


-----------------------------------------------------
--------------------- Overrides ---------------------
-----------------------------------------------------

--overwrite function in parent class Button
function ActionButton:UpdateAll()
	if Photon.pendingReload then
		return
	end

	--pass to parent UpdateAll function
	Photon.Button.UpdateAll(self)

	self:UpdateGlow()
	self:UpdateFlyout()
end

--a name can point at another spell of the same name for a while, like the Voidform aura next to Voidform turned Void Volley.
local spellByName = {}
local isSpellKnown = C_SpellBook and C_SpellBook.IsSpellKnown or IsPlayerSpell
local function steadySpellID(spell, spellID)
	local key = spell:lower()
	local base = FindBaseSpellByID and FindBaseSpellByID(spellID) or spellID
	local kept = spellByName[key]
	if kept and kept ~= base and isSpellKnown and isSpellKnown(kept) and not isSpellKnown(base) then
		return kept
	end
	spellByName[key] = base
	return base
end

---the spell a macro casts when it is nothing but one plain /cast of a known spell, nil otherwise.
---@return number|nil
function ActionButton.PlainCastSpellID(macro)
	if type(macro) ~= "string" then
		return nil
	end

	local cast
	for line in macro:gmatch("[^\n]+") do
		line = line:match("^%s*(.-)%s*$")
		if line == "" or line == "#autowrite" or line:find("^#showtooltip") then
			--these change nothing about what is cast. older saved macros still start with #autowrite
		elseif cast or not (line:find("^/cast%s") or line:find("^/spell%s")) then
			return nil
		else
			cast = line:match("^/%a+%s+(.+)$")
		end
	end
	if not cast or cast:find("[%[;,]") then
		return nil
	end

	local spellID = ActionButton.ExtractMacroData(ActionButton.SanitizedMacro(macro)).spellID
	--cast by ID, prowl and stealth don't take you out of stealth again. /cast does
	if spellID and ActionButton.STEALTH_SPELLS[spellID] then
		return nil
	end
	--the same for forms and stances: by ID it shifts you into the form, /cast takes you out of it again too
	if spellID and ActionButton.GetFormState(spellID) then
		return nil
	end
	--and for spells a second cast ends early. by ID the second press hits the cooldown, /cast ends it
	if spellID and (ActionButton.CANCEL_ON_RECAST[spellID] or ActionButton.TOGGLE_ON_RECAST[spellID]) then
		return nil
	end
	--a mount cast by ID does nothing, /cast summons it
	if spellID and C_MountJournal and C_MountJournal.GetMountFromSpell and C_MountJournal.GetMountFromSpell(spellID) then
		return nil
	end
	if spellID and isSpellKnown and isSpellKnown(spellID) then
		return spellID
	end
end

---the active state's cast type, see PlainCastSpellID. the secure state code does the same in combat
function ActionButton:ApplyCastType()
	if Photon.pendingReload then
		return
	end
	if InCombatLockdown() or self:GetAttribute("HasActionID") then
		return
	end
	local spell = self.PlainCastSpellID(self:GetMacroText())
	self:SetAttribute("type", spell and "spell" or "macro")
	self:SetAttribute("*spell*", spell)
end

--macro conditions like [flyable] or [outdoors] can change without an event, so the range timer looks at them again
function ActionButton:UpdateTick()
	if Photon.pendingReload then
		return
	end

	local macro = self:GetMacroText()
	if not self.actionID and macro and macro:find("[", 1, true) then
		local data = self.ExtractMacroData(self.SanitizedMacro(macro))
		if data.spell ~= self.spell or data.item ~= self.item or data.unit ~= self.unit then
			self:UpdateAll()
			return
		end
	end
	self:UpdateUsable()
end

--a spell learned or a talent changed can change what a plain /cast is. the attributes can only change out of combat
function ActionButton:SPELLS_CHANGED()
	if not InCombatLockdown() and not self.spellsQueued then
		self.spellsQueued = true
		C_Timer.After(0.5, function()
			self.spellsQueued = nil
			if not InCombatLockdown() then
				self:RefreshStateData()
				self:ApplyCastType()
			end
			self:UpdateAll()
		end)
	end
	self:UpdateAll()
end

--only the buttons for spells in CANCEL_ON_RECAST or TOGGLE_ON_RECAST care, and only about your own buffs
function ActionButton:UNIT_AURA(_, unit)
	if unit == "player" and self.spellID and (self.CANCEL_ON_RECAST[self.spellID] or self.TOGGLE_ON_RECAST[self.spellID]) then
		self:UpdateAll()
	end
end

--a "/use 0 1" button shows whatever lies in that bag slot, so it looks again when the bags change
function ActionButton:BAG_UPDATE()
	if self.bagSlot then
		self:UpdateAll()
	else
		self:UpdateStatus()
	end
end

---the last item seen in each bag slot a "/use 0 1" button uses, so an emptied slot still shows it, greyed out.
local function bagSlotMemory()
	local char = Photon.db.char
	char.bagSlotItems = char.bagSlotItems or {}
	return char.bagSlotItems
end

---@return {}|{spell: string, spellID: number, unit:string}|{item:string, unit:string}|{flyoutID:number}
function ActionButton.ExtractMacroData(macro)
	if not macro then
		return {}
	end

	-- the results. probably either spell or item will be nil
	---@type string|nil
	local spell
	---@type number|nil
	local spellID
	---@type string|nil
	local item
	---@type string
	local unit
	---@type boolean|nil
	local bagSlot
	---@type boolean|nil
	local bagSlotEmpty

	--extract the parsed contents of a macro and assign them for further processing
	local command, abilityOrItem, target
	for cmd, content in gmatch(macro, "(%c%p%a+)(%C+)") do

		--"cmd" is "/cast" or "/use" or "#showtooltip" etc
		--"content" is everything else, like "Chi Torpedo()"

		if cmd then
			cmd = cmd:gsub("^%c+", "") --remove unneeded characters
		end

		if content then
			content = content:gsub("^%s+", "") --remove unneeded characters
		end

		--we only want the first in the list if there is a list, so if the first thing is a "#showtooltip" <ability> then we want to capture the ability
		--if the first line is #showtootltip and it is blank after, we want to ignore this particular loop and jump to the next
		if not abilityOrItem or #abilityOrItem < 1 then
			abilityOrItem, target = SecureCmdOptionParse(content)
			command = cmd
		end
	end

	unit = target or "target"

	if COMMAND_LIST[command] then
		if abilityOrItem and #abilityOrItem > 0 and command:find("/castsequence") then --this always will set the button info the next ability or item in the sequence
			_, item, spell = QueryCastSequence(abilityOrItem) --it will only ever return as either item or spell, never both
		elseif abilityOrItem and #abilityOrItem > 0 then
			if Photon.itemCache[abilityOrItem:lower()] then --if our abilityOrItem is actually an item in our cache, amend it as such
				item = abilityOrItem
			elseif C_Item.GetItemInfo(abilityOrItem) then
				item = abilityOrItem
			elseif tonumber(abilityOrItem) and GetInventoryItemLink("player", abilityOrItem) then --in case abilityOrItem is a number and corresponds to a valid inventory item
				item = GetInventoryItemLink("player", abilityOrItem)
			elseif abilityOrItem:match("^%d+%s+%d+$") then --"/use 0 1" is bag and slot, the item is whatever lies there
				local bag, slot = abilityOrItem:match("^(%d+)%s+(%d+)$")
				bag, slot = tonumber(bag), tonumber(slot)
				item = C_Container.GetContainerItemLink(bag, slot)
				bagSlot = true

				local memory, key = bagSlotMemory(), bag.." "..slot
				if item then
					memory[key] = C_Item.GetItemInfoInstant(item) or memory[key]
				elseif memory[key] then
					item = "item:"..memory[key]
					bagSlotEmpty = true
				end
			elseif Photon.spellCache[abilityOrItem:lower()] then
				spell = abilityOrItem
				spellID = Photon.spellCache[abilityOrItem:lower()].spellID
			elseif C_Spell.GetSpellInfo(abilityOrItem) then
				spell = abilityOrItem
				spellID = C_Spell.GetSpellInfo(abilityOrItem).spellID
			end
		end
	end

	if spell and spellID then
		spellID = steadySpellID(spell, spellID)
	end

	--a Blizzard flyout, see ActionButton_Flyout.lua
	local flyoutID = tonumber(macro:match(ActionButton.FLYOUT_PATTERN))

	return {spell = spell, spellID = spellID, unit = unit, item = item, flyoutID = flyoutID, bagSlot = bagSlot, bagSlotEmpty = bagSlotEmpty}
end

--overwrite function in parent class Button
function ActionButton:UpdateData()
	--clear any lingering values before we re-parse and reassign
	self:ClearButton()

	--if we have no macro content then bail immediately
	--if we have an actionID on this button bail immediately
	if self.actionID then
		--don't set any values as they'll get in the way later
		return
	end

	local cleanMacro = self.SanitizedMacro(self:GetMacroText())
	local spellItemUnit = self.ExtractMacroData(cleanMacro)
	self.spell = spellItemUnit.spell
	self.spellID = spellItemUnit.spellID
	self.item = spellItemUnit.item
	self.unit = spellItemUnit.unit
	self.flyoutID = spellItemUnit.flyoutID
	self.bagSlot = spellItemUnit.bagSlot
	self.bagSlotEmpty = spellItemUnit.bagSlotEmpty
end

--overwrite function in parent class Button
function ActionButton:UpdateVisibility(show)
	if self:HasAction() or Photon.dragging or show or self.bar:GetShowGrid() or Photon.buttonEditMode or Photon.barEditMode or Photon.bindingMode then
		self.isShown = true
	else
		self.isShown = false
	end

	if not InCombatLockdown() then
		self:SetAttribute("showGrid", self.bar:GetShowGrid()) --this is important because in our state switching code, we can't query self.showGrid directly

		if self.isShown then
			self:Show()
		else
			self:Hide()
		end
	end

	Photon.Button.UpdateVisibility(self)
end

-----------------------------------------------------------------------------------------
-------------------------------------- Set Icon -----------------------------------------
-----------------------------------------------------------------------------------------


function ActionButton:UpdateIcon()
	if Photon.pendingReload then
		return
	end

	-- if we have any issues with flyouts or other edge cases, then
	-- then we can build our data from our ActionButton instead of using
	-- the database values. but we need to keep GetAppearance stateless
	-- so that we can use it in other contexts: like the settings dialog
	---@type GenericSpecData
	local data = (
		self.statedata
		and CopyTable(self:GetActiveData(), true)
		or {macro_Text = self:GetMacroText(), macro_Icon = self:GetMacroIcon()}
	)
	data.actionID = self.actionID -- this is for vehicle, possession, etc

	self:ApplyAppearance(self:GetAppearance(data))

	--make sure our button gets the correct Normal texture if we're not using a Masque skin
	self:UpdateNormalTexture()
end

---@alias Border {[1]:number,[2]:number,[3]:number,[4]:number}|nil
---@alias TextureRef number|string

--blizzard's question mark macro icon, which means take the icon from the macro
local QUESTION_MARK = {[134400] = true, ["interface\\icons\\inv_misc_questionmark"] = true}

--- @param data GenericSpecData
--- @return TextureRef, Border an icon texture, and an rgb tuple, both nilable
function ActionButton:GetAppearance(data)
	local spellItem = self.ExtractMacroData(self.SanitizedMacro(data.macro_Text))
	local spell, item = spellItem.spell, spellItem.item
	local texture, border

	if data.actionID then
		return self.GetActionAppearance(data.actionID)
	elseif spell then
		texture, border = self.GetSpellAppearance(spell, spellItem.spellID)
	elseif item then
		texture, border = self.GetItemAppearance(item)
	elseif spellItem.flyoutID then
		texture = self.GetFlyoutIcon(spellItem.flyoutID)
	end

	-- a picked icon wins over the macro's spell or item, as on blizzard's macros.
	-- the question mark only shows when the macro has neither, for blizz macro #showtooltip to work
	local icon = data.macro_Icon
	if icon and (not texture or not QUESTION_MARK[type(icon) == "string" and icon:lower() or icon]) then
		texture = icon
	end

	return texture, border
end

function ActionButton:ApplyAppearance(texture, border)
	if texture then
		self.Icon:SetTexture(texture)
		self.Icon:Show()
	else
		self.Name:SetText("")
		self.Icon:SetTexture("")
		self.Icon:Hide()
	end

	if border then
		self.Border:SetVertexColor(unpack(border))
		self.Border:Show()
	else
		self.Border:Hide()
	end
end

--- @return number|string, nil @an icon texture, and an rgb tuple, both nilable
function ActionButton.GetSpellAppearance(spell, spellID)
	--Hide the border in case this button used to have an equipped item in it
	--otherwise it will continue to have a green border until a reload takes place
	local border = nil

	---@type number|string|nil
	local texture

	--what the spell is right now, like Void Volley for Voidform. the name alone doesn't follow it
	if spellID and C_Spell.GetOverrideSpell then
		texture = C_Spell.GetSpellTexture(C_Spell.GetOverrideSpell(spellID))
	end

	if ActionButton.IsCancelable(spellID) then
		texture = ActionButton.CANCEL_ICON
	end

	texture = texture or C_Spell.GetSpellTexture(spell)

	if not texture then
		if Photon.spellCache[spell:lower()] then
			texture = Photon.spellCache[spell:lower()].icon
		end
	end

	if not texture then
		texture = "INTERFACE\\ICONS\\INV_MISC_QUESTIONMARK"
	end

	return texture, border
end

--- @return number|string, Border @an icon texture, and an rgb tuple, both nilable
function ActionButton.GetItemAppearance(item)
	local border = nil
	---@type number|string|nil
	local texture = C_Item.GetItemIconByID(item)


	if (not texture or QUESTION_MARK[texture]) and Photon.itemCache[item:lower()] then
		texture = C_Item.GetItemIconByID(tonumber(Photon.itemCache[item:lower()]))
	end

	if not texture then
		texture = "INTERFACE\\ICONS\\INV_MISC_QUESTIONMARK"
	end

	if C_Item.IsEquippedItem(item) then --makes the border green when item is equipped and dragged to a button
		border = {0, 1.0, 0, 0.2}
	end

	return texture, border
end

--- @return texture, border an icon texture, and an rgb tuple, both nilable
function ActionButton.GetActionAppearance(actionID)
	local texture, border

	if HasAction(actionID) then
		texture = GetActionTexture(actionID) or ""
	end
	return texture, border
end

