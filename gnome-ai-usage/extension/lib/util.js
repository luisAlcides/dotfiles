// Formato y clasificación de los porcentajes de uso.

/** Redondea y acota a [0,100]; null si no es un número usable. */
export function clampPct(n) {
    if (typeof n !== 'number' || !isFinite(n))
        return null;
    return Math.max(0, Math.min(100, Math.round(n)));
}

/** Barra de progreso en bloques Unicode. */
export function bar(pct, width = 14) {
    const p = clampPct(pct) ?? 0;
    const filled = Math.round((p / 100) * width);
    return '█'.repeat(filled) + '░'.repeat(width - filled);
}

/** Nivel de alerta, que decide el color. */
export function level(pct) {
    const p = clampPct(pct);
    if (p === null)
        return 'unknown';
    if (p >= 80)
        return 'crit';
    if (p >= 50)
        return 'warn';
    return 'ok';
}

/** 7385 -> '2h 03m';  540 -> '9m' */
export function fmtDuration(seconds) {
    const s = Math.max(0, Math.round(seconds));
    const h = Math.floor(s / 3600);
    const m = Math.floor((s % 3600) / 60);
    if (h > 0)
        return `${h}h ${String(m).padStart(2, '0')}m`;
    if (m > 0)
        return `${m}m`;
    return '<1m';
}

/** Antigüedad legible de un dato cacheado. */
export function fmtAge(seconds) {
    const s = Math.max(0, Math.round(seconds));
    if (s < 90)
        return 'ahora mismo';
    return `hace ${fmtDuration(s)}`;
}

/** Segundos que faltan para un instante unix, o null. */
export function secondsUntil(unixSeconds) {
    if (typeof unixSeconds !== 'number' || !isFinite(unixSeconds))
        return null;
    return unixSeconds - Math.floor(Date.now() / 1000);
}

/** Normaliza un instante (unix s, unix ms o ISO) a unix en segundos. */
export function toUnix(v) {
    if (typeof v === 'number' && isFinite(v))
        return v > 1e12 ? Math.round(v / 1000) : Math.round(v);
    if (typeof v === 'string') {
        const t = Date.parse(v);
        return isNaN(t) ? null : Math.round(t / 1000);
    }
    return null;
}
