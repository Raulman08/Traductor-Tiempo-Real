# Limitaciones conocidas

## Latencia

El cero absoluto no existe: la traducción necesita oír parte de la frase antes de poder
traducirla. Objetivo realista: **menos de 3 s** de extremo a extremo; los mejores sistemas
actuales rondan los 2-4 s. Bluetooth añade unos 100-200 ms adicionales por sí solo, más si se
usara el micrófono de los auriculares (que, de todas formas, no se usa — ver más abajo).

## Micrófono

iOS tiende a usar el micrófono de los auriculares Bluetooth en cuanto se conectan. Hay que
forzar el micrófono integrado con `AVAudioSession.setPreferredInput` (`AudioSessionConfigurator`)
o la app acabaría escuchando al usuario en vez de a la otra persona. El ruido ambiente empeora
mucho el reconocimiento de voz, sobre todo porque se depende del mic integrado y no de uno más
cercano a quien habla. Sin auriculares, el eco del altavoz se evita ignorando el micrófono mientras
suena la traducción (`AudioEngineManager`); el procesado de voz de Apple (cancelación de eco y
supresión de ruido reales) se probó y dejó el micrófono muerto — ver [MEJORAS.md](MEJORAS.md) §1.

## `SFSpeechRecognizer`

- Las solicitudes basadas en buffer (`SFSpeechAudioBufferRecognitionRequest`) tienen un límite de
  sesión de ~1 minuto; `OnDeviceEngine` reabre la solicitud periódicamente (`scheduleRenewal()`,
  cada 50 s) y también cada vez que se cierra una frase (`commitSegment()`).
- El reconocimiento on-device (`requiresOnDeviceRecognition = true`, necesario por la restricción
  de coste cero) exige que el modelo del idioma esté descargado en el dispositivo; no está
  garantizado que lo esté justo tras instalar la app.
- **Confirmado en Fase 1:** reutilizar la misma instancia de `SFSpeechRecognizer` a través de
  varios ciclos de parar/iniciar la dejaba de invocar al `resultHandler` sin avisar de ningún
  error. Arreglo: se crea una instancia nueva en cada `start()` (igual que el
  `AVAudioEngine` de `AudioEngineManager`, con el mismo síntoma).
- Fuente: ver [DECISIONS.md](DECISIONS.md) §SFSpeechRecognizer.

## Framework Translation

Confirmado en Fase 1: la única vía para obtener una `TranslationSession` sigue siendo el
modificador SwiftUI `.translationTask` (iOS 18+); no hay inicializador imperativo. `OnDeviceEngine`
depende de una vista SwiftUI oculta montada en `ContentView` (`TranslationSessionHost`) que drena
peticiones a través de `TranslationBridge`, un puente `AsyncStream` + `CheckedContinuation` — ver
[ENGINES.md](ENGINES.md).

Bajo Swift 6 con comprobación estricta de concurrencia, `TranslationSession` no está auditado
como `Sendable`; hubo que importar el framework con `@preconcurrency import Translation` para
evitar errores de compilación ("Sending 'session' risks causing data races").

## `AVSpeechSynthesizer`

Las voces en español "default" (sin descarga) suenan notablemente peor que las "enhanced" o
"premium", que el usuario tiene que descargar a mano desde Ajustes — la app no puede forzar esa
descarga ni empaquetarlas. `OnDeviceEngine` sí elige automáticamente la de mejor calidad **ya
instalada** (`AVSpeechSynthesisVoice.speechVoices()`, filtrando por idioma y quedándose con la de
mayor `.quality`), pero si el usuario no ha descargado ninguna "enhanced"/"premium" seguirá
sonando robótica.

## Traducción por frase, no simultánea

`OnDeviceEngine` traduce por frase, no palabra a palabra mientras se habla: el reconocimiento en
streaming reenvía el texto acumulado completo en cada actualización parcial (no solo la palabra
nueva), así que traducir en cada actualización releía la frase entera desde el principio cada
vez. La solución (`commitSegment()`/`scheduleSegmentCommit(after:)`) espera una pausa breve sin
palabras nuevas y trata lo acumulado hasta ahí como una frase cerrada: 250 ms si el reconocedor
ya ha puesto `?` o `!` al final (`addsPunctuation`), 400 ms si ha puesto `.`, 700 ms si no — ver
[MEJORAS.md](MEJORAS.md) §3.

Se probó también cortar por longitud (sin esperar pausa, para no tener que esperar a que termine
una frase larga) y se descartó: el framework Translation traduce cada trozo sin el contexto del
resto de la frase, y el resultado sale notablemente peor (casi palabra por palabra). Mejor algo
más de espera que una traducción mala.

Traducción realmente simultánea (sin esperar ninguna pausa, con corrección en caliente si el
reconocimiento revisa palabras anteriores) necesitaría un motor de traducción simultánea de
verdad — no es alcanzable con SFSpeechRecognizer + Translation framework sin perder calidad.
Candidato natural para la Fase 2 (servidor propio con un modelo pensado para esto, p. ej.
Seamless Streaming).

## Calidad de la Opción B (`OnDeviceEngine`)

Voz robótica (salvo descarga manual de voces mejores) y traducción más básica que la del
servidor. Su valor es validar el flujo de extremo a extremo con rapidez y funcionar sin conexión,
no la calidad final. Confirmado en Fase 1, probado en dispositivo real.

## Clonación de voz

No es posible en el iPhone; solo llegará con `HomeServerEngine` (Fase 3). Requiere guardar los
primeros segundos de voz de cada interlocutor para extraer el timbre — con las implicaciones de
privacidad que eso conlleva (ver más abajo).

## Distribución

Con cuenta Apple gratuita, la app solo se instala en el iPhone propio desde Xcode y el perfil de
firma caduca cada 7 días (hay que reinstalar desde el Mac). Una beta con terceros necesita
TestFlight, que requiere una cuenta de desarrollador de pago (99 $/año) — Fase 4.

## Infraestructura

Se necesita un Mac con Xcode para compilar; este repositorio se escribe desde un servidor Linux,
así que el `.xcodeproj` se genera con XcodeGen en el Mac, nunca se versiona (ver
[DECISIONS.md](DECISIONS.md) y [SETUP.md](SETUP.md)).

## Privacidad y legal

Grabar conversaciones y, más adelante, clonar voces tiene implicaciones de RGPD y de
consentimiento del interlocutor. Pendiente de definir cómo se informará a la otra persona de que
está siendo grabada y traducida — no resuelto en este repo todavía.

## Datos aún desconocidos

- Especificaciones del servidor de casa (GPU, VRAM, RAM) — necesarias para elegir modelos en la
  Fase 2 (`HomeServerEngine`).
- ~~Modelo de iPhone y versión de iOS~~: **iPhone 16 Pro Max, iOS 27.0.1, con Apple
  Intelligence** (confirmado el 21/10/2026). Las APIs de iOS 26 (`SpeechAnalyzer`, Foundation
  Models) están disponibles.
- Experiencia previa del usuario en Swift — este proyecto se ha planteado con poca experiencia previa en Swift.
