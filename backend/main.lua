local millennium = require("millennium")
local logger = require("logger")
require("repair")

local function on_load()
  logger:info("Game Icons Reload backend initialized")
  millennium.ready()
end

return {
  on_load = on_load,
  patches = {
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
