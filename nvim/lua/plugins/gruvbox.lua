return {
  {
    "ellisonleao/gruvbox.nvim",
    priority = 1000, -- Asegura que se cargue antes que el resto de los plugins
    lazy = false, -- No queremos carga perezosa para el tema principal
    opts = {
      terminal_colors = true, -- Mapea los colores a la terminal integrada
      undercurl = true,
      underline = true,
      bold = true,
      italic = {
        strings = true,
        emphasis = true,
        comments = true,
        operators = false,
        folds = true,
      },
      strikethrough = true,
      invert_selection = false,
      invert_signs = false,
      invert_tabline = false,
      invert_intend_guides = false,
      inverse = true, -- Invierte colores para cosas como búsquedas
      contrast = "hard", -- Opciones: "soft", "medium", "hard" (recomiendo hard para pantallas modernas)
      palette_overrides = {},
      overrides = {},
      dim_inactive = false,
      transparent_mode = false, -- Cambia a true si usas una terminal con fondo transparente
    },
  },
}
