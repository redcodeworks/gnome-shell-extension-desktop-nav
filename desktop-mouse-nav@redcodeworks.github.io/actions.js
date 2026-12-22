// SPDX-License-Identifier: GPL-2.0-or-later
//
// The pure part of the extension: which mouse button does what in which place, and the
// arithmetic behind it. No imports on purpose, so the tests can run this file with plain node.
//
// The fixed behavior (Kevin's own rules, 2026-12-22):
//   desktop (overview closed, pointer on the empty desktop):
//     middle = toggle the overview (opens it), Back = previous workspace, Forward = next workspace
//   overview (window picker showing):  middle = toggle the app grid (switches to the grid),
//     Back = previous workspace, Forward = next workspace (the overview stays open)
//   app grid:  middle = toggle the overview (back to the window picker), Back/Forward = page
// Everything else (other buttons, any modifier) is not ours and propagates.

// X11-style button numbers as Clutter reports them: 2 is the middle button, 8 and 9 are the
// Back and Forward side buttons (UNVERIFIED on a live Shell: from memory of mutter's evdev
// mapping, BTN_SIDE and BTN_EXTRA).
export const BUTTON_MIDDLE = 2;
export const BUTTON_BACK = 8;
export const BUTTON_FORWARD = 9;

// Where the pointer is: 'desktop', 'overview' (window picker) or 'app-grid'.
const ACTIONS = Object.freeze({
    desktop: {
        [BUTTON_MIDDLE]: 'toggle-overview',
        [BUTTON_BACK]: 'prev-workspace',
        [BUTTON_FORWARD]: 'next-workspace',
    },
    overview: {
        [BUTTON_MIDDLE]: 'toggle-app-grid',
        [BUTTON_BACK]: 'prev-workspace',
        [BUTTON_FORWARD]: 'next-workspace',
    },
    'app-grid': {
        [BUTTON_MIDDLE]: 'toggle-overview',
        [BUTTON_BACK]: 'page-prev',
        [BUTTON_FORWARD]: 'page-next',
    },
});

// The action id for a button in a place, or null (not ours: let the event through).
export function actionFor(place, button) {
    const table = Object.hasOwn(ACTIONS, place) ? ACTIONS[place] : null;
    return table && Number.isInteger(button) && Object.hasOwn(table, button) ? table[button] : null;
}

// True for the three buttons the extension may use anywhere.
export function isOurButton(button) {
    return button === BUTTON_MIDDLE || button === BUTTON_BACK || button === BUTTON_FORWARD;
}

// True when no modifier is held: `state` is the event's modifier state, `ignore` the bits
// that do not count (Caps Lock, Num Lock and the mouse button bits). Any other bit, Hyper
// and Meta included, means "not a plain press".
export function isPlain(state, ignore) {
    return Number.isInteger(state) && Number.isInteger(ignore) && (state & ~ignore) === 0;
}

// What the Shell should do for toggle-overview / toggle-app-grid in the current overview
// state ('hidden', 'window-picker' or 'app-grid'): 'show' (open the overview), 'show-apps'
// (open it on the app grid), 'hide', 'grid-on' (switch an open overview to the app grid)
// or 'grid-off' (switch it back to the window picker). Null for an unknown input.
export function overviewTransition(action, state) {
    if (action === 'toggle-overview')
        return {hidden: 'show', 'window-picker': 'hide', 'app-grid': 'grid-off'}[state] ?? null;
    if (action === 'toggle-app-grid')
        return {hidden: 'show-apps', 'window-picker': 'grid-on', 'app-grid': 'grid-off'}[state] ?? null;
    return null;
}

// Target page for a paging step (-1/+1), or null (no wrapping): no pages, a single page, a
// bad current page, or the first/last page already reached.
export function pageTarget(current, nPages, step) {
    if (!Number.isInteger(current) || !Number.isInteger(nPages) || nPages < 2)
        return null;
    if (current < 0 || current >= nPages)
        return null;
    const target = current + step;
    return target < 0 || target >= nPages ? null : target;
}

// Index of the workspace `step` (-1 or +1) away from the active one, or null (do nothing,
// let the press propagate): fewer than two workspaces, a bad index, or past either end.
// There is no wrapping.
export function workspaceTarget(active, count, step) {
    if (!Number.isInteger(active) || !Number.isInteger(count) || count < 2)
        return null;
    if (active < 0 || active >= count)
        return null;
    const index = active + step;
    return index < 0 || index >= count ? null : index;
}
