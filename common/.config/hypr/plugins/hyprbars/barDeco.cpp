#include "barDeco.hpp"

#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/state/ViewQuery.hpp>
#include <hyprland/src/desktop/state/ViewState.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/state/LayerState.hpp>
#include <hyprland/src/desktop/state/ViewHitTester.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/desktop/view/LayerSurface.hpp>
#include <hyprland/src/helpers/MiscFunctions.hpp>
#include <hyprland/src/keybinds/Manager.hpp>
#include <hyprland/src/managers/SeatManager.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/config/ConfigManager.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/config/shared/animation/AnimationTree.hpp>
#include <hyprland/src/config/shared/parserUtils/ParserUtils.hpp>
#include <hyprland/src/config/supplementary/executor/Executor.hpp>
#include <hyprland/src/config/shared/actions/ConfigActions.hpp>
#include <hyprland/src/animation/AnimationManager.hpp>
#include <hyprland/src/protocols/LayerShell.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/pointer/cursor/CursorShapeOverrideController.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/config/lua/ConfigManager.hpp>
#include <hyprland/src/render/OpenGL.hpp>
#include <hyprland/src/state/MonitorState.hpp>
#include <hyprland/src/workspace/HLWorkspace.hpp>

#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>

#include "globals.hpp"
#include "BarPassElement.hpp"

#include <climits>
#include <vector>

using namespace Render::GL;

static CHyprColor configColor(Config::INTEGER color) {
    return CHyprColor{static_cast<uint64_t>(color)};
}

// Wayland cursor-shape name for a clickable control (Adwaita's hand; hand2 points here).
constexpr const char* CAPTION_BUTTON_CURSOR = "pointer";

// Dux (Material 3) window buttons morph their radius when pressed instead of
// scaling: a circle collapses into a rounded square over 200 ms on
// cubic-bezier(0.34, 0.8, 0.34, 1) - the "expressive effects" curve.
constexpr const char* BUTTON_PRESS_BEZIER   = "hyprbars-button-press";
constexpr float       BUTTON_PRESS_SPEED    = 2.F; // Hyprland speed unit = 100 ms
constexpr float       BUTTON_PRESS_ALPHA    = 0.12F;

void ensureButtonPressBezier() {
    if (!Animation::mgr())
        return;

    if (!Animation::mgr()->bezierExists(BUTTON_PRESS_BEZIER))
        Animation::mgr()->addBezierWithName(BUTTON_PRESS_BEZIER, Vector2D{0.34F, 0.8F}, Vector2D{0.34F, 1.F});
}

static SP<Hyprutils::Animation::SAnimationPropertyConfig> buttonPressAnimConfig() {
    ensureButtonPressBezier();

    static SP<Hyprutils::Animation::SAnimationPropertyConfig> config = [] {
        auto c              = makeShared<Hyprutils::Animation::SAnimationPropertyConfig>();
        c->overridden       = true;
        c->internalBezier   = BUTTON_PRESS_BEZIER;
        c->internalStyle    = "";
        c->internalSpeed    = BUTTON_PRESS_SPEED;
        c->internalEnabled  = 1;
        c->pValues          = c;
        c->pParentAnimation = c;
        return c;
    }();

    return config;
}

// Caption buttons in bar-local pixels. `barSize` is the bar in that space and
// `scale` turns the logical config sizes into it. Paint, click, and hover all
// use this, so the hit target is the rectangle that is drawn.
static std::vector<CBox> captionButtonBoxes(const Vector2D& barSize, float scale, const std::vector<size_t>& buttonIndices) {
    std::vector<CBox> boxes;
    if (scale <= 0.f || barSize.x <= 0 || barSize.y <= 0)
        return boxes;

    const float pad   = static_cast<float>(g_pGlobalState->config.barPadding->value()) * scale;
    const float gap   = static_cast<float>(g_pGlobalState->config.barButtonPadding->value()) * scale;
    const bool  right = g_pGlobalState->config.barButtonsAlignment->value() != "left";

    float offset = pad;
    float room   = static_cast<float>(barSize.x) - pad * 2.f;

    for (size_t idx : buttonIndices) {
        if (idx >= g_pGlobalState->buttons.size())
            continue;
        const auto& button = g_pGlobalState->buttons[idx];
        const float logicalW = (button.width > 0) ? button.width : button.size;
        const float logicalH = (button.height > 0) ? button.height : (button.width > 0 ? static_cast<float>(barSize.y) / scale : button.size);
        const float w        = logicalW * scale;
        const float h        = logicalH * scale;
        if (room < w + gap)
            break;

        const float x = right ? static_cast<float>(barSize.x) - offset - w : offset;
        const float y = (static_cast<float>(barSize.y) - h) / 2.f;
        boxes.emplace_back(x, y, w, h);

        offset += gap + w;
        room -= w + gap;
    }

    return boxes;
}

CHyprBar::CHyprBar(PHLWINDOW pWindow) : IHyprWindowDecoration(pWindow) {
    m_pWindow = pWindow;

    const auto PMONITOR         = pWindow->m_monitor.lock();
    PMONITOR->m_scheduledRecalc = true;

    // button events
    m_pMouseButtonCallback = Event::bus()->m_events.input.mouse.button.listen([&](IPointer::SButtonEvent e, Event::SCallbackInfo& info) { onMouseButton(info, e); });
    m_pTouchDownCallback   = Event::bus()->m_events.input.touch.down.listen([&](ITouch::SDownEvent e, Event::SCallbackInfo& info) { onTouchDown(info, e); });
    m_pTouchUpCallback     = Event::bus()->m_events.input.touch.up.listen([&](ITouch::SUpEvent e, Event::SCallbackInfo& info) { onTouchUp(info, e); });

    // move events
    m_pTouchMoveCallback = Event::bus()->m_events.input.touch.motion.listen([&](ITouch::SMotionEvent e, Event::SCallbackInfo& info) { onTouchMove(info, e); });
    m_pMouseMoveCallback = Event::bus()->m_events.input.mouse.move.listen([&](Vector2D c, Event::SCallbackInfo& info) { onMouseMove(c); });

    Animation::mgr()->createAnimation(configColor(g_pGlobalState->config.barColor->value()), m_cRealBarColor, Config::animationTree()->getAnimationPropertyConfig("border"),
                                      pWindow, AVARDAMAGE_NONE);
    m_cRealBarColor->setUpdateCallback([&](auto) { damageEntire(); });

    Animation::mgr()->createAnimation(0.F, m_fButtonPressAnim, buttonPressAnimConfig(), pWindow, AVARDAMAGE_NONE);
    m_fButtonPressAnim->setUpdateCallback([&](auto) { damageEntire(); });
}

CHyprBar::~CHyprBar() {
    if (m_bBorderHoverActive) {
        if (g_pEventLoopManager) {
            g_pEventLoopManager->doLater([]() {
                if (Pointer::Cursor::overrideController)
                    Pointer::Cursor::overrideController->unsetOverride(Pointer::Cursor::CURSOR_OVERRIDE_SPECIAL_ACTION);
            });
        }
        m_bBorderHoverActive = false;
    }
    std::erase(g_pGlobalState->bars, m_self);
}

SDecorationPositioningInfo CHyprBar::getPositioningInfo() {
    const auto                 HEIGHT     = g_pGlobalState->config.barHeight->value();
    const auto                 ENABLED    = g_pGlobalState->config.enabled->value();
    const auto                 PRECEDENCE = g_pGlobalState->config.barPrecedenceOverBorder->value();

    SDecorationPositioningInfo info;
    info.policy         = m_hidden ? DECORATION_POSITION_ABSOLUTE : DECORATION_POSITION_STICKY;
    info.edges          = DECORATION_EDGE_TOP;
    info.priority       = PRECEDENCE ? 10005 : 5000;
    info.reserved       = true;
    info.desiredExtents = {{0, m_hidden || !ENABLED ? 0 : HEIGHT}, {0, 0}};
    return info;
}

void CHyprBar::onPositioningReply(const SDecorationPositioningReply& reply) {
    if (reply.assignedGeometry.size() != m_bAssignedBox.size())
        m_bWindowSizeChanged = true;

    m_bAssignedBox = reply.assignedGeometry;
}

std::string CHyprBar::getDisplayName() {
    return "Hyprbar";
}

// Ignore bar interaction while a native pointer constraint (locked/confined
// pointer, e.g. a Wayland game) is active or another window holds stay_focused
// (forceFocus). Hyprland's CInputManager::mouseMoveUnified emits
// input.mouse.move and caches m_lastCursorPosFloored BEFORE
// m_pointerConstraints.apply() warps the pointer back, which can strand the
// internal cursor 1px across a monitor seam on consecutive identical steps.
// Because hyprbars hooks input.mouse.button / input.mouse.move before
// CInputManager::processMouseDownNormal's !isConstrained() guard, bailing out
// here prevents a stray bar click, bar-border resize, or cursor-shape override
// on an adjacent monitor from stealing focus out of a constrained window.
static bool inputBlockedByFocusOrConstraint(const PHLWINDOW& self) {
    if (g_pInputManager->isConstrained())
        return true;

    if (const auto FORCED = Desktop::viewState()->query().forceFocus().runWindow(); FORCED && FORCED != self)
        return true;

    return false;
}

bool CHyprBar::inputIsValid() {
    if (m_hidden)
        return false;

    if (inputBlockedByFocusOrConstraint(m_pWindow.lock()))
        return false;

    if (g_pSeatManager->m_seatGrab && !g_pSeatManager->m_seatGrab->accepts(m_pWindow->wlSurface()->resource()))
        return false;

    const auto MOUSE    = g_pInputManager->getMouseCoordsInternal();
    auto       PMONITOR = Desktop::focusState()->monitor();

    if (!PMONITOR)
        return false;

    // Same occlusion rule as hover: never act through a covering float/layer.
    if (cursorOccludedByOverlay(MOUSE))
        return false;

    Desktop::CViewHitTester hitTester{*Desktop::viewState()};

    const auto              WINDOWATCURSOR = hitTester.windowAt(MOUSE, Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS | Desktop::View::ALLOW_FLOATING);

    auto                    focusState = Desktop::focusState();
    auto                    window     = focusState->window();

    if (WINDOWATCURSOR != m_pWindow && m_pWindow != window)
        return false;

    PHLLS    foundSurface = nullptr;
    Vector2D surfaceCoords;

    // Check Top Layer
    hitTester.layerSurfaceAt(MOUSE, &PMONITOR->m_layerSurfaceLayers[ZWLR_LAYER_SHELL_V1_LAYER_TOP], &surfaceCoords, &foundSurface);
    if (foundSurface)
        return false;

    // Check Overlay Layer
    hitTester.layerSurfaceAt(MOUSE, &PMONITOR->m_layerSurfaceLayers[ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY], &surfaceCoords, &foundSurface);
    if (foundSurface)
        return false;

    return true;
}

void CHyprBar::onMouseButton(Event::SCallbackInfo& info, IPointer::SButtonEvent e) {
    if (e.state != WL_POINTER_BUTTON_STATE_PRESSED) {
        if (m_iPressedButton >= 0 || m_bCancelledDown || m_bDraggingThis || m_bResizingThis || inputIsValid())
            handleUpEvent(info);
        return;
    }

    if (!inputIsValid())
        return;

    handleDownEvent(info, std::nullopt);
}

void CHyprBar::onTouchDown(Event::SCallbackInfo& info, ITouch::SDownEvent e) {
    // Don't do anything if you're already grabbed a window with another finger
    if (!inputIsValid() || e.touchID != 0)
        return;

    handleDownEvent(info, e);
}

void CHyprBar::onTouchUp(Event::SCallbackInfo& info, ITouch::SUpEvent e) {
    if (!m_bTouchEv || e.touchID != m_touchId)
        return;

    handleUpEvent(info);
}

int CHyprBar::buttonIndexAt(const Vector2D& COORDS) {
    const auto bar   = assignedBoxGlobal();
    const auto vis   = visibleButtons();
    const auto boxes = captionButtonBoxes(Vector2D{(int)bar.w, (int)bar.h}, 1.f, vis);
    const bool right = g_pGlobalState->config.barButtonsAlignment->value() != "left";

    for (size_t i = 0; i < boxes.size(); ++i) {
        const auto& b = boxes[i];

        // Corner button (Fitts's Law): extend hit target to the window's outer edge and top/bottom of bar
        if (right && i == 0) {
            if (COORDS.x >= b.x && COORDS.x <= bar.w && COORDS.y >= 0 && COORDS.y <= bar.h)
                return (int)vis[0];
        } else if (!right && i == 0) {
            if (COORDS.x >= 0 && COORDS.x <= b.x + b.w && COORDS.y >= 0 && COORDS.y <= bar.h)
                return (int)vis[0];
        }

        if (VECINRECT(COORDS, b.x, b.y, b.x + b.w, b.y + b.h))
            return (int)vis[i];
    }
    return -1;
}

bool CHyprBar::isOverButton(const Vector2D& COORDS) {
    return buttonIndexAt(COORDS) >= 0;
}

bool CHyprBar::isWindowMaximized() {
    if (!validMapped(m_pWindow))
        return false;
    const auto PWIN = m_pWindow.lock();
    if (!PWIN)
        return false;

    if (Fullscreen::controller()->isFullscreen(PWIN))
        return true;

    if (PWIN->isFloating() && PWIN->presentation().borderSize() <= 0)
        return true;

    const auto PMONITOR = PWIN->m_monitor.lock();
    if (PMONITOR) {
        const auto WINPOS  = PWIN->position(Desktop::View::IGeometric::GEOMETRIC_GOAL);
        const auto WINSIZE = PWIN->size(Desktop::View::IGeometric::GEOMETRIC_GOAL);
        const auto monBox  = PMONITOR->logicalBox();
        if (std::abs(WINPOS.x - monBox.x) <= 4 && std::abs(WINSIZE.x - monBox.w) <= 4) {
            if (std::abs(WINPOS.y - monBox.y) <= 35)
                return true;
        }
    }

    return false;
}

bool CHyprBar::isMaximizeButtonVisible() {
    if (!validMapped(m_pWindow))
        return true;
    const auto PWIN = m_pWindow.lock();
    if (!PWIN)
        return true;
    if (PWIN->isFloating())
        return true;
    const auto PWORKSPACE = PWIN->m_workspace;
    if (PWORKSPACE && PWORKSPACE->getWindowCount(true) <= 1)
        return false;
    return true;
}

std::vector<size_t> CHyprBar::visibleButtons() {
    std::vector<size_t> indices;
    const bool showMax = isMaximizeButtonVisible();
    for (size_t i = 0; i < g_pGlobalState->buttons.size(); ++i) {
        const auto& b = g_pGlobalState->buttons[i];
        const bool isMax = (b.cmd == "fullscreen" || b.cmd == "maximize" || b.cmd.find("fullscreen") != std::string::npos);
        if (isMax && !showMax)
            continue;
        indices.push_back(i);
    }
    return indices;
}

void CHyprBar::toggleMaximize() {
    const auto PWIN = m_pWindow.lock();
    if (!PWIN)
        return;

    Desktop::focusState()->fullWindowFocus(PWIN, Desktop::FOCUS_REASON_CLICK);

    auto luaMgr = dynamicPointerCast<Config::Lua::CConfigManager>(WP<Config::IConfigManager>(Config::mgr()));
    if (luaMgr) {
        luaMgr->eval("hl.dispatch(hl.dsp.window.fullscreen({ mode = 'maximized', action = 'toggle' }))");
        return;
    }

    (void)Config::Actions::fullscreenWindow(Fullscreen::FSMODE_MAXIMIZED, true, PWIN);
}

std::optional<Layout::eRectCorner> CHyprBar::getResizeCorner(const Vector2D& mouseCoords) {
    if (!validMapped(m_pWindow) || m_hidden)
        return std::nullopt;

    const auto PWIN = m_pWindow.lock();
    if (!PWIN)
        return std::nullopt;

    if (isWindowMaximized())
        return std::nullopt;

    static auto PRESIZEONBORDER   = CConfigValue<Config::INTEGER>("general:resize_on_border");
    static auto PBORDERSIZE       = CConfigValue<Config::INTEGER>("general:border_size");
    static auto PBORDERGRABEXTEND = CConfigValue<Config::INTEGER>("general:extend_border_grab_area");

    if (!*PRESIZEONBORDER)
        return std::nullopt;

    const int BORDERSIZE   = PWIN->presentation().borderSize();
    if (BORDERSIZE <= 0)
        return std::nullopt;

    const int GRAB_EXTEND  = *PBORDERGRABEXTEND;
    const int BORDER_GRAB  = BORDERSIZE + GRAB_EXTEND;
    const int ROUNDING     = PWIN->presentation().rounding();
    const int CORNER       = std::max(ROUNDING + BORDERSIZE + 10, 20);
    const int HEIGHT       = g_pGlobalState->config.barHeight->value();

    const CBox barBox = assignedBoxGlobal();
    if (barBox.w <= 0 || barBox.h <= 0)
        return std::nullopt;

    const Vector2D COORDS   = mouseCoords - barBox.pos();
    const int      TOP_ZONE = std::max((int)BORDERSIZE, 4);

    // Outside the extended grab zone around the bar
    if (COORDS.x < -BORDER_GRAB || COORDS.x > barBox.w + BORDER_GRAB ||
        COORDS.y < -BORDER_GRAB || COORDS.y > HEIGHT + BORDER_GRAB)
        return std::nullopt;

    // Caption button priority: if within bar height and below TOP_ZONE, buttons take precedence
    if (COORDS.y >= TOP_ZONE && COORDS.y < HEIGHT && COORDS.x >= 0 && COORDS.x <= barBox.w) {
        if (isOverButton(COORDS))
            return std::nullopt;
    }

    // Top edge & top corners (above the bar in the grab area and along the top border strip)
    if (COORDS.y < TOP_ZONE) {
        if (COORDS.x < CORNER)
            return Layout::CORNER_TOPLEFT;
        if (COORDS.x > barBox.w - CORNER)
            return Layout::CORNER_TOPRIGHT;
        return Layout::CORNER_TOP;
    }

    // Left edge of the bar
    if (COORDS.x < TOP_ZONE) {
        if (COORDS.y < CORNER)
            return Layout::CORNER_TOPLEFT;
        return Layout::CORNER_LEFT;
    }

    // Right edge of the bar
    if (COORDS.x > barBox.w - TOP_ZONE) {
        if (COORDS.y < CORNER)
            return Layout::CORNER_TOPRIGHT;
        return Layout::CORNER_RIGHT;
    }

    return std::nullopt;
}

void CHyprBar::setSpecialCursor(const std::string& shape) {
    if (m_szCurrentCursorOverride == shape)
        return;
    Pointer::Cursor::overrideController->setOverride(shape, Pointer::Cursor::CURSOR_OVERRIDE_SPECIAL_ACTION);
    m_szCurrentCursorOverride = shape;
    m_bBorderHoverActive      = true;
}

void CHyprBar::clearSpecialCursor() {
    if (!m_bBorderHoverActive)
        return;
    Pointer::Cursor::overrideController->unsetOverride(Pointer::Cursor::CURSOR_OVERRIDE_SPECIAL_ACTION);
    m_szCurrentCursorOverride.clear();
    m_bBorderHoverActive = false;
}

bool CHyprBar::anyButtonHovered() const {
    for (const auto& bar : g_pGlobalState->bars) {
        if (bar && bar->m_iButtonHoverState)
            return true;
    }
    return false;
}

void CHyprBar::onMouseMove(Vector2D coords) {
    // Hover fill is stored in m_iButtonHoverState and only painted on damage.
    // Do this on every move, including maximized windows (border_size 0 counts
    // as maximized here). Gating on iconOnHover left hover stuck until some
    // other redraw happened.
    damageOnButtonHover();

    if (inputBlockedByFocusOrConstraint(m_pWindow.lock())) {
        clearSpecialCursor();
        return;
    }

    if (m_bDragPending && !m_bTouchEv && validMapped(m_pWindow) && m_touchId == 0) {
        m_bDragPending = false;
        handleMovement();
        return;
    }

    // An active drag owns the cursor. Drop ours so we don't hold the slot.
    if (g_layoutManager && g_layoutManager->dragController() && g_layoutManager->dragController()->target()) {
        clearSpecialCursor();
        return;
    }

    // Same box as the highlight. A maximized window has no resize border, but
    // the caption button is still a button.
    if (m_iButtonHoverState != 0) {
        setSpecialCursor(CAPTION_BUTTON_CURSOR);
        return;
    }

    // The shape is global. Another bar's button may already own it; clearing
    // here would put the arrow back on top of that button.
    if (anyButtonHovered())
        return;

    if (!validMapped(m_pWindow) || isWindowMaximized()) {
        clearSpecialCursor();
        return;
    }

    // Hit test: only the window under cursor should display border hover
    Desktop::CViewHitTester hitTester{*Desktop::viewState()};
    const auto              WINDOWATCURSOR = hitTester.windowAt(coords, Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS | Desktop::View::ALLOW_FLOATING);

    if (WINDOWATCURSOR != m_pWindow) {
        clearSpecialCursor();
        return;
    }

    const auto resizeCorner = getResizeCorner(coords);
    static auto PHOVERICON  = CConfigValue<Config::INTEGER>("general:hover_icon_on_border");
    if (resizeCorner.has_value() && *PHOVERICON) {
        std::string shape = "top_side";
        if (*resizeCorner == Layout::CORNER_TOPLEFT)
            shape = "top_left_corner";
        else if (*resizeCorner == Layout::CORNER_TOPRIGHT)
            shape = "top_right_corner";
        else if (*resizeCorner == Layout::CORNER_LEFT)
            shape = "left_side";
        else if (*resizeCorner == Layout::CORNER_RIGHT)
            shape = "right_side";

        setSpecialCursor(shape);
    } else
        clearSpecialCursor();
}

void CHyprBar::onTouchMove(Event::SCallbackInfo& info, ITouch::SMotionEvent e) {
    if (!m_bDragPending || !m_bTouchEv || !validMapped(m_pWindow) || e.touchID != m_touchId)
        return;

    auto PMONITOR     = m_pWindow->m_monitor.lock();
    PMONITOR          = PMONITOR ? PMONITOR : Desktop::focusState()->monitor();
    const auto COORDS = Vector2D(PMONITOR->m_position.x + e.pos.x * PMONITOR->m_size.x, PMONITOR->m_position.y + e.pos.y * PMONITOR->m_size.y);

    if (!m_bDraggingThis) {
        // Initial setup for dragging a window.
        const auto PWIN = m_pWindow.lock();
        (void)Config::Actions::floatWindow(Config::Actions::eTogglableAction::TOGGLE_ACTION_ENABLE, PWIN);
        if (PWIN && PMONITOR)
            (void)Config::Actions::resize(Vector2D{PMONITOR->m_size.x / 2.0, PMONITOR->m_size.y / 2.0}, false, PWIN);
        // pin it so you can change workspaces while dragging a window
        (void)Config::Actions::pinWindow(Config::Actions::eTogglableAction::TOGGLE_ACTION_ENABLE, PWIN);
    }
    (void)Config::Actions::move(Vector2D{COORDS.x - (assignedBoxGlobal().w / 2), COORDS.y}, false, m_pWindow.lock());
    m_bDraggingThis = true;
}

void CHyprBar::handleDownEvent(Event::SCallbackInfo& info, std::optional<ITouch::SDownEvent> touchEvent) {
    m_bTouchEv = touchEvent.has_value();
    if (m_bTouchEv)
        m_touchId = touchEvent.value().touchID;

    const auto PWINDOW = m_pWindow.lock();
    if (!PWINDOW)
        return;

    // Check border resize first (mouse only, not touch)
    if (!m_bTouchEv) {
        const auto mousePos     = g_pInputManager->getMouseCoordsInternal();
        const auto resizeCorner = getResizeCorner(mousePos);
        if (resizeCorner.has_value()) {
            if (Desktop::focusState()->window() != PWINDOW)
                Desktop::focusState()->fullWindowFocus(PWINDOW, Desktop::FOCUS_REASON_CLICK);

            if (PWINDOW->isFloating())
                Desktop::windowState()->raise(PWINDOW);

            info.cancelled   = true;
            m_bCancelledDown = true;
            m_bResizingThis  = true;
            m_bDragPending   = false;
            m_bDraggingThis  = false;

            g_layoutManager->beginDragTarget(PWINDOW->layoutTarget(), MBIND_RESIZE, *resizeCorner);
            LOG(Log::DEBUG, "[hyprbars] Border resize initiated on {:x} with corner {}", (uintptr_t)PWINDOW.get(), (int)*resizeCorner);
            return;
        }
    }

    auto COORDS = cursorRelativeToBar();
    if (m_bTouchEv) {
        ITouch::SDownEvent e        = touchEvent.value();
        PHLMONITOR         PMONITOR = nullptr;
        for (auto& m : State::monitorState()->monitors()) {
            if (m->m_name == (!e.device->m_boundOutput.empty() ? e.device->m_boundOutput : "")) {
                PMONITOR = m;
                break;
            }
        }
        PMONITOR = PMONITOR ? PMONITOR : Desktop::focusState()->monitor();
        COORDS   = Vector2D(PMONITOR->m_position.x + e.pos.x * PMONITOR->m_size.x, PMONITOR->m_position.y + e.pos.y * PMONITOR->m_size.y) - assignedBoxGlobal().pos();
    }

    const auto HEIGHT          = g_pGlobalState->config.barHeight->value();
    const auto ON_DOUBLE_CLICK = g_pGlobalState->config.onDoubleClick->value();

    if (!VECINRECT(COORDS, 0, 0, assignedBoxGlobal().w, HEIGHT - 1)) {

        if (m_bDraggingThis) {
            if (m_bTouchEv)
                (void)Config::Actions::floatWindow(Config::Actions::eTogglableAction::TOGGLE_ACTION_DISABLE, PWINDOW);
            (void)Config::Actions::mouse("0movewindow");
            LOG(Log::DEBUG, "[hyprbars] Dragging ended on {:x}", (uintptr_t)PWINDOW.get());
        }

        m_bDraggingThis  = false;
        m_bDragPending   = false;
        m_bTouchEv       = false;
        m_iPressedButton = -1;
        return;
    }

    if (Desktop::focusState()->window() != PWINDOW)
        Desktop::focusState()->fullWindowFocus(PWINDOW, Desktop::FOCUS_REASON_CLICK);

    if (PWINDOW->isFloating())
        Desktop::windowState()->raise(PWINDOW);

    info.cancelled   = true;
    m_bCancelledDown = true;

    // Caption buttons fire on release, like Windows. Press only arms the
    // button; dragging the titlebar must not start from a button hit.
    m_iPressedButton = buttonIndexAt(COORDS);
    if (m_iPressedButton >= 0) {
        m_bDragPending = false;
        animateButtonPress(m_iPressedButton, true);
        return;
    }

    if (!ON_DOUBLE_CLICK.empty() &&
        std::chrono::duration_cast<std::chrono::milliseconds>(Time::steadyNow() - m_lastMouseDown).count() < 400 /* Arbitrary delay I found suitable */) {
        if (ON_DOUBLE_CLICK == "hyprctl dispatch fullscreen 1" || ON_DOUBLE_CLICK == "fullscreen 1" || ON_DOUBLE_CLICK == "maximize") {
            toggleMaximize();
        } else {
            Config::Supplementary::executor()->spawn(ON_DOUBLE_CLICK);
        }
        m_bDragPending = false;
    } else {
        m_lastMouseDown = Time::steadyNow();
        m_bDragPending  = true;
    }
}

void CHyprBar::handleUpEvent(Event::SCallbackInfo& info) {
    if (m_bResizingThis) {
        g_layoutManager->endDragTarget();
        m_bResizingThis = false;
        if (m_bBorderHoverActive) {
            Pointer::Cursor::overrideController->unsetOverride(Pointer::Cursor::CURSOR_OVERRIDE_SPECIAL_ACTION);
            m_szCurrentCursorOverride.clear();
            m_bBorderHoverActive = false;
        }
        LOG(Log::DEBUG, "[hyprbars] Border resize ended on {:x}", (uintptr_t)m_pWindow.lock().get());
    }

    if (m_iPressedButton >= 0) {
        const int idx = buttonIndexAt(cursorRelativeToBar());
        if (idx == m_iPressedButton)
            executeButton(idx);
        animateButtonPress(m_iPressedButton, false);
        m_iPressedButton = -1;
    }

    if (m_bDraggingThis) {
        (void)g_layoutManager->endDragTarget();
        m_bDraggingThis = false;
        if (m_bTouchEv)
            (void)Config::Actions::floatWindow(Config::Actions::eTogglableAction::TOGGLE_ACTION_DISABLE);

        LOG(Log::DEBUG, "[hyprbars] Dragging ended on {:x}", (uintptr_t)m_pWindow.lock().get());
    }

    if (m_bCancelledDown)
        info.cancelled = true;

    m_bCancelledDown = false;
    m_bDragPending   = false;
    m_bTouchEv       = false;
    m_touchId        = 0;
    m_iPressedButton = -1;
}

void CHyprBar::handleMovement() {
    const auto PWIN = m_pWindow.lock();
    if (PWIN)
        g_layoutManager->beginDragTarget(PWIN->layoutTarget(), MBIND_MOVE);
    m_bDraggingThis = true;
    LOG(Log::DEBUG, "[hyprbars] Dragging initiated on {:x}", (uintptr_t)m_pWindow.lock().get());
    return;
}

bool CHyprBar::executeButton(int index) {
    if (index < 0 || index >= (int)g_pGlobalState->buttons.size())
        return false;

    const auto PWIN = m_pWindow.lock();
    auto&      b    = g_pGlobalState->buttons[index];

    if (b.cmd == "close" || b.cmd.find("killactive") != std::string::npos || b.cmd.find("close") != std::string::npos) {
        if (PWIN)
            PWIN->sendClose();
        return true;
    }

    if (b.cmd == "fullscreen" || b.cmd == "maximize" || b.cmd.find("fullscreen") != std::string::npos) {
        toggleMaximize();
        return true;
    }

    if (b.cmd == "togglefloating" || b.cmd == "minimize" || b.cmd.find("togglefloating") != std::string::npos) {
        if (PWIN) {
            Desktop::focusState()->fullWindowFocus(PWIN, Desktop::FOCUS_REASON_CLICK);
            (void)Config::Actions::floatWindow(Config::Actions::eTogglableAction::TOGGLE_ACTION_TOGGLE, PWIN);
        }
        return true;
    }

    const auto RESULT = HyprlandAPI::invokeHyprctlCommand("dispatch", b.cmd);
    if (!RESULT.starts_with("ok"))
        Config::Supplementary::executor()->spawn(b.cmd);
    return true;
}

void CHyprBar::renderBarTitle(const Vector2D& bufferSize, const float scale) {
    const auto COLORVAL         = g_pGlobalState->config.textColor->value();
    const auto SIZE             = g_pGlobalState->config.barTextSize->value();
    const auto WEIGHT           = g_pGlobalState->config.barTextWeight->value();
    const auto FONT             = g_pGlobalState->config.barTextFont->value();
    const auto ALIGN            = g_pGlobalState->config.barTextAlign->value();
    const auto BARPADDING       = g_pGlobalState->config.barPadding->value();
    const auto BARBUTTONPADDING = g_pGlobalState->config.barButtonPadding->value();

    const auto vis = visibleButtons();
    float      buttonSizes = BARBUTTONPADDING;
    for (size_t idx : vis) {
        if (idx >= g_pGlobalState->buttons.size())
            continue;
        auto& b = g_pGlobalState->buttons[idx];
        const float bWidth = (b.width > 0) ? b.width : b.size;
        buttonSizes += bWidth + BARBUTTONPADDING;
    }

    const auto TITLEPADDING     = g_pGlobalState->config.barTitlePadding->value();
    const auto effectiveTitlePad = (TITLEPADDING >= 0 ? TITLEPADDING : (BARPADDING > 0 ? BARPADDING : 14));
    const int  scaledSize        = std::round(SIZE * scale);
    const auto scaledButtonsSize = buttonSizes * scale;
    const auto scaledBarPadding  = BARPADDING * scale;
    const auto scaledTitlePadding= effectiveTitlePad * scale;
    const int  paddingTotal      = scaledTitlePadding + scaledBarPadding + scaledButtonsSize + (ALIGN != "left" ? scaledButtonsSize : 0);
    const int  maxWidth          = std::clamp(static_cast<int>(bufferSize.x - paddingTotal), 0, INT_MAX);

    if (m_szLastTitle.empty() || maxWidth < 1) {
        m_pTextTex = nullptr;
        return;
    }

    const CHyprColor COLOR = m_bForcedTitleColor.value_or(configColor(COLORVAL));
    m_pTextTex             = g_pHyprRenderer->renderText(m_szLastTitle, COLOR, scaledSize, false, FONT, maxWidth, WEIGHT.m_value);
}

void CHyprBar::renderBarButtons(Render::CRenderContext& ctx, CBox* barBox, const float scale, const float a, const CBox& chromeBox, int chromeRound, float chromeRoundPower, const CBox& barClip) {
    const auto INACTIVECOLOR    = g_pGlobalState->config.inactiveButtonColor->value();
    const auto vis              = visibleButtons();
    const auto boxes            = captionButtonBoxes(Vector2D{barBox->w, barBox->h}, scale, vis);
    const bool INVALIDATEICONS = m_bButtonsDirty || m_bWindowSizeChanged;

    for (size_t i = 0; i < boxes.size(); ++i) {
        const size_t realIdx = vis[i];
        auto&       button = g_pGlobalState->buttons[realIdx];
        const float bWidth  = boxes[i].w;
        const float bHeight = boxes[i].h;

        auto color = button.bgcol;
        bool hovered = (m_iButtonHoverState & (1 << realIdx)) != 0;

        // Dux morphs the button on press and fades a 12% state layer of the
        // icon colour on top; mirror both, driven by the shared 0..1 value.
        const float pressProgress =
            ((int)realIdx == m_iPressAnimButton && button.press_round >= 0 && m_fButtonPressAnim) ? m_fButtonPressAnim->value() : 0.F;

        if (button.bgcol.a <= 0.01f) {
            if (hovered) {
                if (realIdx == 0 || button.cmd.find("killactive") != std::string::npos || button.cmd == "close")
                    color = CHyprColor(0.91f, 0.07f, 0.14f, 0.95f);
                else
                    color = CHyprColor(1.0f, 1.0f, 1.0f, 0.14f);
            } else {
                color = CHyprColor(0.0f, 0.0f, 0.0f, 0.0f);
            }
        } else if (hovered) {
            color.r = std::min(1.0f, static_cast<float>(color.r * 1.3f + 0.1f));
            color.g = std::min(1.0f, static_cast<float>(color.g * 1.3f + 0.1f));
            color.b = std::min(1.0f, static_cast<float>(color.b * 1.3f + 0.1f));
        } else if (INACTIVECOLOR > 0) {
            color = m_bWindowHasFocus ? color : configColor(INACTIVECOLOR);
            if (INVALIDATEICONS && button.userfg) {
                if (button.iconTex)
                    button.iconTex = nullptr;
                if (button.iconTexMaximized)
                    button.iconTexMaximized = nullptr;
            }
        }

        if (pressProgress > 0.001F) {
            const CHyprColor STATE = button.userfg ? button.fgcol : CHyprColor(1.0F, 1.0F, 1.0F, 1.0F);
            const float      k     = BUTTON_PRESS_ALPHA * pressProgress;
            color.r                = static_cast<float>(color.r) * (1.F - k) + static_cast<float>(STATE.r) * k;
            color.g                = static_cast<float>(color.g) * (1.F - k) + static_cast<float>(STATE.g) * k;
            color.b                = static_cast<float>(color.b) * (1.F - k) + static_cast<float>(STATE.b) * k;
        }

        color.a *= a;

        CBox buttonBox = boxes[i];
        buttonBox.translate(Vector2D{barBox->x, barBox->y});
        buttonBox.round();

        if (color.a > 0.001f) {
            if (button.round > 0) {
                float restRadius = (button.round >= 50) ? std::min(bWidth, bHeight) / 2.F : static_cast<float>(button.round) * scale;
                float roundRadius = restRadius;
                if (pressProgress > 0.F) {
                    const float pressedRadius = (button.press_round >= 50) ? std::min(bWidth, bHeight) / 2.F : static_cast<float>(button.press_round) * scale;
                    roundRadius += (pressedRadius - roundRadius) * pressProgress;
                }
                auto&      clipBox   = ctx.m_data.clipBox;
                const CBox savedClip = clipBox;
                if (!barClip.empty())
                    clipBox = savedClip.empty() ? barClip : savedClip.intersection(barClip);
                g_pHyprOpenGL->renderRect(ctx, buttonBox, color, {.round = static_cast<int>(std::lround(roundRadius)), .roundingPower = 2.F});
                clipBox = savedClip;
            } else {
                // renderRect ignores GL scissor and clips via clipBox. Fill the
                // bar's rounded chrome, clipped to this button, so the close hover
                // follows the window corner instead of a square (or the whole bar).
                auto&      clipBox   = ctx.m_data.clipBox;
                const CBox savedClip = clipBox;
                CBox       clip      = buttonBox;
                if (!barClip.empty())
                    clip = clip.intersection(barClip);
                if (!savedClip.empty())
                    clip = clip.intersection(savedClip);
                clipBox = clip;
                g_pHyprOpenGL->renderRect(ctx, chromeBox, color, {.round = chromeRound, .roundingPower = chromeRoundPower});
                clipBox = savedClip;
            }
        }
    }
}

void CHyprBar::renderBarButtonsText(Render::CRenderContext& ctx, CBox* barBox, const float scale, const float a) {
    const auto ICONONHOVER = g_pGlobalState->config.iconOnHover->value();
    const auto vis         = visibleButtons();
    const auto boxes       = captionButtonBoxes(Vector2D{barBox->w, barBox->h}, scale, vis);
    const bool maximized   = isWindowMaximized();

    for (size_t i = 0; i < boxes.size(); ++i) {
        const size_t realIdx = vis[i];
        auto& button = g_pGlobalState->buttons[realIdx];

        const bool         useMaximized = maximized && !button.icon_maximized.empty();
        auto&              targetTex    = useMaximized ? button.iconTexMaximized : button.iconTex;
        const std::string& targetIcon   = useMaximized ? button.icon_maximized : button.icon;

        if ((!targetTex || targetTex->m_texID == 0) && !targetIcon.empty()) {
            auto fgcol = button.userfg ? button.fgcol : (button.bgcol.r + button.bgcol.g + button.bgcol.b < 1) ? CHyprColor(0xFFFFFFFF) : CHyprColor(0xFF000000);

            const std::string fontName = button.font.empty() ? "lucide" : button.font;
            const int targetFontSize = (button.icon_size > 0) ?
                std::round(button.icon_size * scale) :
                std::round(std::max(14.0f, button.size * 0.9f) * scale);

            targetTex = g_pHyprRenderer->renderText(targetIcon, fgcol, targetFontSize, false, fontName, 0);
        }

        if (!targetTex || targetTex->m_texID == 0)
            continue;

        const auto&  box        = boxes[i];
        const double btnCenterX = barBox->x + box.x + box.w / 2.0;
        const double btnCenterY = barBox->y + box.y + box.h / 2.0;
        const double iconX      = std::round(btnCenterX - targetTex->m_size.x / 2.0);
        const double iconY      = std::round(btnCenterY - targetTex->m_size.y / 2.0);
        CBox       pos          = {iconX, iconY, (double)targetTex->m_size.x, (double)targetTex->m_size.y};
        pos.round();

        if (!ICONONHOVER || (ICONONHOVER && m_iButtonHoverState > 0))
            g_pHyprOpenGL->renderTexture(ctx, targetTex, pos, {.a = a});
    }
}

void CHyprBar::draw(Render::CRenderContext& ctx, PHLMONITOR pMonitor, const float& a, const Render::SWindowRenderPresentation& presentation) {
    const auto ENABLED = g_pGlobalState->config.enabled->value();

    if (m_bLastEnabledState != ENABLED) {
        m_bLastEnabledState = ENABLED;
        g_pDecorationPositioner->repositionDeco(this);
    }

    if (m_hidden || !validMapped(m_pWindow) || !ENABLED)
        return;

    const auto PWINDOW = m_pWindow.lock();

    if (!PWINDOW->m_ruleApplicator->decorate().valueOrDefault())
        return;

    auto data = CBarPassElement::SBarData{this, a};
    Render::IHyprRenderer::addPassElement(ctx, makeUnique<CBarPassElement>(data));
}

void CHyprBar::renderPass(Render::CRenderContext& ctx, PHLMONITOR pMonitor, const float& a) {
    const auto  PWINDOW = m_pWindow.lock();

    static auto PENABLEBLURGLOBAL = CConfigValue<Config::BOOL>("decoration:blur:enabled");
    const auto  BARCOLOR          = g_pGlobalState->config.barColor->value();
    const auto  HEIGHT            = g_pGlobalState->config.barHeight->value();
    const auto  PRECEDENCE        = g_pGlobalState->config.barPrecedenceOverBorder->value();
    const auto  ALIGNBUTTONS      = g_pGlobalState->config.barButtonsAlignment->value();
    const auto  ENABLETITLE       = g_pGlobalState->config.barTitleEnabled->value();
    const auto  ENABLEBLUR        = g_pGlobalState->config.barBlur->value();
    const auto  INACTIVECOLOR     = g_pGlobalState->config.inactiveButtonColor->value();

    if (INACTIVECOLOR > 0) {
        bool currentWindowFocus = PWINDOW == Desktop::focusState()->window();
        if (currentWindowFocus != m_bWindowHasFocus) {
            m_bWindowHasFocus = currentWindowFocus;
            m_bButtonsDirty   = true;
        }
    }

    const CHyprColor DEST_COLOR = m_bForcedBarColor.value_or(configColor(BARCOLOR));
    if (DEST_COLOR != m_cRealBarColor->goal())
        *m_cRealBarColor = DEST_COLOR;

    const float OPACITY     = std::clamp(static_cast<float>(g_pGlobalState->config.barOpacity->value()), 0.0F, 1.0F);
    CHyprColor  color       = m_cRealBarColor->value();
    color.a                 *= a * OPACITY;
    const bool BUTTONSRIGHT = ALIGNBUTTONS != "left";
    const bool hyprBlur     = ENABLEBLUR && *PENABLEBLURGLOBAL;
    const bool SHOULDBLUR   = hyprBlur && color.a < 1.F;
    if (!hyprBlur)
        color.a = a * OPACITY;

    if (HEIGHT < 1) {
        m_iLastHeight = HEIGHT;
        return;
    }

    const auto PWORKSPACE      = PWINDOW->m_workspace;
    const auto WORKSPACEOFFSET = PWORKSPACE && !(PWINDOW->m_state & Desktop::View::WINDOW_STATE_PINNED) ? PWORKSPACE->m_renderOffset->value() : Vector2D();

    const auto ROUNDING = PWINDOW->presentation().rounding() + (PRECEDENCE ? 0 : PWINDOW->presentation().borderSize());

    const auto scaledRounding = ROUNDING > 0 ? ROUNDING * pMonitor->m_scale - 2 /* idk why but otherwise it looks bad due to the gaps */ : 0;

    m_seExtents = {{0, HEIGHT}, {}};

    const auto DECOBOX = assignedBoxGlobal();

    const auto BARBUF = DECOBOX.size() * pMonitor->m_scale;

    CBox       titleBarBox = {DECOBOX.x - pMonitor->m_position.x, DECOBOX.y - pMonitor->m_position.y, DECOBOX.w,
                              DECOBOX.h + ROUNDING * 3 /* to fill the bottom cuz we can't disable rounding there */};

    titleBarBox.translate(PWINDOW->presentation().floatingOffset()).scale(pMonitor->m_scale).round();

    if (titleBarBox.w < 1 || titleBarBox.h < 1)
        return;

    // Hardware clip strictly to the bar area so bottom rounded corners and background never bleed into the window
    CBox barClipBox = {DECOBOX.x - pMonitor->m_position.x, DECOBOX.y - pMonitor->m_position.y, DECOBOX.w, DECOBOX.h};
    barClipBox.translate(PWINDOW->presentation().floatingOffset()).scale(pMonitor->m_scale).round();
    g_pHyprOpenGL->scissor(ctx, barClipBox);

    if (SHOULDBLUR)
        g_pHyprOpenGL->renderRect(ctx, titleBarBox, color,
                                  {.round = scaledRounding, .roundingPower = m_pWindow->presentation().roundingPower(), .blur = true, .blurA = a});
    else
        g_pHyprOpenGL->renderRect(ctx, titleBarBox, color, {.round = scaledRounding, .roundingPower = m_pWindow->presentation().roundingPower()});

    const auto vis = visibleButtons();
    const bool visChanged = (m_lastVisibleButtons != vis);
    if (visChanged) {
        m_lastVisibleButtons = vis;
        m_bButtonsDirty = true;
    }

    // render title
    if (ENABLETITLE && (m_szLastTitle != PWINDOW->metadata().title() || m_bWindowSizeChanged || !m_pTextTex || m_pTextTex->m_texID == 0 || m_bTitleColorChanged || visChanged)) {
        m_szLastTitle = PWINDOW->metadata().title();
        renderBarTitle(BARBUF, pMonitor->m_scale);
    }

    CBox textBox = {titleBarBox.x, titleBarBox.y, (int)BARBUF.x, (int)BARBUF.y};
    if (ENABLETITLE && m_pTextTex) {
        const auto BARPADDING       = g_pGlobalState->config.barPadding->value();
        const auto BARBUTTONPADDING = g_pGlobalState->config.barButtonPadding->value();
        const auto ALIGN            = g_pGlobalState->config.barTextAlign->value();

        float      buttonSizes = BARBUTTONPADDING;
        for (size_t idx : vis) {
            if (idx >= g_pGlobalState->buttons.size())
                continue;
            auto& b = g_pGlobalState->buttons[idx];
            buttonSizes += b.size + BARBUTTONPADDING;
        }

        const auto TITLEPADDING      = g_pGlobalState->config.barTitlePadding->value();
        const auto effectiveTitlePad = (TITLEPADDING >= 0 ? TITLEPADDING : (BARPADDING > 0 ? BARPADDING : 14));
        const auto scaledBorderSize  = PWINDOW->presentation().borderSize() * pMonitor->m_scale;
        const auto scaledButtonsSize = buttonSizes * pMonitor->m_scale;
        const auto scaledTitlePadding= effectiveTitlePad * pMonitor->m_scale;
        const auto xOffset           = ALIGN == "left" ? std::round(scaledTitlePadding + (BUTTONSRIGHT ? 0 : scaledButtonsSize)) :
                                                         std::round(((BARBUF.x - scaledBorderSize) / 2.0 - m_pTextTex->m_size.x / 2.0));
        const auto yOffset           = std::round((BARBUF.y - m_pTextTex->m_size.y) / 2.0);
        CBox       titleBox          = {textBox.x + xOffset, textBox.y + yOffset, (double)m_pTextTex->m_size.x, (double)m_pTextTex->m_size.y};
        titleBox.round();

        g_pHyprOpenGL->renderTexture(ctx, m_pTextTex, titleBox, {.a = a});
    }

    renderBarButtons(ctx, &textBox, pMonitor->m_scale, a, titleBarBox, scaledRounding, m_pWindow->presentation().roundingPower(), barClipBox);
    m_bButtonsDirty = false;

    g_pHyprOpenGL->scissor(ctx, nullptr);

    renderBarButtonsText(ctx, &textBox, pMonitor->m_scale, a);

    m_bWindowSizeChanged = false;
    m_bTitleColorChanged = false;

    // dynamic updates change the extents
    if (m_iLastHeight != HEIGHT) {
        PWINDOW->layoutTarget()->recalc();
        m_iLastHeight = HEIGHT;
    }
}

eDecorationType CHyprBar::getDecorationType() {
    return DECORATION_CUSTOM;
}

void CHyprBar::updateWindow(PHLWINDOW pWindow) {
    damageEntire();
}

void CHyprBar::onConfigReloaded() {
    m_bButtonsDirty      = true;
    m_iButtonHoverState  = 0;
    m_bButtonHovered     = false;
    m_bTitleColorChanged = true;
    m_pTextTex           = nullptr;

    g_pDecorationPositioner->repositionDeco(this);
    damageEntire();
}

void CHyprBar::damageEntire() {
    g_pHyprRenderer->damageBox(assignedBoxGlobal());
}

Vector2D CHyprBar::cursorRelativeToBar() {
    return g_pInputManager->getMouseCoordsInternal() - assignedBoxGlobal().pos();
}

eDecorationLayer CHyprBar::getDecorationLayer() {
    return DECORATION_LAYER_UNDER;
}

uint64_t CHyprBar::getDecorationFlags() {
    return DECORATION_ALLOWS_MOUSE_INPUT | (g_pGlobalState->config.barPartOfWindow->value() ? DECORATION_PART_OF_MAIN_WINDOW : 0);
}

CBox CHyprBar::assignedBoxGlobal() {
    if (!validMapped(m_pWindow))
        return {};

    const auto PWIN = m_pWindow.lock();
    const auto PMONITOR = PWIN ? PWIN->m_monitor.lock() : nullptr;
    const auto HEIGHT = g_pGlobalState->config.barHeight->value();

    CBox box = m_bAssignedBox;
    box.translate(g_pDecorationPositioner->getEdgeDefinedPoint(DECORATION_EDGE_TOP, PWIN));

    const auto PWORKSPACE      = PWIN->m_workspace;
    const auto WORKSPACEOFFSET = PWORKSPACE && !(PWIN->m_state & Desktop::View::WINDOW_STATE_PINNED) ? PWORKSPACE->m_renderOffset->value() : Vector2D();
    box.translate(WORKSPACEOFFSET);

    if (PMONITOR) {
        const auto monBox = PMONITOR->logicalBox();
        const auto winBox = PWIN->getWindowMainSurfaceBox();
        const bool isFullscreen = (winBox.w >= monBox.w && winBox.h >= monBox.h &&
                                   winBox.x == monBox.x && winBox.y == monBox.y);
        if (isFullscreen) {
            box.x = monBox.x;
            box.y = monBox.y;
            box.w = monBox.w;
            box.h = HEIGHT;
        }
    }

    return box;
}

PHLWINDOW CHyprBar::getOwner() {
    return m_pWindow.lock();
}

void CHyprBar::updateRules() {
    const auto PWINDOW              = m_pWindow.lock();
    auto       prevHidden           = m_hidden;
    auto       prevForcedTitleColor = m_bForcedTitleColor;

    m_bForcedBarColor   = std::nullopt;
    m_bForcedTitleColor = std::nullopt;
    m_hidden            = false;

    if (PWINDOW->m_ruleApplicator->m_otherProps.props.contains(g_pGlobalState->nobarRuleIdx))
        m_hidden = truthy(PWINDOW->m_ruleApplicator->m_otherProps.props.at(g_pGlobalState->nobarRuleIdx)->effect);
    if (PWINDOW->m_ruleApplicator->m_otherProps.props.contains(g_pGlobalState->barColorRuleIdx))
        m_bForcedBarColor = CHyprColor(Config::ParserUtils::parseColor(PWINDOW->m_ruleApplicator->m_otherProps.props.at(g_pGlobalState->barColorRuleIdx)->effect).value_or(0));
    if (PWINDOW->m_ruleApplicator->m_otherProps.props.contains(g_pGlobalState->titleColorRuleIdx))
        m_bForcedTitleColor = CHyprColor(Config::ParserUtils::parseColor(PWINDOW->m_ruleApplicator->m_otherProps.props.at(g_pGlobalState->titleColorRuleIdx)->effect).value_or(0));

    if (prevHidden != m_hidden)
        g_pDecorationPositioner->repositionDeco(this);
    if (prevForcedTitleColor != m_bForcedTitleColor)
        m_bTitleColorChanged = true;
}

bool CHyprBar::cursorOccludedByOverlay(const Vector2D& mouse) {
    Desktop::CViewHitTester hitTester{*Desktop::viewState()};

    // A different floating window at the cursor sits above our bar.
    if (const auto top = hitTester.windowAt(mouse, Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS | Desktop::View::ALLOW_FLOATING);
        top && top != m_pWindow && top->isFloating())
        return true;

    // Top/overlay layer surfaces (menus, popouts, notifications) above us.
    const auto PWIN = m_pWindow.lock();
    const auto PMONITOR = PWIN ? PWIN->m_monitor.lock() : nullptr;
    if (!PMONITOR)
        return false;

    PHLLS    foundSurface = nullptr;
    Vector2D surfaceCoords;
    if (hitTester.layerSurfaceAt(mouse, &PMONITOR->m_layerSurfaceLayers[ZWLR_LAYER_SHELL_V1_LAYER_TOP], &surfaceCoords, &foundSurface) && foundSurface)
        return true;
    if (hitTester.layerSurfaceAt(mouse, &PMONITOR->m_layerSurfaceLayers[ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY], &surfaceCoords, &foundSurface) && foundSurface)
        return true;

    return false;
}

void CHyprBar::damageOnButtonHover() {
    if (!validMapped(m_pWindow) || m_hidden) {
        if (m_iButtonHoverState != 0) {
            m_iButtonHoverState = 0;
            m_bButtonHovered    = false;
        }
        return;
    }

    unsigned int newState = 0;
    const auto   barBox   = assignedBoxGlobal();
    const auto   mouse    = g_pInputManager->getMouseCoordsInternal();
    bool         overBar  = !inputBlockedByFocusOrConstraint(m_pWindow.lock()) && barBox.w > 0 && barBox.h > 0 &&
        VECINRECT(mouse, barBox.x, barBox.y, barBox.x + barBox.w, barBox.y + barBox.h);

    // Another floating window (or top/overlay layer surface) covers the
    // cursor: our buttons must not light up underneath it. This only ever
    // suppresses hover, never grants it: windowAt() misreports small floats
    // (it can return the maxed window beneath one), so occlusion needs proof
    // of a covering float, while the geometric test above keeps floats working.
    if (overBar && cursorOccludedByOverlay(mouse))
        overBar = false;

    // Hit-test this bar's box, not windowAt(). Fullscreen / XWayland stacking
    // makes windowAt return the maxed window under a small float, so hover
    // never armed on Ghostty/Spotify-sized windows.
    if (overBar) {
        const int idx = buttonIndexAt(cursorRelativeToBar());
        if (idx >= 0)
            newState |= (1u << idx);
    }

    if (newState != m_iButtonHoverState) {
        m_iButtonHoverState = newState;
        m_bButtonHovered    = newState != 0;
        damageEntire();
        if (const auto pWin = m_pWindow.lock())
            g_pHyprRenderer->damageWindow(pWin, true);
    }
}

void CHyprBar::animateButtonPress(int index, bool pressed) {
    if (index < 0 || index >= (int)g_pGlobalState->buttons.size())
        return;

    const auto& BUTTON = g_pGlobalState->buttons[index];
    if (BUTTON.press_round < 0 || !m_fButtonPressAnim)
        return;

    // The curve is dropped on config reload; bring it back before animating.
    ensureButtonPressBezier();

    m_iPressAnimButton  = index;
    *m_fButtonPressAnim = pressed ? 1.F : 0.F;
    damageEntire();
}
