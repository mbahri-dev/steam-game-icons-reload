-- Steam Icon Reload: Windows desktop shortcut icon repair.
-- Uses Steam's genuine clienticon, not JPG/PNG banners or icon conversion.
-- No admin elevation and no modification of game installations or manifests.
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
  -- 00 00 01 00 and at least one icon image in the directory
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
  -- Windows localized desktop still lives under the known Desktop folder,
  -- even if File Explorer calls it 'Desktop' or 'Schreibtisch'.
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
  -- Third-party SteamCMD metadata mirror. Icon is then downloaded from Valve's CDN.
  local url = "https://api.steamcmd.net/v1/info/" .. tostring(appid)
  local res, err = http.get(url, { timeout = 12, verify_ssl = true,
    headers = { ["Accept"] = "application/json" }, user_agent = "SteamIconReload/0.1" })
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

local function download_icon(appid, hash)
  local path_part = "/steamcommunity/public/images/apps/" .. tostring(appid) .. "/" .. hash .. ".ico"
  local hosts = {
    "https://cdn.cloudflare.steamstatic.com",
    "https://steamcdn-a.akamaihd.net",
  }
  local last_err = "Steam CDN unavailable"
  for _, host in ipairs(hosts) do
    local res, err = http.get(host .. path_part, {timeout = 15, verify_ssl = true, user_agent = "SteamIconReload/0.1"})
    if res and res.status == 200 and valid_icon(res.body) and #res.body < 3000000 then
      return res.body, host
    end
    last_err = err or (res and "CDN HTTP " .. tostring(res.status) or last_err)
  end
  return nil, last_err
end

local function save_icon(path, bytes)
  local existing = read_all(path)
  if existing == bytes then return true end
  local temporary = path .. ".steamiconreload.tmp"
  local backup = path .. ".steamiconreload.bak"
  local ok, err = save_all(temporary, bytes)
  if not ok then return nil, "Cannot write icon temp file: " .. tostring(err) end
  if existing then
    -- Keep the previous .ico until the new one is successfully written.
    os.remove(backup)
    local moved, move_err = os.rename(path, backup)
    if not moved then os.remove(temporary); return nil, "Cannot back up previous icon: " .. tostring(move_err) end
  end
  local moved, move_err = os.rename(temporary, path)
  if not moved then
    if existing then os.rename(backup, path) end
    os.remove(temporary)
    return nil, "Cannot replace icon: " .. tostring(move_err)
  end
  -- Backups are intentionally kept until next update, for recovery.
  return true
end

local function rewrite_shortcut(shortcut, icon_path)
  local contents = shortcut.contents
  -- Leave Steam's original URL and everything else unchanged.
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
  local backup = shortcut.path .. ".steamiconreload.bak"
  if not fs.exists(backup) then
    local backup_ok, backup_err = save_all(backup, contents)
    if not backup_ok then return nil, "Cannot back up shortcut: " .. tostring(backup_err) end
  end
  local temp = shortcut.path .. ".steamiconreload.tmp"
  local ok, err = save_all(temp, changed)
  if not ok then return nil, "Cannot write shortcut: " .. tostring(err) end
  -- os.rename cannot overwrite a destination on Windows; use explicit replacement.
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
  -- SHCNE_ASSOCCHANGED. This avoids explorer.exe restart/icon-cache deletion.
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
      return reply(false, "Ungültige Steam-AppID")
    end
    if package.config:sub(1, 1) ~= "\\" then
      return reply(false, "Nur Windows wird in dieser Version unterstützt")
    end
    local steam_dir = millennium.steam_path()
    if type(steam_dir) ~= "string" or steam_dir == "" then
      return reply(false, "Steam-Installationsordner nicht gefunden")
    end
    local shortcuts = find_shortcuts(id)
    -- Steam's .url shortcut already contains the exact original icon hash.
    -- Prefer it to third-party metadata: faster, independent of API uptime.
    local hash, metadata_err
    local source = "Desktop-Verknüpfung → Steam-CDN"
    for _, shortcut in ipairs(shortcuts) do
      if shortcut.hash then hash = shortcut.hash; break end
    end
    if not hash then
      hash, metadata_err = metadata_icon_hash(id)
      source = "SteamCMD-Metadaten → Steam-CDN"
    end
    if not hash then
      return reply(false, "Kein Client-Icon-Hash ermittelbar (Metadaten: " .. tostring(metadata_err) .. ").", "no hash")
    end
    local folder = fs.join(steam_dir, "steam", "games")
    if not fs.is_directory(folder) then
      local created, create_err = fs.create_directories(folder)
      if not created then return reply(false, "Kann Icon-Ordner nicht erstellen: " .. tostring(create_err)) end
    end
    local bytes, endpoint = download_icon(id, hash)
    if not bytes then
      return reply(false, "Original-Icon konnte nicht geladen werden: " .. tostring(endpoint), source)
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
    local detail = "Original-Icon gespeichert: " .. icon_path .. " (Quelle: " .. source .. ")"
    if #shortcuts == 0 then detail = detail .. ". Keine Steam-Desktop-Verknüpfung gefunden; bei Bedarf in Steam neu erstellen." end
    if #errors > 0 then return reply(false, detail .. ". Fehler: " .. table.concat(errors, "; "), source, repaired) end
    logger:info("Repaired Steam icon for app " .. tostring(id) .. ": " .. icon_path)
    return reply(true, detail .. ". Desktop-Verknüpfungen aktualisiert: " .. tostring(repaired) .. ". Falls das Symbol noch weiß ist: Desktop mit F5 aktualisieren.", source, repaired)
  end)
  if not success then
    logger:error("Steam Icon Reload: " .. tostring(response))
    return reply(false, "Interner Plugin-Fehler: " .. tostring(response))
  end
  return response
end
