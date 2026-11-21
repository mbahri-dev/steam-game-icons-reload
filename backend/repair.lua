local fs = require("fs")
local http = require("http")
local millennium = require("millennium")
local logger = require("logger")
local json = require("json")

local function reply(ok, message, source, shortcuts)
  return json.encode({ ok = ok, message = message, source = source, shortcuts = shortcuts or 0 })
end

local function read_all(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local bytes = f:read("*a")
  f:close()
  return bytes
end

local function save_all(path, bytes)
  local f, err = io.open(path, "wb")
  if not f then return nil, err end
  local ok, write_err = f:write(bytes)
  local close_ok, close_err = f:close()
  if not ok or not close_ok then return nil, write_err or close_err or "write failed" end
  return true
end

local function valid_icon(data)
  if type(data) ~= "string" or #data < 22 then return false end
  return data:sub(1, 4) == "\0\0\1\0" and data:byte(5) + 256 * data:byte(6) >= 1
end

local function normalize_hash(value)
  if type(value) ~= "string" then return nil end
  value = value:lower()
  if #value ~= 40 or value:find("[^0-9a-f]") then return nil end
  return value
end

local function shortcut_hash(data)
  if not data then return nil end
  local path = data:match("[Ii][Cc][Oo][Nn][Ff][Ii][Ll][Ee]%s*=%s*([^\r\n]+)")
  if not path then return nil end
  return normalize_hash(path:match("([0-9a-fA-F]+)%.ico%s*$"))
end

local function desktop_dirs()
  local home = os.getenv("USERPROFILE")
  local dirs = {}
  local seen = {}
  local function add(path)
    if path and path ~= "" and not seen[path:lower()] then
      seen[path:lower()] = true
      dirs[#dirs + 1] = path
    end
  end
  if home then add(fs.join(home, "Desktop")) end
  for _, var in ipairs({"OneDrive", "OneDriveConsumer", "OneDriveCommercial"}) do
    local path = os.getenv(var)
    if path then add(fs.join(path, "Desktop")) end
  end
  if os.getenv("PUBLIC") then add(fs.join(os.getenv("PUBLIC"), "Desktop")) end
  return dirs
end

local function find_shortcuts(appid)
  local result = {}
  for _, folder in ipairs(desktop_dirs()) do
    if fs.is_directory(folder) then
      local entries = fs.list(folder)
      if entries then
        for _, entry in ipairs(entries) do
          if entry.is_file and entry.name:lower():sub(-4) == ".url" then
            local contents = read_all(entry.path)
            if contents and not contents:find("\0", 1, true) then
              local steam_id = contents:match("[Uu][Rr][Ll]%s*=%s*steam://rungameid/(%d+)")
                or contents:match("[Uu][Rr][Ll]%s*=%s*steam://run/(%d+)")
              if steam_id and tonumber(steam_id) == appid then
                result[#result + 1] = { path = entry.path, contents = contents, hash = shortcut_hash(contents) }
              end
            end
          end
        end
      end
    end
  end
  return result
end

local function metadata_icon_hash(appid)
  local url = "https://api.steamcmd.net/v1/info/" .. tostring(appid)
  local res, err = http.get(url, { timeout = 12, verify_ssl = true,
    headers = { ["Accept"] = "application/json" }, user_agent = "GameIconsReload/1.0.0" })
  if not res or res.status ~= 200 then
    return nil, err or (res and "HTTP " .. tostring(res.status) or "metadata service unavailable")
  end
  if #res.body > 10000000 then return nil, "metadata response too large" end
  local ok, info = pcall(json.decode, res.body)
  if not ok or type(info) ~= "table" then return nil, "metadata JSON invalid" end
  local data = info.data or info
  local app = type(data) == "table" and (data[tostring(appid)] or data[appid] or data) or nil
  local common = type(app) == "table" and app.common or nil
  return normalize_hash(type(common) == "table" and common.clienticon or nil), "clienticon not in metadata"
end

local function download_icon(appid, hash, folder)
  if type(http.download) ~= "function" then
    return nil, "This Millennium version does not support http.download(). Please update Millennium."
  end

  local filename = tostring(appid) .. "/" .. hash .. ".ico"
  local endpoints = {
    { "https://shared.fastly.steamstatic.com/community_assets/images/apps/" .. filename, "Steam Fastly" },
    { "https://cdn.cloudflare.steamstatic.com/steamcommunity/public/images/apps/" .. filename, "Steam Cloudflare" },
    { "https://steamcdn-a.akamaihd.net/steamcommunity/public/images/apps/" .. filename, "Steam Akamai" },
  }

  local temporary = fs.join(folder, hash .. ".steamiconreload.download")
  local last_error = "Steam CDN unavailable"

  for _, endpoint in ipairs(endpoints) do
    local url, name = endpoint[1], endpoint[2]
    os.remove(temporary)

    local result, err = http.download(url, temporary, {
      timeout = 20,
      follow_redirects = true,
      verify_ssl = true,
      user_agent = "GameIconsReload/1.0.0",
    })

    if result and result.success and result.status == 200 then
      local bytes = read_all(temporary)
      if bytes and #bytes <= 3000000 and valid_icon(bytes) then
        os.remove(temporary)
        return bytes, name
      end
      last_error = name .. ": HTTP 200, but the response is not a valid ICO file (" ..
        tostring(bytes and #bytes or 0) .. " Bytes)"
    elseif result then
      last_error = name .. ": HTTP " .. tostring(result.status or "?") ..
        ", Download " .. (result.success and "completed" or "failed")
    else
      last_error = name .. ": " .. tostring(err or "Download failed")
    end

    os.remove(temporary)
  end

  return nil, last_error
end

local function save_icon(path, bytes)
  local existing = read_all(path)
  if existing == bytes then return true end

  local temporary = path .. ".steamiconreload.tmp"
  local ok, err = save_all(temporary, bytes)
  if not ok then return nil, "Failed to stage the icon: " .. tostring(err) end

  if existing then
    local removed, remove_err = os.remove(path)
    if not removed then
      os.remove(temporary)
      return nil, "Failed to replace the existing icon: " .. tostring(remove_err)
    end
  end

  local renamed, rename_err = os.rename(temporary, path)
  if not renamed then
    if existing then save_all(path, existing) end
    os.remove(temporary)
    return nil, "Failed to install the new icon: " .. tostring(rename_err)
  end
  return true
end

local function rewrite_shortcut(shortcut, icon_path)
  local contents = shortcut.contents
  local changed, count = contents:gsub("([Ii][Cc][Oo][Nn][Ff][Ii][Ll][Ee]%s*=%s*)[^\r\n]*", function(prefix)
    return prefix .. icon_path
  end, 1)
  if count == 0 then
    local nl = contents:find("\r\n", 1, true) and "\r\n" or "\n"
    local start, finish = contents:find("%[[Ii][Nn][Tt][Ee][Rr][Nn][Ee][Tt][Ss][Hh][Oo][Rr][Tt][Cc][Uu][Tt]%]")
    if finish then
      changed = contents:sub(1, finish) .. nl .. "IconFile=" .. icon_path .. contents:sub(finish + 1)
    else
      changed = contents .. nl .. "IconFile=" .. icon_path .. nl
    end
  end
  local with_index, index_count = changed:gsub("([Ii][Cc][Oo][Nn][Ii][Nn][Dd][Ee][Xx]%s*=%s*)[^\r\n]*", "%10", 1)
  if index_count > 0 then changed = with_index else changed = changed .. "\r\nIconIndex=0\r\n" end
  if changed == contents then return true end
  local temp = shortcut.path .. ".steamiconreload.tmp"
  local ok, err = save_all(temp, changed)
  if not ok then return nil, "Cannot write shortcut: " .. tostring(err) end
  local removed, remove_err = os.remove(shortcut.path)
  if not removed then os.remove(temp); return nil, "Cannot replace shortcut: " .. tostring(remove_err) end
  local renamed, rename_err = os.rename(temp, shortcut.path)
  if not renamed then
    save_all(shortcut.path, contents)
    os.remove(temp)
    return nil, "Cannot finish shortcut replacement: " .. tostring(rename_err)
  end
  return true
end

local function signal_windows_icon_refresh()
  if package.config:sub(1, 1) ~= "\\" then return end
  local ok, ffi = pcall(require, "ffi")
  if not ok then return end
  pcall(function()
    ffi.cdef([[void __stdcall SHChangeNotify(long wEventId, unsigned int uFlags, const void* dwItem1, const void* dwItem2);]])
    ffi.load("shell32").SHChangeNotify(0x08000000, 0, nil, nil)
  end)
end

---@ffi
---@param app_id number
---@return string
function RepairIcon(app_id)
  local success, response = pcall(function()
    local id = tonumber(app_id)
    if not id or id < 1 or id > 999999999 or id ~= math.floor(id) then
      return reply(false, "Invalid Steam App ID")
    end
    if package.config:sub(1, 1) ~= "\\" then
      return reply(false, "This plugin currently supports Windows only")
    end
    local steam_dir = millennium.steam_path()
    if type(steam_dir) ~= "string" or steam_dir == "" then
      return reply(false, "Steam installation directory not found")
    end
    local shortcuts = find_shortcuts(id)
    local hash, metadata_err
    local source = "Desktop shortcut -> Steam CDN"
    for _, shortcut in ipairs(shortcuts) do
      if shortcut.hash then hash = shortcut.hash; break end
    end
    if not hash then
      hash, metadata_err = metadata_icon_hash(id)
      source = "SteamCMD metadata -> Steam CDN"
    end
    if not hash then
      return reply(false, "Unable to determine the original icon hash (metadata: " .. tostring(metadata_err) .. ").", "no hash")
    end
    local folder = fs.join(steam_dir, "steam", "games")
    if not fs.is_directory(folder) then
      local created, create_err = fs.create_directories(folder)
      if not created then return reply(false, "Cannot create the Steam icon directory: " .. tostring(create_err)) end
    end
    local bytes, endpoint = download_icon(id, hash, folder)
    if not bytes then
      return reply(false, "Could not download the original icon: " .. tostring(endpoint), source)
    end
    local icon_path = fs.join(folder, hash .. ".ico")
    local saved, save_err = save_icon(icon_path, bytes)
    if not saved then return reply(false, tostring(save_err), source) end

    local repaired, errors = 0, {}
    for _, shortcut in ipairs(shortcuts) do
      local patched, patch_err = rewrite_shortcut(shortcut, icon_path)
      if patched then repaired = repaired + 1
      else errors[#errors + 1] = fs.filename(shortcut.path) .. ": " .. tostring(patch_err) end
    end
    signal_windows_icon_refresh()
    local detail = "Original icon saved to: " .. icon_path .. " (source: " .. source .. ")"
    if #shortcuts == 0 then detail = detail .. ". No matching Steam desktop shortcut found; create one in Steam if needed." end
    if #errors > 0 then return reply(false, detail .. ". Errors: " .. table.concat(errors, "; "), source, repaired) end
    logger:info("Repaired Steam icon for app " .. tostring(id) .. ": " .. icon_path)
    return reply(true, detail .. ". Desktop shortcuts updated: " .. tostring(repaired) .. ". If the icon is still blank, refresh your desktop using F5.", source, repaired)
  end)
  if not success then
    logger:error("Game Icons Reload: " .. tostring(response))
    return reply(false, "Internal plugin error: " .. tostring(response))
  end
  return response
end
