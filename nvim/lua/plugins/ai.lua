return {
  -- 1. EL CHAT ESTILO CURSOR: CodeCompanion
  -- Este plugin te permite interactuar con Gemini de Google usando tu API Key.
  {
    "olimorris/codecompanion.nvim",
    dependencies = {
      "nvim-lua/plenary.nvim",
      "nvim-treesitter/nvim-treesitter",
      "hrsh7th/nvim-cmp", -- Para autocompletado dentro del chat
      "nvim-telescope/telescope.nvim", -- Para buscar archivos en el contexto
    },
    cmd = { "CodeCompanion", "CodeCompanionActions", "CodeCompanionChat", "CodeCompanionCmd" },
    keys = {
      { "<leader>ac", "<cmd>CodeCompanionChat Toggle<cr>", desc = "AI Chat (Cursor Style)", mode = { "n", "v" } },
      { "<leader>aa", "<cmd>CodeCompanionActions<cr>", desc = "AI Actions", mode = { "n", "v" } },
      { "ga", "<cmd>CodeCompanionChat Add<cr>", desc = "Add code to AI Chat", mode = "v" },
    },
    opts = {
      strategies = {
        -- Configuración para el Chat lateral
        chat = {
          adapter = "gemini",
        },
        -- Configuración para comandos en línea (ej: arreglar código textualmente)
        inline = {
          adapter = "gemini",
        },
      },
      adapters = {
        gemini = function()
          return require("codecompanion.adapters").extend("gemini", {
            env = {
              -- Busca tu API key de Google en las variables de entorno de tu sistema
              api_key = "cmd:echo $GEMINI_API_KEY",
            },
            schema = {
              model = {
                -- Usamos el modelo más rápido y avanzado disponible
                default = "gemini-1.5-pro-latest",
              },
            },
          })
        end,
      },
    },
  },

  -- 2. EL AUTOCOMPLETADO ULTRA RÁPIDO: Supermaven
  -- Cursor brilla por su velocidad de predicción. En Neovim, Supermaven es el más rápido del mercado
  -- (más que Copilot) y tiene una capa gratuita excelente.
}
