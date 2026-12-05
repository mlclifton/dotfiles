return {
  {
    "3rd/diagram.nvim",
    dependencies = {
      { "3rd/image.nvim", opts = {} },
    },
    ft = { "markdown" },
    opts = function()
      return {
        integrations = {
          require("diagram.integrations.markdown"),
        },
        renderer_options = {
          mermaid = {
            theme = "dark",
            background = "transparent",
            scale = 1,
          },
        },
      }
    end,
    keys = {
      {
        "<leader>xD",
        function()
          require("diagram").show_diagram_hover()
        end,
        mode = "n",
        ft = { "markdown" },
        desc = "Diagram: show in new tab",
      },
    },
  },
}
