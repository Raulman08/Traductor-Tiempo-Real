# Backup: menú flotante ⋯ (22/10/2026)

Copia exacta de la app **antes** de probar el menú lateral a pantalla completa (petición del
usuario). Aquí el botón ⋯ abre un **menú flotante** nativo (`Menu`) con Conversaciones guardadas,
Repaso y Glosario. Incluye todo lo hecho hasta el paso 13 de `docs/MEJORAS.md`.

Esta carpeta **no se compila** (el proyecto solo usa `TranslatorApp/Sources`): es solo una copia.

## Cómo volver a esta versión

Opción A (git, recomendada) — en el Mac, desde la raíz del repo:

```bash
git checkout backup/menu-flotante-2026-10-22    # ver/probar esta versión
git checkout main                               # volver a la última
```

Opción B (copiar archivos): sustituir `TranslatorApp/Sources` por
`backup-menu-flotante-2026-10-22/TranslatorApp/Sources` y regenerar:

```bash
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

Para quedarse solo con el menú flotante pero con el resto de cambios posteriores, basta con
recuperar `ContentView.swift` de esta carpeta (el menú está en `moreMenu`).
