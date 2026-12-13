# Preparar el Mac e instalar en el iPhone

Este repositorio se escribe y versiona desde un servidor Linux. Todo lo de esta página se hace
en el Mac, nunca en el servidor.

## 1. Clonar el repo

```bash
git clone https://github.com/Raulman08/Traductor-Tiempo-Real.git
cd Traductor-Tiempo-Real
```

Si ya lo tenías clonado, `git pull` en vez de clonar de nuevo — los cambios hechos en el
servidor se suben a este mismo repo.

## 2. Instalar XcodeGen y CocoaPods

```bash
brew install xcodegen cocoapods
```

Google ML Kit (traducción de tagalo) solo se distribuye por CocoaPods; `xcodegen generate`
ejecuta `pod install` al terminar (`postGenCommand` en `project.yml`).

Antes de generar, crea tu configuración local de firma (no se sube a git):

```bash
cp TranslatorApp/Config/Local.example.xcconfig TranslatorApp/Config/Local.xcconfig
```

y pon en ella tu identificador (`BUNDLE_ID_PREFIX`) y, si quieres, tu `DEVELOPMENT_TEAM`.
Sin ese archivo se usa `com.example.traductor`.

El `.xcodeproj` no se versiona (ver [DECISIONS.md](DECISIONS.md)) — se regenera cada vez que
cambia `TranslatorApp/project.yml` o se añaden/quitan ficheros de `Sources/`:

```bash
cd TranslatorApp
xcodegen generate
```

## 3. Abrir el proyecto

```bash
open TranslatorApp.xcworkspace
```

## 4. Firmar con una cuenta Apple gratuita

1. Xcode → Settings → Accounts → añade tu Apple ID si no está.
2. En el proyecto, selecciona el target `TranslatorApp` → **Signing & Capabilities**.
3. Cambia **Team** a tu Apple ID personal. Xcode genera un certificado de desarrollo gratuito.
4. Con cuenta gratuita, la app caduca en el iPhone a los 7 días — hay que reabrir Xcode y volver
   a pulsar Run para renovarla. Esto es una limitación de Apple, no de este proyecto (ver
   [LIMITATIONS.md](LIMITATIONS.md)).

## 5. Instalar en el iPhone

1. Conecta el iPhone por cable (o por red, con Xcode ya emparejado).
2. Selecciónalo como destino en la barra superior de Xcode.
3. Pulsa Run (▶).
4. Primera vez: en el iPhone, ve a **Ajustes → General → VPN y gestión de dispositivos** y
   confía en el perfil de desarrollador de tu Apple ID.
5. La app pedirá permiso de micrófono y de reconocimiento de voz la primera vez que pulses
   "Iniciar" — hay que aceptar ambos para que la app funcione.

## 6. Si la app crashea al abrirla o se ve con bandas negras

Ambos síntomas apuntan a que Xcode ha instalado un build con un Info.plist incompleto (sin
permisos ni `UILaunchScreen`). `project.yml` ya lo evita (genera el Info.plist con claves
`INFOPLIST_KEY_*` y lo fusiona con `Resources/Info.plist`; detalle en
[DEBUG_LOG.md](DEBUG_LOG.md)). Si aun así pasa, tras `git pull`:

```bash
cd TranslatorApp
rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

Luego Product → Clean Build Folder, borra la app del iPhone y Run. `xcode-select -p` debe apuntar
a `/Applications/Xcode.app/Contents/Developer`, no a las Command Line Tools. Al añadir un permiso
nuevo, ponlo en `Resources/Info.plist` **y** como `INFOPLIST_KEY_*` en `project.yml`.

## 7. (Opcional) Descargar una voz de español mejor

Por defecto iOS usa una voz "default", con peor calidad que las "enhanced"/"premium" (ver
[LIMITATIONS.md](LIMITATIONS.md)). Para probar con una mejor: en el iPhone, **Ajustes →
Accesibilidad → Contenido hablado → Voces → Español** y descarga una variante "mejorada" o
"premium".
