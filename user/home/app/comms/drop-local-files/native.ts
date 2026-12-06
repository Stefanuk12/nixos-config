/*
 * Vencord, a Discord client mod
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import { readFile, stat } from "fs/promises";
import { homedir } from "os";
import { basename, isAbsolute, normalize, sep } from "path";

const MAX_FILES = 10;
const MAX_BYTES = 500 * 1024 * 1024;

// Anything in the renderer can call this, so it never reads dot-directories (~/.ssh, ~/.config, ...)
// or anything outside $HOME.
function allowed(p: string) {
    if (!isAbsolute(p)) return false;
    const home = normalize(homedir() + sep);
    const path = normalize(p);
    if (!path.startsWith(home)) return false;
    return !path.slice(home.length).split(sep).some(part => part.startsWith("."));
}

export async function readDroppedFiles(_, paths: string[]) {
    if (!Array.isArray(paths) || !paths.length || paths.length > MAX_FILES) return null;
    if (!paths.every(p => typeof p === "string" && allowed(p))) return null;
    try {
        const files: { name: string; data: Uint8Array; }[] = [];
        let total = 0;
        for (const p of paths) {
            const s = await stat(p);
            total += s.size;
            if (!s.isFile() || total > MAX_BYTES) return null;
            const buf = await readFile(p);
            files.push({ name: basename(p), data: new Uint8Array(buf.buffer, buf.byteOffset, buf.byteLength) });
        }
        return files;
    } catch {
        return null;
    }
}
