-- Photon is a World of Warcraft® user interface addon.
-- Copyright (c) 2026- Linus Olsson
-- Copyright (c) 2017-2023 Britt W. Yazel
-- Copyright (c) 2006-2014 Connor H. Chenoweth
-- This code is licensed under the MIT license (see LICENSE for details)

local _, addonTable = ...
local Photon = addonTable.Photon

-- Hidden parent frame
local UIHider = CreateFrame("Frame")
UIHider:Hide()


local function disableBarFrame(frame)
	if frame then
		frame:UnregisterAllEvents()
		frame:SetParent(UIHider)
		frame:Hide()
	end
end

-- Keep Edit Mode bars hidden using proper methods while not repeatedly polling, and thus triggering
-- layout updates for other addon's bars that could be affected by these calls.
local editModeHideHandler
local hiddenEditModeFrames = {}
local function disableEditModeFrame(frame)
	if frame then
		frame:UnregisterAllEvents()
		if not hiddenEditModeFrames[frame] then
			editModeHideHandler = editModeHideHandler or CreateFrame("Frame", nil, nil, "SecureHandlerBaseTemplate")
			-- Preserve the existing OnShow script, then hide through the secure
			-- frame handle. Its native Hide does not invoke Edit Mode's layout.
			SecureHandlerWrapScript(frame, "OnShow", editModeHideHandler,
				"return true, true", "self:Hide()")
			hiddenEditModeFrames[frame] = true
		end
		-- A polling visibility driver repeatedly invokes Edit Mode's Hide
		-- override, resetting other bar addon's layouts even when hidden, so
		-- we make sure that isn't the case here.
		UnregisterAttributeDriver(frame, "state-visibility")
		frame:Hide()
		if frame.HideBase then
			-- Apply the native hide once as well, even if Edit Mode currently
			-- forces visibility. Leave the original Hide method intact.
			frame:HideBase()
		end
		frame:SetAttribute("statehidden", true)
		frame:SetAlpha(0)
	end
end

local function disableButtonFrame(frame)
	if frame then
		frame:UnregisterAllEvents()
		frame:SetAttribute("statehidden", true)
		frame:Hide()
	end
end

local function disableFrameSlidingAnimation(frame)
	if frame and frame.slideOut then
		local animation = {frame.slideOut:GetAnimations()}
		animation[1]:SetOffset(0,0)
	end
end

function Photon:HideBlizzardUI(profileDatabase)
	--profileDatabase is still the old profile until the reload, see Photon:RefreshConfig. what's hidden now stays so
	if Photon.pendingReload then
		return
	end
	-- World-entry callbacks can run during combat. Defer all protected
	-- frame changes through the existing out-of-combat retry handler.
	if InCombatLockdown() then
		Photon:RehideBlizzardUI()
		return
	end
	local blizzBars = profileDatabase.blizzBars
	----------------------------
	----- Disable Buttons ------
	----------------------------
	--Hide and disable the individual buttons on most of our bars
	if not blizzBars.ActionBar then
		for i=1,12 do
			disableButtonFrame(_G["ActionButton"..i])
			disableButtonFrame(_G["MultiBarBottomLeftButton"..i])
			disableButtonFrame(_G["MultiBarBottomRightButton"..i])
			disableButtonFrame(_G["MultiBarRightButton"..i])
			disableButtonFrame(_G["MultiBarLeftButton"..i])
		end

		for i=1,6 do
			disableButtonFrame(_G["OverrideActionBarButton"..i])
		end

		--disable main blizzard bar and graphics
		disableBarFrame(MainMenuBar)
		disableEditModeFrame(MainActionBar)
		disableBarFrame(MainMenuBarArtFrame)
		disableBarFrame(MainMenuBarArtFrameBackground)
		disableFrameSlidingAnimation(MainMenuBar)

		--disable bottom bonus bars
		disableBarFrame(MultiBarBottomLeft)
		disableBarFrame(MultiBarBottomRight)

		--disable side bonus bars
		disableBarFrame(MultiBarLeft)
		disableBarFrame(MultiBarRight)
		disableBarFrame(MultiBar5)
		disableBarFrame(MultiBar6)
		disableBarFrame(MultiBar7)

		disableBarFrame(StanceBar)
		disableBarFrame(StanceBarFrame)
		disableBarFrame(PossessBar)
		disableBarFrame(PossessBarFrame)


		disableBarFrame(OverrideActionBar)
		disableFrameSlidingAnimation(OverrideActionBar)

		--disable the ActionBarController to avoid potential for taint
		ActionBarController:UnregisterAllEvents()

		--these two get called when opening the spellbook so it's best to just silence them ahead of time
		if not Photon:IsHooked("MultiActionBar_ShowAllGrids") then
			Photon:RawHook("MultiActionBar_ShowAllGrids", function() end, true)
		end
		if not Photon:IsHooked("MultiActionBar_HideAllGrids") then
			Photon:RawHook("MultiActionBar_HideAllGrids", function() end, true)
		end
	end

	-- we can't hide the microbutton/bag bar without also hiding the
	-- group finder eye :-/ also it hides the big bag icon
	if not blizzBars.BagBar and not blizzBars.MenuBar then
		-- disableBarFrame(MicroButtonAndBagsBar)
	end

	if not blizzBars.BagBar then
		--blizzard's bag bar and its expand arrow are hidden by the BagBar when it takes the bag buttons

	end
	if not blizzBars.CastBar then
		PlayerCastingBarFrame:UnregisterAllEvents()
		PlayerCastingBarFrame:SetParent(UIHider)
	end
	if not blizzBars.ExitBar then
		disableBarFrame(MainMenuBarVehicleLeaveButton)
	end
	if not blizzBars.ExtraBar then
		disableButtonFrame(_G["ExtraActionButton1"])
		disableBarFrame(ExtraAbilityContainer)
		disableBarFrame(ExtraActionBarFrame)
	end
	if not blizzBars.MenuBar then
		-- we don't actually want to disable these, we will just reparent them

		--[[
		disableButtonFrame(CharacterMicroButton)
		disableButtonFrame(SpellbookMicroButton)
		disableButtonFrame(TalentMicroButton)
		disableButtonFrame(AchievementMicroButton)
		disableButtonFrame(QuestLogMicroButton)
		disableButtonFrame(GuildMicroButton)
		disableButtonFrame(GroupFinderMicroButton)
		disableButtonFrame(CollectionsMicroButton)
		disableButtonFrame(EJMicroButton)
		disableButtonFrame(StoreMicroButton)
		disableButtonFrame(MainMenuMicroButton)
		]]
	end
	if not blizzBars.MirrorBar then
		--MirrorTimer1-3 were replaced by a single MirrorTimerContainer in 10.0
		UIParent:UnregisterEvent("MIRROR_TIMER_START")
		if MirrorTimerContainer then
			MirrorTimerContainer:UnregisterAllEvents()
			MirrorTimerContainer:SetParent(UIHider)
		else
			--Classic Era still has the three timers from before 10.0
			for i = 1, MIRRORTIMER_NUMTIMERS do
				_G["MirrorTimer"..i]:UnregisterAllEvents()
				_G["MirrorTimer"..i]:SetParent(UIHider)
			end
		end
	end
	if not blizzBars.PetBar then
		disableBarFrame(PetActionBar)
		disableBarFrame(PetActionBarFrame)
	end
	if not blizzBars.RepBar then
		disableBarFrame(ReputationWatchBar)

		--disable the controller for status bars as we're going to handle this ourselves
		if StatusTrackingBarManager then
			StatusTrackingBarManager:Hide()
			StatusTrackingBarManager:UnregisterAllEvents()
		end
	end
	if not blizzBars.XPBar then
		disableBarFrame(MainMenuExpBar)
		disableBarFrame(MainMenuBarMaxLevelBar)

		--disable the controller for status bars as we're going to handle this ourselves
		if StatusTrackingBarManager then
			StatusTrackingBarManager:Hide()
			StatusTrackingBarManager:UnregisterAllEvents()
		end
	end
	if not blizzBars.ZoneAbilityBar then
		disableBarFrame(ZoneAbilityFrame)
	end
	if not blizzBars.TotemBar and Photon.registeredBarData.TotemBar then
		disableBarFrame(MultiCastActionBarFrame)
	end

	----------------------------
	----- Disable Tutorial -----
	----------------------------
	--it's important we shut down the tutorial or we will get a ton of errors
	--this cleanly shuts down the tutorial and returns visibility to all UI elements hidden
	if Tutorials then --the Tutorials table is only available during the tutorial scenario, ignore if otherwise
		Tutorials:Shutdown()
	end
end

function Photon:ToggleBlizzUI(blizzBars)
	if InCombatLockdown() then
		return
	end

	if blizzBars then
		local DB = Photon.db.profile
		DB.blizzBars = CopyTable(DB.blizzBars)
		MergeTable(DB.blizzBars, blizzBars)
	end
end
