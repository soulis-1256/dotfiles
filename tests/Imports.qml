//@ pragma UseQApplication
// Compile component definitions without creating windows. PanelWindow needs Wayland.
import QtQuick
import Quickshell
import qs.Common
import qs.Modules.AppDrawer
import qs.Modules.DBar
import qs.Modules.DBar.Widgets
import qs.Modules.DDash.Overview as DashOverview
import qs.Modules.DDash.Weather
import qs.Modules.WorkspaceOverlays
import qs.Widgets
import "TestPlugins/stackedClock"
import "TestPlugins/customWeather"
import "TestPlugins/localLlm"
import "TestPlugins/alternatingNetwork"
ShellRoot {
    Component { AppDrawerPopout {} }
    Component { KeyboardLayoutName {} }
    Component { Media {} }
    Component { SystemTrayBar {} }
    Component { TrayOverflowMenu {} }
    Component { TrayOverflowGrid {} }
    Component { DFocusGrab {} }
    Component { StackedClockWidget {} }
    Component { CustomWeatherWidget {} }
    Component { WeatherHero {} }
    Component { WeatherForecastCard {} }
    Component { WeatherForecastChart {} }
    Component { DashOverview.WeatherOverviewCard {} }
    Component { LocalLlmWidget {} }
    Component { LocalLlmDaemon {} }
    Component { AlternatingNetworkWidget {} }
    Component { OverviewWidget { panelWindow: null; overviewOpen: false } }
    Component.onCompleted: Qt.callLater(() => Qt.quit())
}
