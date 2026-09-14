// Lado ChatGPT.
//
// Codex guarda en cada sesión (~/.codex/sessions/AAAA/MM/DD/rollout-*.jsonl)
// los límites que le devuelve el servidor de OpenAI, en eventos:
//
//   {"type":"event_msg","payload":{"type":"token_count","rate_limits":{
//      "primary":  {"used_percent":83.0,"window_minutes":300,  "resets_at":...},
//      "secondary":{"used_percent":13.0,"window_minutes":10080,"resets_at":...},
//      "plan_type":"plus"}}}
//
// Es el porcentaje real, no una estimación. La contrapartida es que solo se
// refresca cuando ejecutas `codex`: por eso devolvemos también `observedAt`,
// para poder avisar de que el dato está viejo.

import GLib from 'gi://GLib';
import {Gio} from './gio-async.js';
import {toUnix} from './util.js';

const SESSIONS_DIR = GLib.build_filenamev([GLib.get_home_dir(), '.codex', 'sessions']);

// Los rollout crecen hasta varios MB, pero el último rate_limits está siempre
// al final: leemos solo la cola.
const TAIL_BYTES = 512 * 1024;
const CHUNK = 64 * 1024;

/** Etiqueta legible para una ventana de N minutos. */
function windowLabel(minutes) {
    if (minutes === 300)
        return '5h';
    if (minutes === 10080)
        return 'Semana';
    if (typeof minutes !== 'number')
        return '?';
    if (minutes % 1440 === 0)
        return `${minutes / 1440}d`;
    return `${Math.round(minutes / 60)}h`;
}

/** Recorre ~/.codex/sessions y devuelve el rollout modificado más recientemente. */
async function newestRollout(cancellable) {
    const root = Gio.File.new_for_path(SESSIONS_DIR);
    if (!root.query_exists(cancellable))
        return null;

    let best = null;
    const pending = [root];

    while (pending.length > 0) {
        const dir = pending.pop();
        let en;
        try {
            en = await dir.enumerate_children_async(
                'standard::name,standard::type,time::modified',
                Gio.FileQueryInfoFlags.NONE, GLib.PRIORITY_DEFAULT, cancellable);
        } catch (e) {
            continue;   // directorio ilegible: lo saltamos sin romper el barrido
        }

        for (;;) {
            const infos = await en.next_files_async(64, GLib.PRIORITY_DEFAULT, cancellable);
            if (infos.length === 0)
                break;
            for (const info of infos) {
                const name = info.get_name();
                const child = dir.get_child(name);
                if (info.get_file_type() === Gio.FileType.DIRECTORY) {
                    pending.push(child);
                } else if (name.startsWith('rollout-') && name.endsWith('.jsonl')) {
                    const dt = info.get_modification_date_time();
                    const mtime = dt ? dt.to_unix() : 0;
                    if (best === null || mtime > best.mtime)
                        best = {file: child, mtime};
                }
            }
        }
    }
    return best;
}

/** Lee los últimos `maxBytes` de un fichero y los decodifica como texto. */
async function readTail(file, maxBytes, cancellable) {
    const info = await file.query_info_async(
        'standard::size', Gio.FileQueryInfoFlags.NONE,
        GLib.PRIORITY_DEFAULT, cancellable);
    const size = info.get_size();
    const offset = Math.max(0, size - maxBytes);

    const stream = await file.read_async(GLib.PRIORITY_DEFAULT, cancellable);
    try {
        if (offset > 0)
            stream.seek(offset, GLib.SeekType.SET, cancellable);

        const parts = [];
        let total = 0;
        let remaining = size - offset;
        while (remaining > 0) {
            const bytes = await stream.read_bytes_async(
                Math.min(remaining, CHUNK), GLib.PRIORITY_DEFAULT, cancellable);
            const n = bytes.get_size();
            if (n === 0)
                break;                      // EOF antes de lo previsto
            const data = bytes.get_data();
            parts.push(data);
            total += n;
            remaining -= n;
        }

        const buf = new Uint8Array(total);
        let at = 0;
        for (const p of parts) {
            buf.set(p, at);
            at += p.length;
        }
        return {text: new TextDecoder('utf-8').decode(buf), truncated: offset > 0};
    } finally {
        try {
            stream.close(cancellable);
        } catch (e) {
            // cerrar de más no debe tumbar la lectura
        }
    }
}

/**
 * Devuelve el último estado de límites conocido de Codex.
 *
 * {ok:true, plan, windows:[{label,pct,resetsAt}], observedAt}
 * {ok:false, reason}
 */
export async function readCodexUsage(cancellable = null) {
    const newest = await newestRollout(cancellable);
    if (newest === null)
        return {ok: false, reason: 'Sin sesiones de Codex en ~/.codex/sessions'};

    const {text, truncated} = await readTail(newest.file, TAIL_BYTES, cancellable);
    const lines = text.split('\n');
    if (truncated)
        lines.shift();      // la primera línea de la cola viene cortada

    for (let i = lines.length - 1; i >= 0; i--) {
        const line = lines[i];
        if (!line.includes('"rate_limits"'))
            continue;

        let rec;
        try {
            rec = JSON.parse(line);
        } catch (e) {
            continue;
        }

        const rl = rec?.payload?.rate_limits;
        if (!rl)
            continue;

        const windows = [];
        for (const key of ['primary', 'secondary']) {
            const w = rl[key];
            if (!w || typeof w.used_percent !== 'number')
                continue;
            windows.push({
                label: windowLabel(w.window_minutes),
                pct: w.used_percent,
                resetsAt: toUnix(w.resets_at),
            });
        }
        if (windows.length === 0)
            continue;

        return {
            ok: true,
            plan: rl.plan_type ?? null,
            windows,
            observedAt: toUnix(rec.timestamp) ?? newest.mtime,
        };
    }

    return {ok: false, reason: 'La sesión de Codex aún no ha reportado límites'};
}
