# Traductor en tiempo real por auriculares

App iOS que escucha a otra persona hablando en **inglés** por el micrófono integrado del
iPhone y reproduce la traducción al **español** por los auriculares conectados, mientras la
persona sigue hablando.

Meta a largo plazo (fuera del alcance actual): que la voz reproducida sea una clonación de la
voz de quien habla.

## Estado

**Fase 0 — esqueleto.** La app compila, pide permisos, captura audio del micrófono integrado y
lo reproduce por los auriculares, y tiene una pantalla de inicio/parada con latencia por etapa.
**El pipeline de traducción todavía no está conectado**: `OnDeviceEngine` y `HomeServerEngine`
son implementaciones vacías (stub) que compilan pero no transcriben ni traducen nada. Ver
[docs/ROADMAP.md](docs/ROADMAP.md) para las fases siguientes.

## Requisitos

- Un Mac con Xcode 16 o posterior.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) — este repo no
  versiona el `.xcodeproj`, se genera a partir de `TranslatorApp/project.yml`. Ver el porqué en
  [docs/DECISIONS.md](docs/DECISIONS.md).
- Un iPhone con iOS 18 o posterior (destino mínimo fijado en `project.yml`; motivo en
  [docs/DECISIONS.md](docs/DECISIONS.md)).
- Cuenta Apple gratuita para instalar en tu propio iPhone desde Xcode (caduca cada 7 días —
  detalle en [docs/SETUP.md](docs/SETUP.md)). Cuenta de desarrollador (99 $/año) solo hará falta
  para TestFlight en la Fase 4.

## Compilar y ejecutar

```bash
cd TranslatorApp
xcodegen generate
open TranslatorApp.xcodeproj
```

En Xcode: selecciona tu iPhone como destino, cambia el *Team* de firma en **Signing &
Capabilities** por tu Apple ID personal, y pulsa Run. Pasos detallados (primera vez, confianza
del certificado en el iPhone, etc.) en [docs/SETUP.md](docs/SETUP.md).

## Documentación

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — módulos, flujo de audio, diagrama del pipeline.
- [docs/ENGINES.md](docs/ENGINES.md) — contrato `TranslationEngine` y cómo añadir un motor nuevo.
- [docs/DECISIONS.md](docs/DECISIONS.md) — decisiones de diseño, con fuentes verificadas.
- [docs/LIMITATIONS.md](docs/LIMITATIONS.md) — limitaciones conocidas.
- [docs/ROADMAP.md](docs/ROADMAP.md) — fases del proyecto y su estado.
- [docs/SETUP.md](docs/SETUP.md) — preparar el Mac, firmar la app, instalarla en el iPhone.

## Restricciones del proyecto

Cero dependencias de pago, ninguna API en la nube de pago. Sin clonación de voz todavía.
