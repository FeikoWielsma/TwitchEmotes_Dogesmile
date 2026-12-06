-- Adds the :dogesmile Discord emotes to TwitchEmotes. Type the name in chat (":" opens the autocomplete).
local ADDON_NAME = ...
local BASE = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Emotes\\"
local CATEGORY = "dogesmile"

local function Register()
	local names = {}
	for _, entry in ipairs(Dogesmile_EmoteData) do
		local name, file, anim = entry[1], entry[2], entry[3]
		local key = name -- plain word like the built-in emotes; ":" is only the autocomplete trigger
		local path = BASE .. file .. ".tga"
		if anim then
			TwitchEmotes_animation_metadata[path] = anim
			TwitchEmotes:AddEmote(key, key, path)
		else
			TwitchEmotes:AddEmote(key, key, path .. ":28:28")
		end
		names[#names + 1] = key
	end

	-- Split into dropdown submenus (the menu gets unwieldy with too many entries)
	local per = Dogesmile_PerMenu
	local pages = math.ceil(#names / per)
	for p = 1, pages do
		local chunk = {}
		for i = (p - 1) * per + 1, math.min(p * per, #names) do
			chunk[#chunk + 1] = names[i]
		end
		TwitchEmotes:AddCategory(pages > 1 and (CATEGORY .. " " .. p) or CATEGORY, chunk)
	end

	-- TwitchEmotes builds its autocomplete list before we load, so add ours to it
	-- (skipping names it already has; ours replace those built-in emotes)
	if AllTwitchEmoteNames and #AllTwitchEmoteNames > 0 then
		local known = {}
		for _, key in ipairs(AllTwitchEmoteNames) do
			known[key] = true
		end
		for _, key in ipairs(names) do
			if not known[key] then
				AllTwitchEmoteNames[#AllTwitchEmoteNames + 1] = key
			end
		end
		table.sort(AllTwitchEmoteNames)
	end
end

-- TwitchEmotes only tracks and animates textures inside its own Emotes folder.
-- Mirror its frame tracking and animation updates for our folder too (Blizzard chat,
-- EllesmereUI mirrors, Chattynator, autocomplete, and the stats screen).
local function escpattern(s)
	return (s:gsub("[%%%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"))
end

local PATTERN = "|T(" .. escpattern(BASE) .. "[^|]-%.tga)([^|]*)|t"
local STATS_PATH_PATTERN = "(" .. escpattern(BASE) .. ".-%.tga)"

local FrameState = setmetatable({}, { __mode = "k" })
local ChattynatorFrames = setmetatable({}, { __mode = "k" })
local MirrorCallbacks = setmetatable({}, { __mode = "k" })
local replaceWidth, replaceHeight

local function IsSecret(v)
	return issecretvalue and issecretvalue(v) == true
end

local function GetFrameState(frame)
	local state = FrameState[frame]
	if state == nil then
		state = { lineInfos = {}, lineCount = 0, animatedLines = {}, animatedCount = 0, animating = false, wasShown = false }
		FrameState[frame] = state
	end
	return state
end

local function FontStringHasAnimatedEmote(fontstring)
	if fontstring.IsForbidden and fontstring:IsForbidden() then
		return false
	end
	local txt = fontstring:GetText()
	if txt == nil or IsSecret(txt) then
		return false
	end
	for imagepath in txt:gmatch(PATTERN) do
		if TwitchEmotes_animation_metadata[imagepath] ~= nil then
			return true
		end
	end
	return false
end

local function ShouldUpdateFrame(frame)
	if frame == nil then
		return false
	end
	local state = GetFrameState(frame)

	if not frame:IsShown() or frame.visibleLines == nil then
		state.wasShown = false
		return false
	end

	local changed = not state.wasShown
	state.wasShown = true

	local lines = frame.visibleLines
	local cached = state.lineInfos
	local count = #lines

	for i = 1, count do
		local info = lines[i].messageInfo or lines[i]
		if cached[i] ~= info then
			cached[i] = info
			changed = true
		end
	end

	if count ~= state.lineCount then
		for i = count + 1, state.lineCount do
			cached[i] = nil
		end
		state.lineCount = count
		changed = true
	end

	if changed then
		local animated = state.animatedLines
		local n = 0
		for i = 1, count do
			if FontStringHasAnimatedEmote(lines[i]) then
				n = n + 1
				animated[n] = i
			end
		end
		for i = n + 1, state.animatedCount do
			animated[i] = nil
		end
		state.animatedCount = n
		state.animating = n > 0
	end

	return state.animating
end

local function ReplaceEmote(imagepath, textureArgs)
	local animdata = TwitchEmotes_animation_metadata[imagepath]
	if animdata == nil then
		return nil
	end
	local frame = TwitchEmotes_GetCurrentFrameNum(animdata)
	if replaceWidth ~= nil or replaceHeight ~= nil then
		return TwitchEmotes_BuildEmoteFrameStringWithDimensions(
			imagepath,
			animdata,
			frame,
			replaceWidth or animdata.frameWidth,
			replaceHeight or animdata.frameHeight
		)
	end
	-- Preserve layout/offsets on mirrored surfaces (Chattynator, EllesmereUI) by
	-- updating only the vertical sprite coordinates in full texture tags.
	local top = frame * animdata.frameHeight
	local updated, count = textureArgs:gsub(
		"^(:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:)[^:]*:[^:]*",
		function(prefix)
			return prefix .. top .. ":" .. (top + animdata.frameHeight)
		end,
		1
	)
	if count == 0 then
		return nil
	end
	return "|T" .. imagepath .. updated .. "|t"
end

local function Animate(fontstring, w, h)
	if not fontstring or (fontstring.IsForbidden and fontstring:IsForbidden()) then
		return
	end
	local txt = fontstring:GetText()
	if txt == nil or IsSecret(txt) then
		return
	end
	replaceWidth = w
	replaceHeight = h
	local nTxt = txt:gsub(PATTERN, ReplaceEmote)
	if nTxt ~= txt then
		fontstring:SetText(nTxt)
	end
end

local function GetDisplayFrame(source)
	local modules = EllesmereUI and EllesmereUI._ModuleNS
	local module = type(modules) == "table" and modules.EllesmereUIChat
	local windows = type(module) == "table" and module._chatWins
	local window = type(windows) == "table" and windows[source]
	local mirror = type(window) == "table" and window.smf
	if type(mirror) == "table" and type(mirror.IsShown) == "function"
		and not (mirror.IsForbidden and mirror:IsForbidden())
		and mirror:IsShown() and type(mirror.visibleLines) == "table" then
		return mirror
	end
	return source
end

local function UpdateChatFrame(source)
	if not source or (source.IsForbidden and source:IsForbidden()) then
		return
	end
	local frame = GetDisplayFrame(source)
	local mirrored = frame ~= source
	if mirrored and not MirrorCallbacks[frame] and type(frame.AddOnDisplayRefreshedCallback) == "function" then
		MirrorCallbacks[frame] = true
		frame:AddOnDisplayRefreshedCallback(function()
			GetFrameState(frame).wasShown = false
			if Emoticons_Settings and Emoticons_Settings["ENABLE_ANIMATEDEMOTES"] then
				UpdateChatFrame(source)
			end
		end)
	end
	if not ShouldUpdateFrame(frame) then
		return
	end
	if mirrored and TwitchEmotes_HoverChatFrame == source then
		return
	end
	local lines = frame.visibleLines
	local state = GetFrameState(frame)
	for n = 1, state.animatedCount do
		local visibleLine = lines[state.animatedLines[n]]
		if visibleLine and (not TwitchEmotes_HoverMessageInfo or visibleLine.messageInfo ~= TwitchEmotes_HoverMessageInfo) then
			if mirrored then
				Animate(visibleLine)
			else
				Animate(visibleLine, 28, 28)
			end
		end
	end
end

local function UpdateChattynatorFrame(frame, hyperlinkHandler)
	if frame.IsForbidden and frame:IsForbidden() then
		return
	end
	if not frame:IsVisible() then
		GetFrameState(frame).wasShown = false
		return
	end
	if TwitchEmotes_HoverChatFrame == hyperlinkHandler then
		return
	end
	if not ShouldUpdateFrame(frame) then
		return
	end
	local state = GetFrameState(frame)
	for n = 1, state.animatedCount do
		local line = frame.visibleLines[state.animatedLines[n]]
		if line and line:IsShown() then
			Animate(line)
		end
	end
end

local function RegisterChattynatorFrame(frame, hyperlinkHandler)
	if not frame or ChattynatorFrames[frame] then
		return
	end
	ChattynatorFrames[frame] = hyperlinkHandler
	hooksecurefunc(frame, "Render", function()
		GetFrameState(frame).wasShown = false
		if Emoticons_Settings and Emoticons_Settings["ENABLE_ANIMATEDEMOTES"] then
			UpdateChattynatorFrame(frame, hyperlinkHandler)
		end
	end)
end

local function DiscoverChattynatorFrames()
	local api = Chattynator and Chattynator.API
	if type(api) ~= "table" or type(api.GetHyperlinkHandler) ~= "function" then
		return
	end
	local handler = api.GetHyperlinkHandler()
	if not handler or (handler.IsForbidden and handler:IsForbidden()) then
		return
	end
	for _, window in ipairs({ handler:GetChildren() }) do
		if not (window.IsForbidden and window:IsForbidden()) then
			local frame = window.ScrollingMessages
			if type(frame) == "table" and type(frame.Render) == "function"
				and type(frame.visibleLines) == "table"
				and not (frame.IsForbidden and frame:IsForbidden()) then
				RegisterChattynatorFrame(frame, handler)
			end
		end
	end
end

local function UpdateStatsTexture(texture, key)
	if not texture or not key then
		return
	end
	local entry = TwitchEmotes_defaultpack and TwitchEmotes_defaultpack[key]
	local path = entry and entry:match(STATS_PATH_PATTERN)
	local animdata = path and TwitchEmotes_animation_metadata[path]
	if animdata then
		texture:SetTexCoord(TwitchEmotes_GetTexCoordsForFrame(animdata, TwitchEmotes_GetCurrentFrameNum(animdata)))
	end
end

local timeSinceLastUpdate = 0
local function OnUpdate(_, elapsed)
	timeSinceLastUpdate = timeSinceLastUpdate + (elapsed or 0)
	if timeSinceLastUpdate < 0.033 then
		return
	end
	timeSinceLastUpdate = 0

	for frame, handler in pairs(ChattynatorFrames) do
		UpdateChattynatorFrame(frame, handler)
	end

	if TwitchStatsScreen and TwitchStatsScreen:IsVisible() then
		UpdateStatsTexture(TwitchStatsScreen.topSentEmoteTexture, TwitchEmoteSentStatKeys and TwitchEmoteSentStatKeys[1])
		UpdateStatsTexture(TwitchStatsScreen.topSeenEmoteTexture, TwitchEmoteRecievedStatKeys and TwitchEmoteRecievedStatKeys[1])
	end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, event, name)
	if name ~= ADDON_NAME then
		return
	end
	self:UnregisterEvent("ADDON_LOADED")
	Register()
	hooksecurefunc("TwitchEmotesAnimator_UpdateEmoteInFontString", Animate)
	if TwitchEmotesAnimator_UpdateChatFrame then
		hooksecurefunc("TwitchEmotesAnimator_UpdateChatFrame", UpdateChatFrame)
	end
	if TwitchEmotesAnimator_RegisterChattynatorFrame then
		hooksecurefunc("TwitchEmotesAnimator_RegisterChattynatorFrame", RegisterChattynatorFrame)
	end
	if TwitchEmotesAnimator_OnUpdate then
		hooksecurefunc("TwitchEmotesAnimator_OnUpdate", OnUpdate)
	end
	DiscoverChattynatorFrames()
end)
