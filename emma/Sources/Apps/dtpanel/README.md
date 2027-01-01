# dtpanel

Swift Front Panel с 45 px долна лента в стил Java Desktop System / GNOME 2.
Запазва зеления бутон `Launch`, а до него са
бутоните на отворените прозорци: на един ред, докато се събират, после на два. LCD часовникът е
вдясно с голям час и дата във формат ден/месец/година под него.
Палитрата се споделя с `motif` чрез `DtPanelCore/JDSTheme.swift`.

## Обхват

Панелът не управлява прозорци: работи като X11 клиент и ползва EWMH и CDE
workspace протоколите. `dtsession` го стартира, когато мениджърът на прозорци
няма свой панел. За употреба с Swift `dtwm` изключете вградения панел с
`-xrm 'Dtwm*useFrontPanel: false'`, после стартирайте `dtpanel`.

В панела има бутон `Launch`, бутоните на отворените прозорци, работните
пространства и часовник. Контролите от `.fp` файловете на CDE (`Parse.c`,
`DataBaseLoad.c`) вече не се четат: програмите се стартират от менюто `Launch`.

| Част | Къде е |
|------|--------|
| Разполагане | `DtPanelCore/PanelLayout` |
| Рисуване | `PanelScene/`, `PanelApp+Drawing`; самите бутони са в `MotifControls/PanelControls`, общи с `dtwm` |
| Прозорци и работни пространства | `PanelApp+Windows`, `DesktopProperties` |
| Менюта | `PanelApp+Menus`, общи с `dtwm` през `LaunchMenuModel` |

## Сглобяване и употреба

```
sudo apt install libx11-dev libcairo2-dev librsvg2-dev  # Linux
swift build -c release
swift test                       # тестове на ядрото

.build/release/dtpanel --no-wm
```

Опции: `--icons`, `--workspaces N`, `--no-wm`, `--display`.
Панелът не може да се мести или затваря с мишката; `--no-wm` изключва резервирането на екранно място.
Менюто Launch зарежда приложенията от XDG `.desktop` файловете в `XDG_DATA_HOME` и `XDG_DATA_DIRS`
и ги групира по категории; записи с `Hidden=true` или `NoDisplay=true` се пропускат.
