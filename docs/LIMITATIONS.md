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
cercano a quien habla.

## `SFSpeechRecognizer`

- Las solicitudes basadas en buffer (`SFSpeechAudioBufferRecognitionRequest`) tienen un límite de
  sesión de ~1 minuto; hay que reabrir la solicitud periódicamente durante una conversación larga.
- El reconocimiento on-device (`requiresOnDeviceRecognition = true`, necesario por la restricción
  de coste cero) exige que el modelo del idioma esté descargado en el dispositivo; no está
  garantizado que lo esté justo tras instalar la app.
- Fuente: ver [DECISIONS.md](DECISIONS.md) §SFSpeechRecognizer.

## Framework Translation

Solo se ha encontrado una vía documentada para obtener una `TranslationSession`: el modificador
SwiftUI `.translationTask`, desde iOS 18. No hay (a fecha de esta investigación, 2026-10-14) un
inicializador puramente imperativo. Esto obliga a `OnDeviceEngine` a depender de una vista
SwiftUI aunque el resto del motor sea imperativo. Reverificar en Fase 1 contra la documentación
vigente en ese momento — ver [DECISIONS.md](DECISIONS.md).

## `AVSpeechSynthesizer`

Las voces en español "default" (sin descarga) suenan notablemente peor que las "enhanced" o
"premium", que el usuario tiene que descargar a mano desde Ajustes — la app no puede forzar esa
descarga ni empaquetarlas. La beta sonará robótica salvo que se documente ese paso al usuario.

## Calidad de la Opción B (`OnDeviceEngine`)

Voz robótica (salvo descarga manual de voces mejores) y traducción más básica que la del
servidor. Su valor es validar el flujo de extremo a extremo con rapidez y funcionar sin conexión,
no la calidad final.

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
- Modelo de iPhone y versión de iOS exactos del usuario — el destino mínimo fijado es iOS 18.0,
  pero no se ha confirmado que el dispositivo real lo cumpla.
- Experiencia previa del usuario en Swift — este proyecto se ha planteado con poca experiencia previa en Swift.
