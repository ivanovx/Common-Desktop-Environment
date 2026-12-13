#!/bin/sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)"
SRC_DIR="${1:-$SCRIPT_DIR/dtpanel-swift}"
BUILD_CONF="${2:-release}"
BIN_NAME="${3:-DtPanel}"
TARGET_BIN="${TARGET_BIN:-$HOME/.local/bin/dtpanel-swift}"
XDEF_FILE="$HOME/.Xdefaults"
RESOURCE_LINE="Dtwm*useFrontPanel: False"

echo "==> [1/4] Изключване на вградения Front Panel в dtwm..."
touch "$XDEF_FILE"
if ! grep -Fqx "$RESOURCE_LINE" "$XDEF_FILE"; then
    printf '%s\n' "$RESOURCE_LINE" >> "$XDEF_FILE"
    echo "Добавено '$RESOURCE_LINE' в $XDEF_FILE"
else
    echo "Ресурсът вече присъства в $XDEF_FILE"
fi

if [ -n "${DISPLAY:-}" ] && command -v xrdb >/dev/null 2>&1; then
    xrdb -merge "$XDEF_FILE"
    echo "X ресурсите са презаредени за дисплей $DISPLAY"
else
    echo "Няма активен X DISPLAY — промяната ще се приложи при следващо стартиране на X."
fi

echo "==> [2/4] Спиране на текущ процес dtpanel-swift (ако работи)..."
if pgrep -x "dtpanel-swift" >/dev/null 2>&1; then
    pkill -x "dtpanel-swift" || true
    sleep 0.5
    echo "Старият dtpanel-swift процес е спрян."
else
    echo "Няма активен процес dtpanel-swift."
fi

echo "==> [3/4] Компилиране на Swift панела в '$SRC_DIR' ($BUILD_CONF)..."
if [ ! -f "$SRC_DIR/Package.swift" ]; then
    echo "Грешка: Не е намерен Package.swift в '$SRC_DIR'." >&2
    exit 1
fi

(
    cd "$SRC_DIR"
    swift build -c "$BUILD_CONF"
)

BUILT_BIN="$SRC_DIR/.build/$BUILD_CONF/$BIN_NAME"
if [ ! -x "$BUILT_BIN" ]; then
    echo "Грешка: Компилираният бинарен файл не е намерен на '$BUILT_BIN'." >&2
    exit 1
fi

echo "==> [4/4] Инсталиране в '$TARGET_BIN'..."
mkdir -p "$(dirname "$TARGET_BIN")"
cp "$BUILT_BIN" "$TARGET_BIN"
chmod +x "$TARGET_BIN"

if command -v ldd >/dev/null 2>&1; then
    echo "Проверка на зависимостите (ldd):"
    ldd "$TARGET_BIN" || true
fi

echo "Готово! Инсталиран е: $TARGET_BIN"