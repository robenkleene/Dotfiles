--- @sync entry

-- `toggle-pane max-preview` sets the preview ratio to `9999`, `rt.mgr.ratio`
-- is a list in newer releases and has named fields in older ones
local function preview_maximized()
	local r = rt.mgr.ratio
	return (r[3] or r.preview) == 9999
end

local function entry()
	if preview_maximized() then
		ya.emit("plugin", { "toggle-pane", "max-preview" })
	else
		ya.emit("escape", {})
	end
end

return { entry = entry }
