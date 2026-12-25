/// Вградена примерна конфигурация (`--demo`) за изпробване без инсталиран CDE.
enum DefaultConfig {
    static let fpText = """
    set DtDbVersion=1.0

    PANEL FrontPanel
    {
        CONTROL_BEHAVIOR        single_click
        DISPLAY_CONTROL_LABELS  false
    }

    BOX Top
    {
        CONTAINER_NAME  FrontPanel
    }

    CONTROL Clock
    {
        TYPE            clock
        CONTAINER_NAME  Top
        CONTAINER_TYPE  BOX
        POSITION_HINTS  1
        PUSH_ACTION     Dtcm
    }

    CONTROL Date
    {
        TYPE            date
        CONTAINER_NAME  Top
        CONTAINER_TYPE  BOX
        POSITION_HINTS  2
        DATE_FORMAT     %b%n%e
    }

    CONTROL Terminal
    {
        TYPE            icon
        CONTAINER_NAME  Top
        CONTAINER_TYPE  BOX
        POSITION_HINTS  3
        ICON            Fpterm
        LABEL           Terminal
        PUSH_ACTION     xterm
    }

    SWITCH Workspaces
    {
        CONTAINER_NAME  Top
        POSITION_HINTS  50
        NUMBER_OF_ROWS  2
    }

    CONTROL Busy
    {
        TYPE            busy
        CONTAINER_NAME  Workspaces
        CONTAINER_TYPE  SWITCH
    }

    CONTROL Mail
    {
        TYPE            icon
        CONTAINER_NAME  Top
        CONTAINER_TYPE  BOX
        POSITION_HINTS  60
        ICON            Fpmail
        ALTERNATE_ICON  Fpmailfull
        MONITOR_TYPE    mail
        LABEL           Mail
        PUSH_ACTION     Dtmail
    }

    CONTROL Apps
    {
        TYPE            icon
        CONTAINER_NAME  Top
        CONTAINER_TYPE  BOX
        POSITION_HINTS  70
        ICON            Fpapps
        LABEL           Apps
    }

    SUBPANEL AppsSub
    {
        CONTAINER_NAME  Apps
        TITLE           Apps
    }

    CONTROL Calc
    {
        TYPE            icon
        CONTAINER_NAME  AppsSub
        CONTAINER_TYPE  SUBPANEL
        ICON            Fpcalc
        LABEL           Calculator
        PUSH_ACTION     xcalc
    }

    CONTROL Editor
    {
        TYPE            icon
        CONTAINER_NAME  AppsSub
        CONTAINER_TYPE  SUBPANEL
        POSITION_HINTS  last
        ICON            Fppenpd
        LABEL           Editor
        PUSH_ACTION     xedit
    }
    """
}
