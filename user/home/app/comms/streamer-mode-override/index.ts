/*
 * Vencord, a Discord client mod
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

import definePlugin from "@utils/types";
import { FluxDispatcher } from "@webpack/common";

// Discord's auto mode re-enables streamer mode while OBS runs, and auto/manual toggles are
// indistinguishable, so any disable arms the override until OBS exits.

let overridden = false;

const isStreamingApp = (name: unknown) => typeof name === "string" && /\bobs\b|obs[- ]?studio/i.test(name);

function stillRunning(payload: any): boolean {
    const games = payload?.games ?? payload?.runningGames ?? [];
    return Array.isArray(games) && games.some((g: any) => isStreamingApp(g?.name) || isStreamingApp(g?.exeName));
}

export default definePlugin({
    name: "StreamerModeManualOverride",
    description: "Keeps streamer mode off once you turn it off, even while OBS is still running",
    authors: [{ name: "stefan", id: 0n }],

    flux: {
        STREAMER_MODE_UPDATE({ key, value }: { key: string; value: boolean; }) {
            if (key !== "enabled") return;

            if (!value) {
                overridden = true;
                return;
            }

            if (!overridden) return;

            // Can't re-enter the dispatcher from inside a handler.
            setTimeout(() => FluxDispatcher.dispatch({ type: "STREAMER_MODE_UPDATE", key: "enabled", value: false }), 0);
        },

        RUNNING_GAMES_CHANGE(payload: any) {
            if (!stillRunning(payload)) overridden = false;
        }
    }
});
