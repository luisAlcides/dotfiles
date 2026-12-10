# Timeshift: una instantánea diaria del sistema

`configurar-timeshift.sh` instala Timeshift y lo deja así:

- **Una instantánea al día, a las 13:00**, lanzada por un timer de systemd
  (`timeshift-diario.timer`). Si la laptop estaba apagada, se hace al encender.
  No usa el cron horario de Timeshift: el resto del día no corre nada.
- **Solo se conserva la última**: primero crea la nueva y, si salió bien,
  borra las anteriores (`/usr/local/sbin/timeshift-diario`).
- **Prioridad mínima** de CPU y disco (`Nice=19`, `IOSchedulingClass=idle`).
- **Solo lo necesario para restaurar el sistema**: `/usr`, `/opt`, `/etc`,
  `/boot`, `/var/lib`… Excluye `/home` (va a OneDrive), swap, cachés,
  registros, temporales, Docker y los datos de PostgreSQL.
- Modo rsync (ext4); las instantáneas se guardan en la misma partición de `/`.
  Protege contra actualizaciones o cambios que rompan el sistema, no contra
  una falla del disco.

## Uso

```bash
sudo bash timeshift/configurar-timeshift.sh   # instalar y crear la primera
sudo timeshift --list                         # ver instantáneas
sudo systemctl start timeshift-diario         # crear una ahora
sudo timeshift --restore                      # restaurar (o desde la app)
```
