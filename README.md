# Traductor en tiempo real por auriculares

App iOS que escucha a otra persona hablando en **inglés** por el micrófono integrado del
iPhone, traduce al **español** y reproduce la traducción hablada por los auriculares
conectados, mientras la persona sigue hablando.

Meta a largo plazo (fuera del alcance actual): que la voz reproducida sea una clonación de la
voz de quien habla.

Repo: [github.com/Raulman08/Traductor-Tiempo-Real](https://github.com/Raulman08/Traductor-Tiempo-Real).

## Estado

**23/10/2026:** en iOS 26 reconoce con `SpeechAnalyzer` (el motor del Traducir de Apple), con
"Detectar idioma" (inglés y español sin pulsar nada), Live Activity en la pantalla de bloqueo y
botón en el Centro de Control que empieza sin abrir la app. Detalle en
[PROJECT_STATUS.md](PROJECT_STATUS.md) §0. Lo de abajo es la base (Fase 1).

**Fase 1 (Opción B) — hecho y probado en dispositivo real.** Captura de audio → reconocimiento
de voz en inglés (`SFSpeechRecognizer`) → traducción al español (framework Translation) →
síntesis de voz (`AVSpeechSynthesizer`) → reproducción por los auriculares, con latencia real
medida por etapa. La segmentación es por frase (pausa de 250 ms tras `?`/`!`, 400 ms tras un punto, 700 ms si no), no palabra a palabra — ver
[docs/LIMITATIONS.md](docs/LIMITATIONS.md). `HomeServerEngine` (Fase 2, servidor en casa) sigue
siendo un stub sin implementar. Detalle completo del estado, arquitectura y backlog priorizado
en [PROJECT_STATUS.md](PROJECT_STATUS.md). Ver [docs/ROADMAP.md](docs/ROADMAP.md) para las fases
siguientes.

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
git clone https://github.com/Raulman08/Traductor-Tiempo-Real.git
cd Traductor-Tiempo-Real/TranslatorApp
xcodegen generate
open TranslatorApp.xcodeproj
```

Si ya tienes el repo clonado de antes, basta con `git pull` en vez de clonar de nuevo (y
`xcodegen generate` otra vez solo si cambió `project.yml` o la lista de archivos).

En Xcode: selecciona tu iPhone como destino, cambia el *Team* de firma en **Signing &
Capabilities** por tu Apple ID personal, y pulsa Run. Pasos detallados (primera vez, confianza
del certificado en el iPhone, etc.) en [docs/SETUP.md](docs/SETUP.md).

## Documentación

- [PROJECT_STATUS.md](PROJECT_STATUS.md) — estado actual, arquitectura, deuda técnica y backlog
  priorizado (el más completo y al día).
- [docs/MEJORAS.md](docs/MEJORAS.md) — plan de mejoras en curso: qué está hecho, qué falta y
  cómo probar cada paso. **Empieza aquí para continuar el trabajo.**
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — módulos, flujo de audio, diagrama del pipeline.
- [docs/ENGINES.md](docs/ENGINES.md) — contrato `TranslationEngine` y cómo añadir un motor nuevo.
- [docs/DECISIONS.md](docs/DECISIONS.md) — decisiones de diseño, con fuentes verificadas.
- [docs/LIMITATIONS.md](docs/LIMITATIONS.md) — limitaciones conocidas.
- [docs/ROADMAP.md](docs/ROADMAP.md) — fases del proyecto y su estado.
- [docs/SETUP.md](docs/SETUP.md) — preparar el Mac, firmar la app, instalarla en el iPhone.

## Qué la diferencia

Funciona con **cualquier auricular** (Bluetooth de cualquier marca o con cable) **o sin
auriculares**, por el altavoz — no exige AirPods como la Traducción en directo de Apple. Todo
corre en el iPhone, sin conexión ni coste. Además: chat con toda la conversación, responder
hablando, resumen y preguntas con IA, aprender inglés con tus frases. Ver
[docs/MEJORAS.md](docs/MEJORAS.md).

## Restricciones del proyecto

Cero dependencias de pago, ninguna API en la nube de pago. Sin clonación de voz todavía.
