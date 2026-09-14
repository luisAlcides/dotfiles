// Sonda del lado Claude, fuera de GNOME Shell.
//
//   gjs -m tools/probe-claude.js
//
// Ejecuta exactamente el mismo código que usa la extensión (lib/claude.js),
// así que lo que veas aquí es lo que verás en el menú. Sirve para comprobar
// que el endpoint OAuth responde y que reconocemos su formato.
//
// No imprime el token: solo el resultado ya parseado.

import GLib from 'gi://GLib';
import {Soup} from '../extension/lib/gio-async.js';
import {readClaudeUsage} from '../extension/lib/claude.js';
import {bar, level, fmtDuration, secondsUntil} from '../extension/lib/util.js';

const DUMP = GLib.build_filenamev([GLib.get_user_cache_dir(), 'ai-usage', 'claude-response.json']);
const loop = GLib.MainLoop.new(null, false);
const session = new Soup.Session({timeout: 15});

readClaudeUsage(session, null).then(r => {
    if (!r.ok) {
        print(`FALLO: ${r.reason}`);
        if (GLib.file_test(DUMP, GLib.FileTest.EXISTS)) {
            const [okRead, contents] = GLib.file_get_contents(DUMP);
            if (okRead) {
                print('\n--- respuesta cruda, para ajustar el parseo ---');
                print(new TextDecoder().decode(contents).slice(0, 3000));
            }
        }
        loop.quit();
        return;
    }

    print(`OK — plan: ${r.plan ?? '(desconocido)'}`);
    print('\n--- tal cual saldría en el menú ---');
    print(`✳  Claude`);
    for (const w of r.windows)
        print(`${w.label.padEnd(16)}${bar(w.pct)}  ${Math.round(w.pct)}%   [${level(w.pct)}]`);
    const left = secondsUntil(r.windows[0].resetsAt);
    if (left !== null && left > 0)
        print(`Reset en ${fmtDuration(left)}`);
    loop.quit();
}).catch(e => {
    print(`EXCEPCIÓN: ${e.message}`);
    print(e.stack);
    loop.quit();
});

loop.run();
