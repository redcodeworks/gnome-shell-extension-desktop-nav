// SPDX-License-Identifier: GPL-2.0-or-later
//
// Desktop Mouse Nav: fixed mouse button behavior, nothing to configure.
//   Empty desktop: middle opens the overview, Back and Forward switch workspaces.
//   Overview: middle switches to the app grid.
//   App grid: middle goes back to the overview, Back and Forward turn its pages.
// Anything else, any button with a modifier held, and every other place is left alone.
//
// No stage-wide handler: the desktop handlers sit on the Shell's background group (they only
// see events over the empty desktop), and the overview handler sits on the overview's own
// container and is connected only while the overview is open.

import Clutter from 'gi://Clutter';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

import {
    actionFor, isOurButton, isPlain, overviewTransition, pageTarget, workspaceTarget,
} from './actions.js';

// State bits that do not count as a modifier: Caps Lock, Num Lock and the mouse buttons.
const IGNORED_STATE = Clutter.ModifierType.LOCK_MASK | Clutter.ModifierType.MOD2_MASK |
    Clutter.ModifierType.BUTTON1_MASK | Clutter.ModifierType.BUTTON2_MASK |
    Clutter.ModifierType.BUTTON3_MASK | Clutter.ModifierType.BUTTON4_MASK |
    Clutter.ModifierType.BUTTON5_MASK;

export default class DesktopMouseNav extends Extension {
    enable() {
        this._pressedButton = null;
        this._group = null;
        this._pressId = 0;
        this._releaseId = 0;
        this._overviewGroup = null;
        this._capturedId = 0;
        this._showingId = 0;
        this._hiddenId = 0;

        // Desktop. UNVERIFIED private member (it exists in the 51.2 sources, layout.js). The
        // group lives as long as the Shell; its children are rebuilt when monitors change,
        // which does not matter because the handlers are on the group.
        const group = Main.layoutManager?._backgroundGroup;
        if (group && typeof group.connect === 'function') {
            this._group = group;
            // Bubble phase: the wallpaper actor under the pointer sees the event first (its
            // menu gestures only claim the primary and secondary buttons), then the group.
            // UNVERIFIED: that a bubbled event reaches this non-reactive ancestor.
            this._pressId = group.connect('button-press-event', (_actor, event) => this._onDesktopPress(event));
            this._releaseId = group.connect('button-release-event', (_actor, event) => this._onRelease(event));
        } else {
            console.warn('desktop-mouse-nav: no background group, the desktop rules are inactive');
        }

        // Overview and app grid: the capture handler exists only while the overview is open.
        // 'showing' starts it, 'hidden' (always emitted when the overview has closed) stops it.
        const overview = Main.overview;
        if (overview && typeof overview.connect === 'function') {
            this._showingId = overview.connect('showing', () => this._connectOverview());
            this._hiddenId = overview.connect('hidden', () => this._disconnectOverview());
            if (overview.visible)
                this._connectOverview();
        }
    }

    disable() {
        this._disconnectOverview();
        if (Main.overview) {
            if (this._showingId)
                Main.overview.disconnect(this._showingId);
            if (this._hiddenId)
                Main.overview.disconnect(this._hiddenId);
        }
        this._showingId = 0;
        this._hiddenId = 0;
        if (this._group) {
            try {
                this._group.disconnect(this._pressId);
                this._group.disconnect(this._releaseId);
            } catch (e) {
                // The group is already gone (Shell shutdown): nothing left to disconnect.
            }
        }
        this._group = null;
        this._pressId = 0;
        this._releaseId = 0;
        this._pressedButton = null;
    }

    // Capture phase on the overview's container (UNVERIFIED public member): it runs before
    // the overview's own children (window previews, the app grid), as the old stage handler
    // did, so a middle click on a window preview is ours, not the Shell's. Never connected twice.
    _connectOverview() {
        if (this._capturedId)
            return;
        const container = Main.layoutManager?.overviewGroup;
        if (!container || typeof container.connect !== 'function')
            return;
        this._overviewGroup = container;
        this._capturedId = container.connect('captured-event',
            (_actor, event) => this._onOverviewEvent(event));
    }

    _disconnectOverview() {
        if (this._capturedId && this._overviewGroup) {
            try {
                this._overviewGroup.disconnect(this._capturedId);
            } catch (e) {
                // The container is already gone: nothing left to disconnect.
            }
        }
        this._capturedId = 0;
        this._overviewGroup = null;
    }

    // Desktop press: ours only with the overview closed (it covers the desktop otherwise).
    _onDesktopPress(event) {
        const button = event.get_button();
        if (this._pressedButton === button)
            this._pressedButton = null;
        if (!isOurButton(button) || Main.sessionMode.isLocked ||
            Main.modalCount > 0 || Main.overview.visible || !isPlain(event.get_state(), IGNORED_STATE))
            return Clutter.EVENT_PROPAGATE;
        return this._run('desktop', button);
    }

    // Everything the capture handler sees except presses and releases of our buttons
    // returns at once.
    _onOverviewEvent(event) {
        const type = event.type();
        if (type !== Clutter.EventType.BUTTON_PRESS && type !== Clutter.EventType.BUTTON_RELEASE)
            return Clutter.EVENT_PROPAGATE;
        const button = event.get_button();
        if (!isOurButton(button))
            return Clutter.EVENT_PROPAGATE;
        if (type === Clutter.EventType.BUTTON_RELEASE)
            return this._onRelease(event);
        if (this._pressedButton === button)
            this._pressedButton = null;
        // The overview holds a modal grab, so modalCount is not checked here.
        if (!Main.overview.visible || Main.sessionMode.isLocked ||
            !isPlain(event.get_state(), IGNORED_STATE))
            return Clutter.EVENT_PROPAGATE;
        const grid = this._appGridShowing();
        if (grid === null)
            return Clutter.EVENT_PROPAGATE;
        return this._run(grid ? 'app-grid' : 'overview', button);
    }

    // Swallow the release only when the press was swallowed.
    _onRelease(event) {
        const button = event.get_button();
        if (this._pressedButton !== button)
            return Clutter.EVENT_PROPAGATE;
        this._pressedButton = null;
        return Clutter.EVENT_STOP;
    }

    // Runs the action of a button in a place; swallows the press only when it ran.
    _run(place, button) {
        const action = actionFor(place, button);
        if (action === null)
            return Clutter.EVENT_PROPAGATE;
        let ran = false;
        try {
            ran = this._runAction(action);
        } catch (e) {
            ran = false;
        }
        if (!ran)
            return Clutter.EVENT_PROPAGATE;
        this._pressedButton = button;
        return Clutter.EVENT_STOP;
    }

    _runAction(action) {
        switch (action) {
        case 'prev-workspace':
            return this._switchWorkspace(-1);
        case 'next-workspace':
            return this._switchWorkspace(1);
        case 'toggle-overview':
        case 'toggle-app-grid':
            return this._toggleOverview(action);
        case 'page-prev':
            return this._pageAppGrid(-1);
        case 'page-next':
            return this._pageAppGrid(1);
        default:
            return false;
        }
    }

    // UNVERIFIED: the dash's show-apps button as the state detector and switch (the Shell's
    // own Super+A route; it keeps `checked` in step with the app grid). Null when missing.
    _showAppsButton() {
        const button = Main.overview.dash?.showAppsButton;
        return button && 'checked' in button ? button : null;
    }

    // true: app grid showing, false: window picker, null: unknown (do nothing).
    _appGridShowing() {
        try {
            const button = this._showAppsButton();
            return button ? !!button.checked : null;
        } catch (e) {
            return null;
        }
    }

    // True when something was done. Every member is guarded: a missing one does nothing.
    _toggleOverview(action) {
        const visible = Main.overview.visible;
        const grid = visible ? this._appGridShowing() : false;
        if (grid === null)
            return false;
        const state = !visible ? 'hidden' : grid ? 'app-grid' : 'window-picker';
        switch (overviewTransition(action, state)) {
        case 'show':
            Main.overview.show();
            return true;
        case 'grid-on':
        case 'grid-off': {
            const button = this._showAppsButton();
            if (!button)
                return false;
            button.checked = overviewTransition(action, state) === 'grid-on';
            return true;
        }
        default:
            return false;
        }
    }

    // Pages the app grid; never wraps. UNVERIFIED private members: controls.appDisplay
    // (public getter), appDisplay._grid with currentPage and nPages, appDisplay.goToPage.
    _pageAppGrid(step) {
        const appDisplay = Main.overview.controls?.appDisplay;
        const grid = appDisplay?._grid;
        if (!appDisplay || !grid || typeof appDisplay.goToPage !== 'function')
            return false;
        const target = pageTarget(grid.currentPage, grid.nPages, step);
        if (target === null)
            return false;
        appDisplay.goToPage(target);
        return true;
    }

    _switchWorkspace(step) {
        const manager = global.workspace_manager;
        const index = workspaceTarget(manager.get_active_workspace_index(),
            manager.get_n_workspaces(), step);
        if (index === null)
            return false;
        manager.get_workspace_by_index(index).activate(global.get_current_time());
        return true;
    }
}
