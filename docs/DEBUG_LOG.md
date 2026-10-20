# Log de depuración: app no arranca + pantalla cortada (RESUELTO 20/10/2026)

> **Estado: resuelto y verificado en dispositivo real.** Causa y arreglo definitivos en el
> resumen de abajo (commit `240f723`). El resto del documento se conserva como registro de lo que
> se probó y descartó por el camino, por si vuelve a pasar algo parecido.

## Resumen del arreglo (léelo primero)

- **Causa raíz:** el `.app` instalado salía con un Info.plist mínimo, sin los permisos ni
  `UILaunchScreen`, y con `UIDeviceFamily [1,2]`.
  - Sin `NSMicrophoneUsageDescription` → crash al pedir el micrófono (problema 1).
  - Sin `UILaunchScreen` → iOS ejecuta la app en modo de compatibilidad, con bandas negras
    arriba y abajo (problema 2, "pantalla cortada"/"hueco negro"). **Era el mismo fallo, no un bug
    de layout.**
  - `TARGETED_DEVICE_FAMILY` puesto en `settings.base` del proyecto lo pisaba el preset de
    XcodeGen para targets iOS (`"1,2"`).
- **Arreglo (en `TranslatorApp/project.yml`):**
  1. `TARGETED_DEVICE_FAMILY: "1"` a nivel de **target**.
  2. `GENERATE_INFOPLIST_FILE: YES` + claves `INFOPLIST_KEY_*` (nombre visible, micrófono, voz,
     `UILaunchScreen_Generation`, orientación) **y además** `INFOPLIST_FILE: Resources/Info.plist`.
     Xcode fusiona ambos, así que las claves críticas llegan por los dos caminos.
- **Regla a futuro:** un permiso o clave de Info.plist nuevo se añade en **los dos sitios**
  (`Resources/Info.plist` e `INFOPLIST_KEY_*` en `project.yml`).
- **Comprobación rápida de que el build es el bueno:** `plutil -p` sobre el `Info.plist` del
  `.app` instalado (en `DerivedData`) debe mostrar `NSMicrophoneUsageDescription`,
  `UILaunchScreen` y `UIDeviceFamily = [1]`.

---

# Registro original de la depuración (previo al arreglo)

## Problema 1 (bloqueante): la app crashea al pedir permiso de micrófono

### Síntoma

Al abrir la app (tocando el icono, confirmado por el usuario — no es el selector de apps ni
una vista previa), el depurador de Xcode para en `libsystem_kernel.dylib`__abort_with_payload`
con:

```
This app has crashed because it attempted to access privacy-sensitive data without a usage
description. The app's Info.plist must contain an NSMicrophoneUsageDescription key with a
string value explaining to the user how the app uses this data.
```

Consecuencia: ningún botón responde (el proceso ya ha terminado), y si se reabre, vuelve a
crashear igual (la pantalla se queda en negro).

### Lo que está confirmado

- `TranslatorApp/Resources/Info.plist` (el del repo, en git) **sí tiene**
  `NSMicrophoneUsageDescription` y `NSSpeechRecognitionUsageDescription`. Confirmado varias
  veces con `grep` sobre el árbol de git.
- El `.app` realmente instalado (comprobado con `find ~/Library/Developer/Xcode/DerivedData
  -path "*TranslatorApp.app/Info.plist" -exec plutil -p {} \;`) tiene un `Info.plist`
  **completamente distinto**: solo las claves mínimas que Xcode pone por defecto
  (`CFBundleExecutable`, `CFBundleIdentifier`, etc.), sin ninguna de las claves del archivo del
  repo. Señales claras de que es el Info.plist que Xcode genera automáticamente, no el del
  repo:
  - `CFBundleShortVersionString` = `"1.0"` (el del repo tiene `"0.1.0"`).
  - `UIDeviceFamily` = `[1, 2]` (iPhone **y** iPad; `project.yml` pide `TARGETED_DEVICE_FAMILY:
    "1"`, solo iPhone).
  - Faltan `NSMicrophoneUsageDescription`, `NSSpeechRecognitionUsageDescription`,
    `UIBackgroundModes`, `UILaunchScreen`, `CFBundleDisplayName` ("Traductor") — todas las
    claves custom del archivo real.

### Lo que se probó, en orden, y el resultado

1. **Build obsoleto / `DerivedData` en caché.** Se borró la app del iPhone, se borró
   `~/Library/Developer/Xcode/DerivedData/TranslatorApp-*`, se regeneró y recompiló. **Mismo
   resultado exacto.**
2. **`.xcodeproj` corrupto por "Update to Recommended Settings" de Xcode.** Se borró
   `TranslatorApp.xcodeproj` entero (no solo se regeneró encima) y se volvió a generar desde
   cero con `xcodegen generate`. **Mismo resultado exacto** — esto descarta que fuera
   corrupción del `.xcodeproj` en sí, porque se regeneró 100% desde `project.yml`.
3. **La clave `info:` de XcodeGen no usa el archivo tal cual.** Hipótesis: `info: path:
   Resources/Info.plist` en `project.yml` podría estar diciéndole a XcodeGen que *genere* un
   Info.plist nuevo en esa ruta (plantilla mínima de XcodeGen + `properties:`, que no se había
   rellenado) en vez de *usar* el archivo ya escrito a mano. Se cambió a los build settings
   nativos de Xcode, sin pasar por esa capa de abstracción:
   ```yaml
   settings:
     base:
       GENERATE_INFOPLIST_FILE: NO
       INFOPLIST_FILE: Resources/Info.plist
   ```
   (commit `fc959e3`). **Mismo resultado exacto** en el primer intento — pero ese primer intento
   se hizo con una variable de entorno de Xcode rota (ver siguiente punto), así que no es una
   prueba limpia de si este cambio por sí solo basta.
4. **`xcode-select` apuntaba a las Command Line Tools, no a Xcode.app.** Al intentar verificar
   con `xcodebuild -showBuildSettings` directamente (sin pasar por `DerivedData`), el comando
   fallaba:
   ```
   xcode-select: error: tool 'xcodebuild' requires Xcode, but active developer directory
   '/Library/Developer/CommandLineTools' is a command line tools instance
   ```
   Se arregló con `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer` (confirmado:
   `xcode-select -p` → `/Applications/Xcode.app/Contents/Developer`, `xcodebuild -version` →
   Xcode 26.3). **Tras esto, `xcodebuild -showBuildSettings -project TranslatorApp.xcodeproj
   -scheme TranslatorApp` SÍ muestra correctamente:**
   ```
   GENERATE_INFOPLIST_FILE = NO
   INFOPLIST_FILE = Resources/Info.plist
   INFOPLIST_PATH = TranslatorApp.app/Info.plist
   PROCESSED_INFOPLIST_PATH = .../Processed-Info.plist
   ```
   Es decir: **la configuración del proyecto, consultada por línea de comandos, está bien.**

5. **Repetir el ciclo completo (borrar `.xcodeproj`, borrar `DerivedData`, `xcodegen generate`,
   reabrir Xcode, reseleccionar Team, borrar app del iPhone, Run) con el `xcode-select` ya
   arreglado.** Resultado: **el `.app` instalado en el iPhone sigue teniendo el Info.plist
   mínimo/incorrecto, idéntico byte a byte a los intentos anteriores.** Confirmado dos veces
   seguidas con el mismo comando `plutil -p`.

### Dónde se quedó — la pieza que no encaja

Hay una contradicción sin resolver: `xcodebuild -showBuildSettings` (consulta directa al
`.xcodeproj`, sin construir nada) dice que `INFOPLIST_FILE` apunta bien al archivo correcto —
pero el `.app` que Xcode.app realmente construye e instala en el dispositivo (a través del botón
Run de la interfaz, no de `xcodebuild` por línea de comandos) tiene un Info.plist que no se
corresponde con esa configuración. Dicho de otra forma: **lo que Xcode dice que va a hacer y lo
que realmente hace no coinciden**, y sigue sin coincidir después de borrar toda la caché
específica de este proyecto.

Hipótesis sin probar todavía, de más a menos probable:

- **Caché del motor de compilación de Xcode.app en sí** (no solo `DerivedData` de este
  proyecto): `~/Library/Caches/com.apple.dt.Xcode`, o el caché global del "new build system".
  Se dejó preparado el comando para probarlo pero no se llegó a ejecutar en esta sesión:
  ```
  killall Xcode
  rm -rf ~/Library/Developer/Xcode/DerivedData/*
  rm -rf ~/Library/Caches/com.apple.dt.Xcode
  rm -rf TranslatorApp.xcodeproj
  xcodegen generate
  ```
- Que el botón **Run** de Xcode.app use una **configuración de build distinta** a la que
  `xcodebuild -showBuildSettings` consultó por defecto (no se probó explícitamente
  `-configuration Debug` en el comando de verificación).
- Algo en el propio **esquema** (`TranslatorApp.xcscheme`, generado por XcodeGen) que no
  coincide con lo que XcodeGen escribió en el `.pbxproj` — no se ha inspeccionado el `.xcscheme`
  generado directamente.
- Verificar desde la propia interfaz de Xcode (no por terminal): abrir el target
  `TranslatorApp` → pestaña **Info** (o **Build Settings**, buscar "Info.plist File") y mirar a
  ojo qué ruta y qué claves muestra Xcode ahí — es una tercera fuente independiente de verdad,
  distinta de `xcodebuild -showBuildSettings` y de inspeccionar el `.app` ya construido.

### Dato de contexto importante

El usuario confirmó que **el corte de pantalla (problema 2) empezó justo al implementar el
rediseño visual** (tarjetas del mockup de diseño), no antes. Sin embargo, varias de las
capturas usadas para diagnosticarlo durante esta sesión resultaron ser de una vista previa no
interactiva (selector de apps / Haptic Touch), y más tarde se descubrió este crash, que por sí
solo ya explica "no responde al tocar nada" independientemente del layout. **No ha habido
todavía una sola captura confirmada de la app realmente abierta, sin crashear, para verificar si
el arreglo de layout del problema 2 (ver abajo) funciona o no.** Son dos bugs independientes que
se han estado diagnosticando a la vez sin poder aislarlos del todo.

## Problema 2: pantalla "cortada" (hueco negro arriba/abajo) — arreglo sin verificar

Ver `docs/ARCHITECTURE.md` sección "El hueco negro (resuelto)" para el detalle completo de lo
probado. Resumen: se volvió a la estructura confirmada en dispositivo real **antes** del
rediseño (commit `9bce23b`) — `VStack(spacing: 0)` con `Spacer(minLength:)` repartiendo el
espacio, sin `.frame(maxWidth:/maxHeight: .infinity)` ni `ScrollView`/`.safeAreaInset` a nivel de
toda la pantalla (commit `591df61`). El historial de frases tiene su propio `ScrollView` acotado
a 130pt en vez de dejar que toda la pantalla se desplace.

**Esto no se ha podido verificar en dispositivo real todavía** porque el problema 1 (crash)
impide usar la app con normalidad. Primer paso en cuanto el problema 1 esté resuelto: abrir la
app, confirmar que no crashea, y ENTONCES mirar si la pantalla se ve completa.

## Commits relevantes de esta sesión

- `fbca990` — rediseño con tarjetas (mockup de diseño) — aquí es donde, según el
  usuario, empezó el corte de pantalla.
- `f9f4913`, `b6331f1`, `9cba627`, `325ac48`, `b26a578` — intentos sucesivos de arreglar el
  layout (orden padding/frame, ScrollView, safeAreaInset, frame explícito) — ninguno
  verificado como exitoso en dispositivo real sin crash.
- `e953502` / `0d6709f` — diagnóstico con pantalla roja a pelo; llevó a una pista falsa (se
  interpretó como selector de apps).
- `591df61` — vuelta al `VStack`+`Spacer` confirmado pre-rediseño. **Sin verificar.**
- `fc959e3` — cambio de la clave `info:` de XcodeGen a `INFOPLIST_FILE` nativo. Build settings
  confirmados correctos por `xcodebuild -showBuildSettings`, pero el `.app` instalado sigue sin
  reflejarlo.

## Siguiente paso recomendado

Antes de tocar más código Swift: resolver el problema 1 (es un problema de configuración de
Xcode/build, no de Swift) probando el borrado de caché más agresivo de arriba
(`~/Library/Caches/com.apple.dt.Xcode` + `DerivedData` completo, no solo de este proyecto).
Si eso tampoco lo arregla, inspeccionar desde la interfaz de Xcode (pestaña Info del target)
en vez de por terminal, y considerar pedir ayuda específica de Xcode/XcodeGen fuera de este
chat (p. ej. el issue tracker de XcodeGen, o Apple Developer Forums) con estos datos ya
recopilados.

## Actualización 20/10/2026: arreglo aplicado (verificado después en dispositivo real: funciona)

- **Los dos problemas tienen la misma causa.** Sin `UILaunchScreen` en el Info.plist, iOS ejecuta
  la app en modo de compatibilidad (pantalla de iPhone antiguo con bandas negras arriba y
  abajo). Eso es la "pantalla cortada" del problema 2, y por eso ningún cambio de layout la
  arreglaba.
- **`UIDeviceFamily [1,2]`:** el preset de XcodeGen para targets iOS pone `TARGETED_DEVICE_FAMILY`
  a `"1,2"` a nivel de target, y eso pisa el valor del proyecto. Ahora se fija en el target.
- **Info.plist a prueba de fallos:** `GENERATE_INFOPLIST_FILE: YES` con claves `INFOPLIST_KEY_*`
  (micrófono, voz, launch screen, nombre visible, orientación) **más** `INFOPLIST_FILE`, que
  Xcode fusiona. Así las claves críticas llegan al `.app` por los dos caminos.
- **Si sigue fallando con esto**, casi seguro Xcode está compilando OTRO proyecto (el
  `CFBundleShortVersionString "1.0"` encaja con un proyecto creado desde la plantilla de Xcode).
  Comprobar la ruta en la barra de título de Xcode, o con File → Show in Finder, y buscar copias
  sueltas con `mdfind -name TranslatorApp.xcodeproj`.

Pasos en el Mac: `git pull`, `cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate`,
Product → Clean Build Folder, borrar la app del iPhone, Run.
