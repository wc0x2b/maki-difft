local opts = maki.api.register_options({
  width_percent = { default = 45, min = 10, desc = "Width of the diff panel, in percent of the terminal width." },
  min_chat = { default = 80, min = 20, desc = "Columns that the chat keeps. The panel hides when the chat gets fewer." },
})

require("maki_difft.view").register()
require("maki_difft.panel").register(opts)
