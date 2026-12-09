// Lado ChatGPT / Codex.
//
// Codex guarda en cada sesión (~/.codex/sessions/AAAA/MM/DD/rollout-*.jsonl)
// los límites que le devuelve el servidor de OpenAI, en eventos:
//
//   {"type":"event_msg","payload":{"type":"token_count","rate_limits":{
//      "primary":  {"used_percent":83.0,"window_minutes":300,  "resets_at":...},
//      "secondary":{"used_percent":13.0,"window_minutes":10080,"resets_at":...},
//      "plan_type":"plus"}}}
//
// Es el porcentaje real, no una estimación. Si la ventana ya superó `resets_at`,
// el período ya se reinició a 0 %. Además, si `plan_type` viene nulo en versiones
// recientes de Codex CLI, rescatamos el plan desde ~/.codex/auth.json.

import GLib from 'gi://GLib';
import {Gio} from './gio-async.js';
import {toUnix, secondsUntil} from './util.js';

const SESSIONS_DIR = GLib.build_filenamev([GLib.get_home_dir(), '.codex', 'sessions']);
const AUTH_PATH = GLib.build_filenamev([GLib.get_home_dir(), '.codex', 'auth.json']);

// Los rollout crecen hasta varios MB, pero el último rate_limits está siempre
// al final: leemos solo la cola.
const TAIL_BYTES = 512 * 1024;
const CHUNK = 64 * 1024;
const MAX_CANDIDATE_FILES = 5;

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

/** Intenta extraer el plan (ej. 'plus', 'pro') del JWT en ~/.codex/auth.json. */
async function readAuthPlan(cancellable) {
    try {
        const file = Gio.File.new_for_path(AUTH_PATH);
        if (!file.query_exists(cancellable))
            return null;
        const [contents] = await file.load_contents_async(cancellable);
        const data = JSON.parse(new TextDecoder('utf-8').decode(contents));
        const idToken = data?.tokens?.id_token;
        if (typeof idToken !== 'string')
            return null;
        const parts = idToken.split('.');
        if (parts.length < 2)
            return null;
        let b64 = parts[1].replace(/-/g, '+').replace(/_/g, '/');
        while (b64.length % 4 !== 0)
            b64 += '=';
        const raw = GLib.base64_decode(b64);
        const payload = JSON.parse(new TextDecoder('utf-8').decode(raw));
        return payload?.['https://api.openai.com/auth']?.chatgpt_plan_type ?? null;
    } catch {
        return null;
    }
}

/** Recorre ~/.codex/sessions y devuelve los rollouts más recientes ordenados por mtime. */
async function recentRollouts(cancellable) {
    const root = Gio.File.new_for_path(SESSIONS_DIR);
    if (!root.query_exists(cancellable))
        return [];

    const candidates = [];
    const pending = [root];

    while (pending.length > 0) {
        const dir = pending.pop();
        let en;
        try {
            en = await dir.enumerate_children_async(
                'standard::name,standard::type,time::modified',
                Gio.FileQueryInfoFlags.NONE, GLib.PRIORITY_DEFAULT, cancellable);
        } catch {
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
                    candidates.push({file: child, mtime});
                }
            }
        }
    }

    candidates.sort((a, b) => b.mtime - a.mtime);
    return candidates.slice(0, MAX_CANDIDATE_FILES);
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
        } catch {
            // cerrar de más no debe tumbar la lectura
        }
    }
}

/**
 * Devuelve el último estado de límites conocido de Codex.
 *
 * {ok:true, plan, windows:[{label,pct,resetsAt,resetPassed}], observedAt}
 * {ok:false, reason}
 */
export async function readCodexUsage(cancellable = null) {
    const rollouts = await recentRollouts(cancellable);
    if (rollouts.length === 0)
        return {ok: false, reason: 'Sin sesiones de Codex en ~/.codex/sessions'};

    for (const candidate of rollouts) {
        let text, truncated;
        try {
            ({text, truncated} = await readTail(candidate.file, TAIL_BYTES, cancellable));
        } catch {
            continue;
        }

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
            } catch {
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
                const resetsAt = toUnix(w.resets_at);
                const left = secondsUntil(resetsAt);
                const resetPassed = left !== null && left <= 0;
                windows.push({
                    label: windowLabel(w.window_minutes),
                    pct: resetPassed ? 0 : w.used_percent,
                    lastPct: w.used_percent,
                    resetsAt,
                    resetPassed,
                });
            }
            if (windows.length === 0)
                continue;

            const plan = rl.plan_type ?? await readAuthPlan(cancellable);

            return {
                ok: true,
                plan,
                windows,
                observedAt: toUnix(rec.timestamp) ?? candidate.mtime,
            };
        }
    }

    return {ok: false, reason: 'Las sesiones recientes de Codex aún no han reportado límites'};
}
