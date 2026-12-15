# Sonara Workshop

Каталог интерактивных QML-обоев (Canvas API v1) для **Sonara OS** и **Quickshell**.

## Структура сцены

```text
scenes/<scene-id>/
├── manifest.json   # метаданные, i18n и схема настроек
├── main.qml        # код сцены (только безопасные модули QtQuick*)
└── preview.png     # превью 16:9
```

Локальная проверка перед PR:

```bash
python3 tools/build_index.py --check
```
