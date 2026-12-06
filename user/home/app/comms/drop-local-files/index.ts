/*
 * Vencord, a Discord client mod
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import definePlugin, { PluginNative } from "@utils/types";
import { ChannelStore, DraftType, SelectedChannelStore, showToast, UploadHandler } from "@webpack/common";

const Native = VencordNative.pluginHelpers.DropLocalFiles as PluginNative<typeof import("./native")>;

// VSCodium's explorer drags files out as path text, never as files.
function droppedPaths(dt: DataTransfer): string[] {
    const text = dt.getData("text/uri-list") || dt.getData("text/plain");
    const lines = text.split(/\r?\n/).map(l => l.trim()).filter(l => l && !l.startsWith("#"));
    const paths = lines.map(l => l.startsWith("file://") ? decodeURIComponent(new URL(l).pathname) : l);
    return paths.length && paths.every(p => p.startsWith("/")) ? paths : [];
}

async function onDrop(e: DragEvent) {
    const dt = e.dataTransfer;
    if (!dt || dt.files.length) return;
    const paths = droppedPaths(dt);
    const channel = ChannelStore.getChannel(SelectedChannelStore.getChannelId());
    if (!paths.length || !channel) return;

    e.preventDefault();
    e.stopImmediatePropagation();
    const files = await Native.readDroppedFiles(paths);
    if (!files) {
        showToast({ text: "Couldn't upload the dropped path(s)", variant: "critical" });
        return;
    }
    UploadHandler.promptToUpload(files.map(f => new File([f.data], f.name)), channel, DraftType.ChannelMessage);
}

export default definePlugin({
    name: "DropLocalFiles",
    description: "Upload local files that are dropped as paths, e.g. dragged from VSCodium's explorer",
    authors: [{ name: "stefan", id: 0n }],
    start() {
        window.addEventListener("drop", onDrop, true);
    },
    stop() {
        window.removeEventListener("drop", onDrop, true);
    }
});
