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
      find = [=[className:[\w$]+\(\)\.AppButtonsContainer,children:\[\(0,[\w$]+\.jsx\)\([\w$]+,\{\.\.\.this\.props\}\),\(0,[\w$]+\.jsx\)\([\w$]+,\{overview:[\w$]+,details:this\.props\.details\}\)]=],
      transforms = {
        {
          match = [=[(className:[\w$]+\(\)\.AppButtonsContainer,children:\[)(\(0,([\w$]+)\.jsx\)\([\w$]+,\{\.\.\.this\.props\}\),\(0,[\w$]+\.jsx\)\([\w$]+,\{overview:([\w$]+),details:this\.props\.details\}\))]=],
          replace = [=[\1(0,\3.jsx)(#{{self}}?.statsBar?.IconReload||(()=>null),{overview:\4}),\2]=],
        },
      },
    },
  },
}