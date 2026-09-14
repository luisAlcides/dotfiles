import Gio from 'gi://Gio';
import Soup from 'gi://Soup?version=3.0';

// Gio._promisify parchea el prototipo. La extensión puede recargarse varias
// veces en la misma sesión de shell, así que lo hacemos una sola vez.
if (!Gio.File.prototype._aiUsagePromisified) {
    Gio._promisify(Gio.File.prototype, 'load_contents_async', 'load_contents_finish');
    Gio._promisify(Gio.File.prototype, 'query_info_async', 'query_info_finish');
    Gio._promisify(Gio.File.prototype, 'read_async', 'read_finish');
    Gio._promisify(Gio.File.prototype, 'enumerate_children_async', 'enumerate_children_finish');
    Gio._promisify(Gio.FileEnumerator.prototype, 'next_files_async', 'next_files_finish');
    Gio._promisify(Gio.InputStream.prototype, 'read_bytes_async', 'read_bytes_finish');
    Gio._promisify(Soup.Session.prototype, 'send_and_read_async', 'send_and_read_finish');
    Gio.File.prototype._aiUsagePromisified = true;
}

export {Gio, Soup};
