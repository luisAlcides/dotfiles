# Aliases de OneDrive vía rclone.
# Cargar desde ~/.zshrc con:
#   source ~/work/dotfiles/rclone-onedrive/aliases.zsh

export ONEDRIVE="$HOME/OneDrive"
ODIND="${0:A:h}/src"

alias od='cd "$ONEDRIVE"'                                        # ir a OneDrive
alias odls='lsd "$ONEDRIVE" --group-dirs=first'                  # listar la raíz
alias odopen='xdg-open "$ONEDRIVE" >/dev/null 2>&1 &'            # abrir en Archivos

alias odup='systemctl --user start rclone-onedrive.service'      # montar
alias oddown='systemctl --user stop rclone-onedrive.service'     # desmontar
alias odrs='systemctl --user restart rclone-onedrive.service'    # reiniciar montaje
alias odst='systemctl --user status rclone-onedrive.service'     # estado del servicio

alias odlog='tail -f "$HOME/.cache/rclone/onedrive-mount.log"'   # log en vivo
alias oderr='grep -iE "error|failed" "$HOME/.cache/rclone/onedrive-mount.log" | tail -30'

alias odsync='python3 "$ODIND/odsync.py"'                        # qué se está subiendo
alias odpause='python3 "$ODIND/odpause.py" pause'                # pausar sincronización
alias odresume='python3 "$ODIND/odpause.py" resume'              # reanudar
alias odtoggle='python3 "$ODIND/odpause.py" toggle'              # pausar/reanudar

alias odind='systemctl --user restart rclone-onedrive-indicator.service'  # reiniciar el icono
alias odindst='systemctl --user status rclone-onedrive-indicator.service'

# Llamada cruda a la API local de rclone:  odrc vfs/stats
odrc() {
  local u p
  u=$(sed -n "s/^RCLONE_RC_USER=//p" "$HOME/.config/rclone/rc.env")
  p=$(sed -n "s/^RCLONE_RC_PASS=//p" "$HOME/.config/rclone/rc.env")
  rclone rc --url 127.0.0.1:5572 --user "$u" --pass "$p" "$@"
}
