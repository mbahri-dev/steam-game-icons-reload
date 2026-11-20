local millennium = require("millennium")
local logger = require("logger")
require("repair") -- registers global @ffi RepairIcon(app_id)

local function on_load()
  logger:info("Steam Icon Reload backend initialized")
  millennium.ready()
end

return {
  on_load = on_load,
  patches = {
    -- Same native game-stat insertion point used by Size on Disk.
    -- This depends on Steam's private sp.js layout; Steam updates may require an update.
    {
      file = [[sp\.js]],
      find = [=[className:\w+\(\)\.GameStatsSection,children:\[[^\]]*?\(0,\w+\.jsx\)\(\w+,\{\.\.\.this\.props,onSeek:]=],
      transforms = {
        {
          match = [[\(0,(\w+)\.jsx\)\((\w+),\{\.\.\.this\.props,onSeek:]],
          replace = [[(0,\1.jsx)(#{{self}}?.statsBar?.IconReload||(()=>null),{...this.props}),(0,\1.jsx)(\2,{...this.props,onSeek:]],
        },
      },
    },
  },
}
