// Lado Claude.
//
// Claude Code no cachea porcentajes en disco (solo tokens por mensaje en los
// transcripts), así que preguntamos al mismo endpoint OAuth que usa /usage,
// con el token de ~/.claude/.credentials.json.
//
// Es un endpoint NO documentado: puede cambiar de forma sin previo aviso. Por
// eso el parseo de abajo es deliberadamente flexible — busca ventanas por el
// nombre de su clave en vez de asumir un esquema fijo — y, si aun así no
// reconoce la respuesta, la vuelca en DUMP_PATH en lugar de inventarse datos.

import GLib from 'gi://GLib';
import {Gio, Soup} from './gio-async.js';
import {toUnix} from './util.js';

const USAGE_URL = 'https://api.anthropic.com/api/oauth/usage';

const CREDS_PATH = GLib.build_filenamev([GLib.get_home_dir(), '.claude', '.credentials.json']);
const DUMP_PATH = GLib.build_filenamev([GLib.get_user_cache_dir(), 'ai-usage', 'claude-response.json']);

// Claves donde puede venir el porcentaje y el instante de reinicio.
const PCT_KEYS = ['utilization', 'used_percent', 'usedPercent', 'percent_used',
                  'usage_percent', 'percent'];
const RESET_KEYS = ['resets_at', 'resetsAt', 'reset_at', 'resetAt', 'resets_at_unix'];

/** Etiqueta de la ventana a partir del nombre de su clave, o null si no lo es. */
function classify(key) {
    const k = String(key).toLowerCase();
    if (k.includes('opus'))
        return {slot: 'opus', label: 'Semana (Opus)', order: 3};
    if (k.includes('five_hour') || k.includes('fivehour') || k.includes('5h'))
        return {slot: 'primary', label: '5h', order: 1};
    if (k.includes('seven_day') || k.includes('sevenday') || k.includes('7d') || k.includes('week'))
        return {slot: 'secondary', label: 'Semana', order: 2};
    return null;
}

/** Recorre la respuesta buscando objetos que parezcan una ventana de uso. */
function collectWindows(node, key, found) {
    if (node === null || typeof node !== 'object')
        return;

    if (Array.isArray(node)) {
        for (const v of node)
            collectWindows(v, key, found);
        return;
    }

    const pctKey = PCT_KEYS.find(k => typeof node[k] === 'number');
    if (pctKey && key) {
        const kind = classify(key);
        if (kind && !found.has(kind.slot)) {
            const resetKey = RESET_KEYS.find(k => node[k] !== undefined && node[k] !== null);
            found.set(kind.slot, {
                label: kind.label,
                order: kind.order,
                pct: node[pctKey],
                resetsAt: resetKey ? toUnix(node[resetKey]) : null,
            });
        }
    }

    for (const [k, v] of Object.entries(node))
        collectWindows(v, k, found);
}

/**
 * Código HTTP como número plano.
 *
 * `msg.get_status()` marshalea a `Soup.Status`, un enum que no cubre todos los
 * códigos reales (429, 418, 451...). Con uno de esos GJS lanza en vez de
 * devolver, así que rescatamos el número del propio mensaje de error.
 */
function statusOf(msg) {
    try {
        return msg.get_status();
    } catch (e) {
        const m = /(\d{3})/.exec(e.message);
        return m ? Number(m[1]) : 0;
    }
}

/** Guarda una respuesta que no supimos interpretar, para poder ajustar el parseo. */
function dumpUnparsed(text) {
    try {
        const file = Gio.File.new_for_path(DUMP_PATH);
        file.get_parent().make_directory_with_parents(null);
    } catch (e) {
        // el directorio ya existe
    }
    try {
        Gio.File.new_for_path(DUMP_PATH).replace_contents(
            new TextEncoder().encode(text), null, false,
            Gio.FileCreateFlags.REPLACE_DESTINATION, null);
    } catch (e) {
        // si no podemos volcar, seguimos: no es crítico
    }
}

async function readCredentials(cancellable) {
    const file = Gio.File.new_for_path(CREDS_PATH);
    if (!file.query_exists(cancellable))
        return {error: 'No hay sesión de Claude Code (falta .credentials.json)'};

    let data;
    try {
        const [contents] = await file.load_contents_async(cancellable);
        data = JSON.parse(new TextDecoder('utf-8').decode(contents));
    } catch (e) {
        return {error: 'No se pudo leer .credentials.json'};
    }

    const oauth = data.claudeAiOauth ?? data.oauth ?? data;
    const token = oauth.accessToken ?? oauth.access_token ?? null;
    if (!token)
        return {error: 'Sin token OAuth: ejecuta `claude` y vuelve a entrar'};

    const expiresAt = toUnix(oauth.expiresAt ?? oauth.expires_at);
    if (expiresAt !== null && expiresAt <= Math.floor(Date.now() / 1000))
        return {error: 'Sesión de Claude caducada: abre Claude Code para renovarla'};

    return {token, plan: oauth.subscriptionType ?? oauth.subscription_type ?? null};
}

/**
 * {ok:true, plan, windows:[{label,pct,resetsAt}], observedAt}
 * {ok:false, reason}
 */
export async function readClaudeUsage(session, cancellable = null) {
    const creds = await readCredentials(cancellable);
    if (creds.error)
        return {ok: false, reason: creds.error};

    const msg = Soup.Message.new('GET', USAGE_URL);
    if (!msg)
        return {ok: false, reason: 'URL de uso inválida'};

    msg.request_headers.append('Authorization', `Bearer ${creds.token}`);
    msg.request_headers.append('anthropic-beta', 'oauth-2025-04-20');
    msg.request_headers.append('Accept', 'application/json');

    let bytes;
    try {
        bytes = await session.send_and_read_async(msg, GLib.PRIORITY_DEFAULT, cancellable);
    } catch (e) {
        return {ok: false, reason: `Sin conexión: ${e.message}`};
    }

    const status = statusOf(msg);
    if (status === Soup.Status.UNAUTHORIZED || status === Soup.Status.FORBIDDEN)
        return {ok: false, reason: 'Token rechazado: abre Claude Code para renovar la sesión'};
    if (status === 429)
        return {ok: false, reason: 'Límite de peticiones alcanzado: se reintenta luego'};
    if (status !== Soup.Status.OK)
        return {ok: false, reason: `El endpoint respondió ${status}`};

    const text = new TextDecoder('utf-8').decode(bytes.get_data());
    let body;
    try {
        body = JSON.parse(text);
    } catch (e) {
        dumpUnparsed(text);
        return {ok: false, reason: 'Respuesta no era JSON (volcada en la caché)'};
    }

    const found = new Map();
    collectWindows(body, null, found);
    if (found.size === 0) {
        dumpUnparsed(text);
        return {ok: false, reason: `Formato desconocido; volcado en ${DUMP_PATH}`};
    }

    const windows = [...found.values()]
        .sort((a, b) => a.order - b.order)
        .map(({label, pct, resetsAt}) => ({label, pct, resetsAt}));

    return {
        ok: true,
        plan: creds.plan,
        windows,
        observedAt: Math.floor(Date.now() / 1000),
    };
}
