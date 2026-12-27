-- Development entrypoint for running dbml-ls from a source checkout:
-- `lua src/main.lua`.
local info = debug.getinfo(1, "S")
local script = (info and info.source or "@src/main.lua"):sub(2)
local script_dir = script:match("^(.*)[/\\]") or "."
package.path = script_dir .. "/?.lua;" .. script_dir .. "/?/init.lua;" .. package.path

require("dbml.cli").main()
