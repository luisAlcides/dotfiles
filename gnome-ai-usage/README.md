# AI Usage

Indicador de GNOME Shell que muestra en la barra superior cuánto llevas
consumido de tus límites de **Claude** y **Codex**.

```
┌─ Barra superior ──────────────────┐
│  ...   ✳ 31%  ◇ 54%   16:59  ⏻   │
└───────────────────────────────────┘
```

Al hacer clic se despliega el detalle: tarjetas de Claude y Codex con sus ventanas de 5h y semanal, barras continuas,
reinicio de cada límite y antigüedad del dato. Los planes aparecen como
etiquetas y los errores se muestran dentro de la tarjeta correspondiente.

## Instalación

```sh
./install.sh
```

En Wayland hay que cerrar sesión y volver a entrar (GNOME Shell no se puede
recargar en caliente). Después:

```sh
gnome-extensions enable ai-usage@heracle.local
```

Al actualizar una extensión ya cargada, cierra sesión y vuelve a entrar para
que GNOME cargue el nuevo código JavaScript. Desactivarla y activarla no basta.

## De dónde salen los números

Los dos servicios se leen de sitios distintos, y conviene saberlo porque
tienen limitaciones diferentes.

### Codex — `lib/codex.js`

Codex guarda en sus rollouts (`~/.codex/sessions/AAAA/MM/DD/rollout-*.jsonl`)
la respuesta de límites que le manda OpenAI:

```json
{"type":"event_msg","payload":{"type":"token_count","rate_limits":{
  "primary":  {"used_percent":83.0,"window_minutes":300,  "resets_at":1788578841},
  "secondary":{"used_percent":13.0,"window_minutes":10080,"resets_at":1789165641},
  "plan_type":"plus"}}}
```

Es el porcentaje **real** del servidor, no una estimación. Dos salvedades:

- **Solo se refresca cuando ejecutas `codex`.** Si pasas dos días sin usarlo,
  el número se queda congelado. Por eso el menú muestra "actualizado hace X"
  en cuanto el dato pasa de 90 segundos.
- Mide la cuota de **Codex**, que no es el mismo cubo que los mensajes del
  ChatGPT web.

Los rollouts llegan a varios MB, así que solo se leen los últimos 512 KB.

### Claude — `lib/claude.js`

Claude Code **no** cachea porcentajes en disco: sus transcripts
(`~/.claude/projects/**/*.jsonl`) solo tienen tokens por mensaje. Así que se
consulta el mismo endpoint OAuth que usa `/usage`, con el token de
`~/.claude/.credentials.json`.

Ventaja: es el porcentaje real, idéntico al de `/usage`, e incluye tu uso de
claude.ai (no solo el de Claude Code).

Inconveniente: **el endpoint no está documentado** y puede cambiar de forma sin
aviso. Por eso el parseo busca las ventanas por el nombre de sus claves
(`five_hour`, `seven_day`, `opus`…) en vez de asumir un esquema fijo, y acepta
varios nombres para el porcentaje (`utilization`, `used_percent`, `percent`…).

Si aun así no reconoce la respuesta, **no se inventa un número**: muestra el
error en el menú y vuelca la respuesta en

```
~/.cache/ai-usage/claude-response.json
```

para poder ajustar el parseo mirando la forma real.

El token no se renueva desde aquí (renovarlo podría pisarle las credenciales a
Claude Code). Si ha caducado, el menú te dice que abras Claude Code.

## Colores

En la barra superior cada servicio tiene su color fijo: Claude naranja `#fe8019`,
Codex azul `#83a598`. El color según el consumo solo se usa en el menú.
Los umbrales están en `lib/util.js`:

| Consumo | Color | Gruvbox Light |
|---------|-------|----------|
| < 50 %  | verde | `#79740e` |
| 50–79 % | ámbar | `#b57614` |
| ≥ 80 %  | rojo  | `#9d0006` |

## Ajustes

Constantes al principio de `extension.js`:

| Constante | Por defecto | Qué hace |
|-----------|-------------|----------|
| `REFRESH_CODEX_SEC`  | 60  | Relectura del rollout (disco, barato) |
| `REFRESH_CLAUDE_SEC` | 300 | Consulta al endpoint (red) |
| `TICK_SEC`           | 30  | Repintado de las cuentas atrás |

El menú también se refresca cada vez que lo abres.

## Depuración

```sh
journalctl -f -o cat /usr/bin/gnome-shell | grep -i ai-usage
```

## Probar el lado Claude sin arrancar GNOME

`tools/probe-claude.js` ejecuta el mismo código que la extensión, pero desde la
terminal:

```sh
gjs -m tools/probe-claude.js
```

Si el endpoint cambia de formato, la sonda imprime la respuesta cruda para
poder ajustar `lib/claude.js`. No imprime el token.
