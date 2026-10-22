# Backup: antes del modo de dos iPhones (22/10/2026)

Copia exacta de la app **antes** de empezar el modo de conversación con dos iPhones. Incluye
todo lo hecho y probado hasta ese día (ver `docs/MEJORAS.md`): chat, Responder hablando (con el
arreglo de un solo reconocedor activo), pausa, editar frases, menú lateral, repaso hablado,
palabras a mano, búsqueda y exportación, resumen con IA, mejoras de rendimiento.

Esta carpeta **no se compila** (el proyecto solo usa `TranslatorApp/Sources`): es solo una copia.

## Cómo volver a esta versión

Opción A (git, recomendada) — en el Mac, desde la raíz del repo:

```bash
git checkout backup/antes-dos-iphones-2026-10-22   # probar esta versión
git checkout main                                  # volver a la última
```

Opción B: sustituir `TranslatorApp/` por la de esta carpeta y regenerar
(`cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate`).

Backups anteriores: `backup-menu-flotante-2026-10-22/` (menú ⋯ flotante) y la rama
`backup/tarjetas-2026-10-21` (interfaz con tarjetas).
