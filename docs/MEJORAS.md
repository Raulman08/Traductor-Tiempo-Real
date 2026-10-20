# Plan de mejoras (rendimiento + funcionalidades)

Documento vivo para continuar el trabajo paso a paso. Se va de uno en uno, en el orden de la
tabla: cada paso se implementa, se prueba en el iPhone y solo entonces se pasa al siguiente.
Origen: revisión del proyecto del 20/10/2026.

**Restricciones:** cero coste (sin APIs de pago), todo en el iPhone. El código se escribe desde
el servidor Linux (sin compilador Swift): **cada paso queda "pendiente de compilar y probar"
hasta que se confirme en el Mac/iPhone.**

## Estado

| # | Mejora | Tipo | Estado |
|---|---|---|---|
| 1 | Cancelación de eco + un solo `AVAudioEngine` | Rendimiento / fiabilidad | **Hecho en código — pendiente de compilar y probar** |
| 2 | Medir la latencia percibida (fin de frase → primer sonido) | Rendimiento | Pendiente |
| 3 | Cortar la frase por puntuación, no solo por pausa de 700 ms | Rendimiento | Pendiente |
| 4 | Glosario personal (`contextualStrings`) | Calidad | Pendiente |
| 5 | Ritmo de voz adaptativo si se acumulan frases | Rendimiento | Pendiente |
| 6 | `SpeechAnalyzer` (iOS 26) en vez de `SFSpeechRecognizer` | Rendimiento | Pendiente — **necesita saber la versión de iOS del iPhone** |
| 7 | Resumen y preguntas sobre la conversación (Foundation Models) | Funcionalidad diferencial | Pendiente — **necesita iOS 26 + iPhone con Apple Intelligence** |
| 8 | Arrancar sin abrir la app (Centro de Control, botón de Acción, Siri) + Live Activity | Funcionalidad | Pendiente |
| 9 | Frases rápidas para responder en inglés por el altavoz | Funcionalidad | Pendiente |
| 10 | Modos de contexto (médico, trabajo, viaje): glosario + frases rápidas | Funcionalidad | Pendiente (depende de 4 y 9) |
| 11 | Marcar palabras dudosas (confianza del reconocedor) | Funcionalidad | Pendiente |
| 12 | Aprender inglés: tarjetas de repaso desde el historial | Funcionalidad | Pendiente |
| 13 | Buscar en el historial, exportar a texto/PDF, compartir | Funcionalidad | Pendiente |

**Contexto de mercado:** iOS 26 trae "Traducción en directo" con AirPods, que cubre el núcleo de
esta app (escuchar inglés → oír español). Lo que la hace distinta tiene que venir de los pasos
7-12, no de la traducción en sí. (Pendiente de confirmar con los AirPods y el iOS del usuario.)

---

## 1. Cancelación de eco + un solo `AVAudioEngine`

### Problema

- Sin auriculares, la sesión de audio saca la voz por el altavoz (`.defaultToSpeaker`). El
  micrófono la volvía a captar y el reconocedor en inglés intentaba transcribir el español
  traducido (bucle de eco).
- Captura y reproducción usaban dos `AVAudioEngine` distintos (`AudioCaptureManager` y
  `AudioPlaybackManager`): más consumo, y la cancelación de eco de Apple no puede funcionar
  porque necesita ver la salida y la entrada en el mismo motor.

### Qué se ha hecho

- Nuevo `TranslatorApp/Sources/Audio/AudioEngineManager.swift`, que sustituye a los dos
  anteriores (borrados):
  - Un solo `AVAudioEngine`: tap en el nodo de entrada + `AVAudioPlayerNode` hacia el mezclador.
  - `inputNode.setVoiceProcessingEnabled(true)` antes de arrancar: cancelación de eco, supresión
    de ruido y control de ganancia de Apple. Si falla, sigue sin él (no bloquea la sesión).
  - El reproductor se conecta con un formato fijo (22.050 Hz mono, el habitual de
    `AVSpeechSynthesizer`). Si una voz entrega otro formato, se convierte con
    `AVAudioConverter` en vez de reconectar el grafo con el motor en marcha.
  - Interruptor `AudioEngineManager.voiceProcessingEnabled` para comparar con y sin procesado.
- `SessionViewModel`: usa `audio: AudioEngineManager` en vez de `capture` + `playback`. La
  reproducción ya no arranca "perezosamente" con el primer buffer (`playbackStarted` eliminado):
  arranca junto con la captura.
- Docs actualizadas: `ARCHITECTURE.md` (flujo, diagrama, tabla de módulos), `ENGINES.md`,
  `LIMITATIONS.md`, `PROJECT_STATUS.md`.

### Cómo probarlo en el iPhone

En el Mac: `git pull`, `cd TranslatorApp && xcodegen generate` (cambió la lista de archivos),
Run.

1. **Compila sin errores.** Si falla algo de concurrencia en `AudioEngineManager.convert(_:)`
   (el bloque de `AVAudioConverter`), pásame el error tal cual.
2. **Con auriculares:** funciona igual que antes (se oye la traducción, no se pierde la primera
   frase).
3. **Sin auriculares (altavoz):** hablar en inglés cerca del iPhone. La traducción sale por el
   altavoz y **no** debe aparecer el español transcrito como si fuera inglés en la tarjeta de
   arriba.
4. **Volumen:** el procesado de voz puede bajar algo el volumen de salida. Anotar si se oye
   demasiado bajo.
5. **Calidad del reconocimiento a distancia:** si con el procesado reconoce peor que antes a
   alguien a 1-2 m, probar con `voiceProcessingEnabled = false` y comparar.

### Si no funciona

- **"Build input files cannot be found: …/AudioCaptureManager.swift" (o `AudioPlaybackManager`)**
  (visto el 20/10/2026): el `.xcodeproj` es anterior al `git pull` y sigue apuntando a los
  archivos borrados. Cerrar Xcode, `cd TranslatorApp && rm -rf TranslatorApp.xcodeproj &&
  xcodegen generate`, reabrir y Run. Pasa siempre que se añaden o quitan archivos `.swift`.
- **Sigue habiendo eco por el altavoz:** añadir una red de seguridad por software: descartar lo
  que llegue al reconocedor mientras el reproductor está sonando y la salida es el altavoz.
- **Se oye cortado o con clics:** el formato de la voz no es 22.050 Hz mono y la conversión por
  buffer mete cortes; cambiar `playbackFormat` al formato real de la voz (verlo con un `print` de
  `buffer.format` en `enqueue`).
- **Silencio total al reproducir:** revisar que `audio.start()` no lance; un fallo del procesado
  de voz debería ignorarse, no impedir el arranque.

---

## Siguiente paso: 2. Medir la latencia percibida

Idea (aún sin implementar):

- `LatencyRecorder.totalDuration` suma todas las etapas, incluida `capture` (= lo que dura la
  frase hablada), así que el total sale inflado. La etapa `audioOutput` solo mide cuánto tarda en
  encolarse el buffer, no cuándo suena.
- Añadir una métrica principal: **"fin de la frase → primer sonido"**: desde el último cambio de
  texto del reconocedor (`lastUpdateTime` en `OnDeviceEngine`) hasta que el primer buffer de esa
  frase empieza a sonar (callback de `scheduleBuffer` o tiempo de render del reproductor).
- Mostrarla como cifra principal en el desplegable de latencia y quitar `capture` del total.
- Sin esta medida no se puede comprobar si los pasos 3, 5 y 6 mejoran algo.
