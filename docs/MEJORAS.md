# Plan de mejoras (rendimiento + funcionalidades)

**Orden acordado (21/10/2026):** primero todo lo de rendimiento (pasos 1-6b), después las
funcionalidades (7 en adelante). **Revisado el mismo día** pensando en el modo de dos iPhones:
ver "Plan revisado" justo debajo de la tabla.

Documento vivo para continuar el trabajo paso a paso. Se va de uno en uno, en el orden de la
tabla: cada paso se implementa, se prueba en el iPhone y solo entonces se pasa al siguiente.
Origen: revisión del proyecto del 20/10/2026.

**Restricciones:** cero coste (sin APIs de pago), todo en el iPhone. El código se escribe desde
el servidor Linux (sin compilador Swift): **cada paso queda "pendiente de compilar y probar"
hasta que se confirme en el Mac/iPhone.**

## Estado

| # | Mejora | Tipo | Estado |
|---|---|---|---|
| 1 | Protección contra eco + un solo `AVAudioEngine` | Rendimiento / fiabilidad | **Hecho — funciona en el iPhone (intento 2, 20/10/2026)** |
| — | Extra: botón para limpiar la pantalla al terminar | Funcionalidad (pedida por el usuario) | **Hecho — funciona en el iPhone (20/10/2026)** |
| 2 | Medir la latencia percibida (fin de frase → primer sonido) | Rendimiento | **Hecho — funciona en el iPhone (21/10/2026)**. Línea base: medio 1,2 s, peor 2,3 s |
| 3 | Cortar la frase por puntuación, no solo por pausa de 700 ms | Rendimiento | **Probado (medio 0,6 s, peor 0,9 s) pero cortaba frases → ajuste a 400 ms tras punto, pendiente de probar** |
| 4 | Glosario personal (`contextualStrings`) | Calidad | **Hecho — funciona en el iPhone, con acierto parcial (21/10/2026)** |
| 5 | Ritmo de voz adaptativo si se acumulan frases | Rendimiento | **Hecho en código — pendiente de compilar y probar** |
| 6 | `SpeechAnalyzer` (iOS 26) en vez de `SFSpeechRecognizer` | Rendimiento | **Revertido (21/10/2026)**: lento, bloqueó la app y tras desactivarlo no traducía. Código vuelto al estado del paso 5 (`41bad89`). Aparcado |
| — | **Bug: la app se congela al pulsar Detener** | Fiabilidad | **Resuelto — confirmado en el iPhone (21/10/2026)** (ver §5 "Bug: congelación al Detener") |
| 7 | Resumen y preguntas sobre la conversación (Foundation Models) | Funcionalidad diferencial | **Hecho — funciona muy bien en el iPhone (21/10/2026)** |
| — | Traducción rota tras el paso 6 (idioma `en` rechazado) | Fiabilidad | **Resuelto**: al revertir el paso 6 vuelve a traducir (21/10/2026) |
| 6b | Precalentar traducción y voz + activar el audio fuera del hilo principal | Rendimiento | **Hecho — el usuario nota mejor rendimiento (21/10/2026)**. Sin cifras todavía |
| — | **Rediseño tipo chat** (pedido por el usuario): toda la conversación en pantalla, inglés arriba y español debajo | Funcionalidad / interfaz | **Hecho — al usuario le gusta (21/10/2026)**. Backup de las tarjetas: rama `backup/tarjetas-2026-10-21` |
| — | Seleccionar varias conversaciones guardadas y eliminarlas a la vez | Funcionalidad (pedida por el usuario) | **Hecho — funciona en el iPhone (21/10/2026)** |
| 8 | Arrancar sin abrir la app (Centro de Control, botón de Acción, Siri) + Live Activity | Funcionalidad | **8a: compila y el atajo aparece en Atajos (21/10/2026); sin probar a fondo (botón de Acción, app cerrada, Siri) — aparcado por decisión del usuario.** 8b (Centro de Control + Live Activity): **hecho en la rama `speechanalyzer` el 23/10/2026, sin compilar** |
| 11 | Marcar palabras dudosas (confianza del reconocedor) | Funcionalidad | **Compila y no rompe nada; todavía no ha salido ninguna palabra en naranja** (22/10/2026). El usuario avisará si sale |
| 12 | Aprender inglés: tarjetas de repaso desde el historial | Funcionalidad | **Hecho — funciona en el iPhone (22/10/2026)**, incluido el repaso hablado |
| — | Cabecera: menú ⋯ en vez de iconos sueltos | Interfaz (pedida por el usuario) | **Hecho — funciona (22/10/2026)** |
| — | Menú lateral a pantalla completa en vez del flotante | Interfaz (pedida por el usuario) | **Hecho — el usuario se queda con este (22/10/2026)**. Backup del flotante: carpeta `backup-menu-flotante-2026-10-22/` y rama `backup/menu-flotante-2026-10-22` |
| — | Editar frases a mano (en vivo y en el historial) | Funcionalidad (pedida por el usuario) | **Hecho — funciona (22/10/2026)** |
| — | Botón de pausa (pausar sin terminar la conversación) | Funcionalidad (pedida por el usuario) | **Hecho — funciona, incluidos los arreglos (22/10/2026)** |
| — | Rendimiento: animaciones, redibujado del chat, desplazamiento, PDF, guardado en disco | Rendimiento | **Hecho (22/10/2026)** |
| — | **Modo de dos iPhones** (prototipo) | Funcionalidad | **Hecho — probado con dos iPhones, incluidos los arreglos ("Mantener para hablar", micro que se quedaba mudo, nombre "Con…") (22/10/2026)** |
| — | Repaso: guardar solo una parte de una frase (palabras o un trozo) | Funcionalidad (pedida por el usuario) | **Hecho — funciona (22/10/2026)** |
| — | Bug: con auriculares, la respuesta en inglés sonaba bajito por el auricular de llamadas | Fiabilidad | **Resuelto — confirmado (22/10/2026)** |
| — | Batería: exploración de cómo bajar la CPU | Rendimiento | **Análisis hecho** (ver al final) |
| — | **Batería: puerta de voz (VAD)** + anillos solo con voz + voz cercana en dos iPhones | Rendimiento | **Hecho; ajustada (4 s, pre-escucha 1 s) tras perderse el principio de las frases — pendiente de probar** |
| — | **Reconocimiento continuo** (como el Traducir de Apple) en vez de reiniciarlo en cada frase | Rendimiento / calidad | **Hecho en código — pendiente de probar** (ver "Principio de las frases…") |
| — | Bug: al abrir la app sale el aviso de idiomas del sistema | Interfaz | **Volvió a salir → 3er arreglo en código, pendiente de probar** (ver "Principio de las frases…") |
| — | **Bug: el botón Iniciar se queda en blanco antes de ponerse verde** | Fiabilidad | **Resuelto (2º intento) — confirmado (22/10/2026)** |
| — | Añadir palabras a mano al Repaso, con pronunciación y significado | Funcionalidad (pedida por el usuario) | **Hecho — funciona (22/10/2026)** |
| 13 | Buscar en el historial, exportar a texto/PDF, compartir | Funcionalidad | **Hecho — funciona (22/10/2026)** |

## Plan revisado (21/10/2026): pensando en el modo de dos iPhones

Objetivo a futuro (ver `docs/ROADMAP.md`): dos iPhones conectados, cada persona habla en su
idioma y la traducción suena en el otro, con chat compartido.

**Realidad que marca el orden:** para ese modo la otra persona tiene que tener la app. Con la
cuenta gratuita solo se instala en iPhones conectados al Mac del usuario (y caduca a los 7
días); para desconocidos hace falta TestFlight/App Store (cuenta de pago, fase 4). Así que
durante bastante tiempo el uso real será **un solo iPhone**: priorizar lo que sirve en los dos
modos. Para probar el modo de dos iPhones: **el iPhone de la pareja del usuario**, más adelante.

Revisión de lo pendiente:

| Mejora | Con dos iPhones | Decisión |
|---|---|---|
| 9. Frases rápidas | Pierde casi todo el sentido (el otro ya oye tu traducción) | **Sustituida por "Responder hablando"; eliminada del plan (22/10/2026)** |
| 8b. Centro de Control + pantalla de bloqueo | Sigue sirviendo | Mantener, prioridad baja |
| 10. Modos de contexto | El glosario por modo sí; las frases rápidas no | **Eliminada del plan por el usuario (22/10/2026)** |
| 11. Palabras dudosas | Más útil todavía (no ves el original del otro iPhone) | Mantener |
| 12. Aprender inglés | Independiente | Mantener, prioridad baja |
| 13. Buscar y exportar | Sirve (cada uno guarda su copia) | Mantener |

**"Responder hablando"** (sustituye al 9): mantener pulsado un botón, hablar en español al
micrófono del iPhone, y al soltar suena en inglés por el altavoz. Es la misma cadena que
necesita el modo de dos iPhones (español → inglés → voz) sin la conexión: útil ya con un iPhone
y base directa del modo de dos.

**Nuevo orden:**

1. Cerrar pruebas pendientes del usuario: ajuste del paso 3 (400 ms tras punto) y paso 5 (ritmo
   adaptativo, monólogo de 30-60 s).
2. **Preparación: sentido de traducción configurable + quién habla en cada frase.** Hecho y
   probado (todo sigue igual, 21/10/2026).
3. **Responder hablando** (sustituye al 9). Hecho y probado: funciona bien (22/10/2026).
4. 11 (palabras dudosas) ← en curso; después **12 (aprender inglés)**, adelantado por petición
   del usuario (22/10/2026); luego 13 (buscar y exportar).
5. Prototipo del modo de dos iPhones (MultipeerConnectivity: wifi/Bluetooth directo, gratis,
   sin servidor). Necesita el segundo iPhone.
6. Después: 12 y 8b. (Los pasos 9 —frases rápidas— y 10 —modos de contexto— se eliminaron del
   plan a petición del usuario el 22/10/2026; el 9 ya lo cubre "Responder hablando".)

**Contexto de mercado:** iOS 26 trae "Traducción en directo" con AirPods, que cubre el núcleo de
esta app (escuchar inglés → oír español). Lo que distingue a esta app:

1. **Hardware (apunte del usuario, 22/10/2026):** la de Apple, según lo que ha publicado Apple
   (no comprobado en este proyecto), **exige AirPods compatibles** (AirPods Pro 2/3 o AirPods 4
   con cancelación de ruido) y un iPhone con Apple Intelligence. **Esta app funciona con
   cualquier auricular** (Bluetooth de cualquier marca o con cable) **o sin auriculares**, por
   el altavoz (con la protección contra eco del paso 1). La traducción en sí funciona en
   cualquier iPhone con iOS 18; solo las funciones de IA (resumen, preguntas, explicaciones)
   necesitan Apple Intelligence.
2. **Funcionalidades:** pasos 7-12 y lo añadido después — resumen y preguntas con IA,
   "Responder hablando" por el altavoz, chat con toda la conversación, palabras dudosas,
   aprender inglés con repaso hablado, editar frases, buscar y exportar.

Para la presentación de la app (fase 4, App Store) esto es el argumento principal: "traduce con
los auriculares que ya tienes".

---

## 1. Protección contra eco + un solo `AVAudioEngine`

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

### Intento 1 (20/10/2026) — FALLÓ en el iPhone

Compiló (tras regenerar el `.xcodeproj`), pero: al pulsar Iniciar el micrófono se activaba y, **en
cuanto se empezaba a hablar, dejaba de captar** y no se reconocía nada.

Sospecha principal (no confirmada con logs): el procesado de voz (`setVoiceProcessingEnabled`)
hace que iOS reconfigure la E/S de audio, y iOS **para el motor por su cuenta**
(`AVAudioEngineConfigurationChange`). El código no escuchaba esa notificación, así que el
motor se quedaba parado sin ningún error visible.

### Intento 2 (20/10/2026) — FUNCIONA (confirmado por el usuario)

- `AudioEngineManager.voiceProcessingEnabled = false`: procesado de voz de Apple desactivado.
- **Eco por software en su lugar:** si la salida es el altavoz del iPhone (sin auriculares),
  mientras suena la traducción los buffers del micrófono no se pasan al reconocedor. Se cuenta
  cuántos buffers de traducción quedan por sonar (`pendingPlayback`, con
  `scheduleBuffer(…completionCallbackType: .dataPlayedBack)`). Con auriculares no se descarta
  nada. Coste: sin auriculares, lo que diga la otra persona *mientras suena la traducción* se
  pierde (aceptable: el uso previsto es con auriculares).
- **`AVAudioEngineConfigurationChange`:** si iOS para el motor, `SessionViewModel` recrea todo
  (`recoverPipeline()`, igual que tras una llamada). Protege también ante otras
  reconfiguraciones del sistema, no solo el procesado de voz.

Si con esto **sigue** fallando, la causa no era el procesado de voz sino el motor único
(entrada + salida en el mismo `AVAudioEngine`). Plan B: volver a dos motores separados (como
antes del paso 1, `git show 12b1710~2 -- TranslatorApp/Sources/Audio`) conservando la protección
por software contra el eco.

Pendiente para más adelante: volver a probar el procesado de voz con
`voiceProcessingEnabled = true` ahora que hay recuperación ante `ConfigurationChange`.

### Cómo probarlo en el iPhone

En el Mac: `git pull`, `cd TranslatorApp && xcodegen generate` (cambió la lista de archivos),
Run.

1. **Compila sin errores.** Si falla algo de concurrencia en `AudioEngineManager`, pásame el
   error tal cual. (Ahora solo hace falta `git pull`, no cambió la lista de archivos.)
2. **El micrófono sigue captando mientras hablas** (lo que falló en el intento 1): la tarjeta de
   inglés se va rellenando y llega la traducción.
3. **Con auriculares:** funciona igual que antes (se oye la traducción, no se pierde la primera
   frase).
4. **Sin auriculares (altavoz):** hablar en inglés cerca del iPhone. La traducción sale por el
   altavoz y **no** debe aparecer el español transcrito como si fuera inglés en la tarjeta de
   arriba.
5. **Parar e iniciar varias veces** seguidas: el micrófono vuelve a funcionar cada vez.

### Si no funciona

- **"Build input files cannot be found: …/AudioCaptureManager.swift" (o `AudioPlaybackManager`)**
  (visto el 20/10/2026): el `.xcodeproj` es anterior al `git pull` y sigue apuntando a los
  archivos borrados. Cerrar Xcode, `cd TranslatorApp && rm -rf TranslatorApp.xcodeproj &&
  xcodegen generate`, reabrir y Run. Pasa siempre que se añaden o quitan archivos `.swift`.
- **Sigue habiendo eco por el altavoz:** el final de la frase traducida rebota en la sala un
  instante después de `.dataPlayedBack`; añadir un margen de ~300 ms tras el último buffer.
- **Se oye cortado o con clics:** el formato de la voz no es 22.050 Hz mono y la conversión por
  buffer mete cortes; cambiar `playbackFormat` al formato real de la voz (verlo con un `print` de
  `buffer.format` en `enqueue`).
- **Silencio total al reproducir:** revisar que `audio.start()` no lance.
- **El micro sigue muriendo al hablar:** plan B de arriba (volver a dos motores).

---

## Extra: botón para limpiar la pantalla

### Problema

Al pulsar "Detener", la última frase en inglés, su traducción y el historial de 5 frases se
quedaban en pantalla hasta la siguiente sesión.

### Qué se ha hecho

- `SessionViewModel.clearConversation()`: vacía transcript, traducción, historial en pantalla
  y latencias. Solo con la sesión parada (si se llamara escuchando, vaciaría `exchanges` antes de
  que se guarde la conversación al parar).
- `SessionViewModel.hasConversationOnScreen`: si queda algo que limpiar.
- `ContentView`: icono `eraser` en la cabecera, entre "EN → ES" y el reloj de conversaciones
  guardadas. Solo aparece con la sesión parada y algo en pantalla; vibración ligera al limpiar.
- **No pide confirmación** a propósito: no borra nada guardado. La conversación ya se guardó
  entera en `ConversationStore` al pulsar "Detener" y sigue en "Conversaciones guardadas".
  Si hay un aviso de error (p. ej. permiso de micrófono denegado), se mantiene: el botón limpia
  la conversación, no el estado de error.

### Resultado

**Confirmado por el usuario (20/10/2026): funciona bien en el iPhone.**

### Cómo probarlo

`git pull` y Run (no hay archivos nuevos, no hace falta regenerar).

1. Iniciar, hablar un par de frases, Detener → aparece el icono de la goma en la cabecera.
2. Pulsarlo → las tarjetas quedan vacías, el icono desaparece y vibra.
3. Abrir el reloj (conversaciones guardadas) → la conversación sigue ahí.
4. Mientras escucha, el icono no debe aparecer.

---

## 2. Medir la latencia percibida

### Problema

- `LatencyRecorder.totalDuration` sumaba todas las etapas, incluida `capture` (= lo que dura la
  frase hablada, no es espera), y las etapas se solapan cuando hay frases en cola: el total no
  significaba nada. (No se mostraba en pantalla, pero era la "cifra global".)
- `audioOutput` medía cuánto tardaba en *programarse* el buffer (microsegundos), no cuándo
  suena: con frases en cola, la traducción puede tardar segundos en oírse y no se veía.

### Qué se ha hecho

- **Métrica principal: retraso percibido** = desde la última palabra reconocida de la frase
  (`lastUpdateTime` en `OnDeviceEngine.commitSegment()`) hasta que el primer buffer de su
  traducción **empieza a sonar**.
  - `TranslationEngineEvent.synthesizedAudio` lleva ahora `phraseEndedAt` (solo en el primer
    buffer de cada frase; `nil` en el resto).
  - `AudioEngineManager.enqueue(_:onStartedPlaying:)`: con `.dataPlayedBack` (incluye la
    latencia de salida) menos lo que dura el buffer = cuándo empezó a sonar.
  - `SessionViewModel` cruza los dos y lo guarda en `LatencyRecorder.recordPerceivedDelay`.
    Ignora los callbacks que llegan tras pulsar Detener (el reproductor los dispara al parar,
    pero eso no ha sonado).
- `audioOutput` redefinido: primer buffer listo → empieza a sonar (cola + salida).
- `LatencyRecorder`: `lastPerceivedDelay`, `averagePerceivedDelay`, `worstPerceivedDelay`;
  `totalDuration` eliminado.
- UI ("Detalles técnicos"): la etiqueta muestra el retraso de la última frase sin abrir el
  desplegable (`Detalles técnicos · retraso 1,8 s`). Dentro: última, media y peor de la sesión,
  y el desglose por etapa con nombres en español y en segundos con un decimal.

### Cómo probarlo

`git pull` y Run (no hay archivos nuevos).

1. Hablar 5-10 frases normales con auriculares → en "Detalles técnicos" aparece el retraso y
   se actualiza en cada frase.
2. **Apuntar aquí la línea base** (retraso medio y peor) — es la referencia para los pasos 3,
   5 y 6. Ver "Línea base" abajo.
3. Hablar varias frases seguidas sin pausas → "Cola + salida" y el peor retraso deben subir
   (las frases se encolan). Si no suben, la medida está mal.
4. Detener: las cifras se quedan; la goma (limpiar) las borra.

### Línea base (21/10/2026, medida por el usuario en el iPhone)

Sesión de **5 frases cortas**:

| Medida | Valor |
|---|---|
| Retraso última frase | 0,8 s |
| **Retraso medio** | **1,2 s** |
| Peor retraso | 2,3 s |

- Ya por debajo del objetivo de `LIMITATIONS.md` (< 3 s; los mejores sistemas rondan 2-4 s).
- La diferencia entre la última (0,8 s) y el peor (2,3 s) apunta a que alguna frase esperó en cola
  detrás de la anterior, o a una traducción lenta. No se apuntó el desglose por etapas.
- Sin anotar: si fue con auriculares Bluetooth o por el altavoz, ni el desglose. Para comparar los
  pasos siguientes, repetir en las mismas condiciones (5 frases cortas) y, si se puede, apuntar el
  desglose de una frase.
- Los 700 ms de pausa fija para cerrar la frase son, con mucho, la mayor parte de los 0,8 s de la
  mejor frase: el paso 3 ataca justo eso.

### Advertencia de precisión

- El fin de frase es la última palabra **reconocida**, no la última que se dijo: el reconocedor
  va algo por detrás de la voz, así que el retraso real es un poco mayor (decenas de ms).
- La latencia del Bluetooth está incluida solo en la medida en que iOS la reporte al
  reproductor; con algunos auriculares puede faltar algo.

---

## 3. Cortar la frase por puntuación

### Problema

Cada frase esperaba siempre 700 ms sin palabras nuevas antes de darse por cerrada y mandarse a
traducir. En la línea base del paso 2 (mejor frase 0,8 s), esa pausa era casi todo el retraso.

### Qué se ha hecho (`OnDeviceEngine.swift`)

- `request.addsPunctuation = true`: el reconocedor pone puntos, comas e interrogaciones.
- `pauseBeforeCommit(for:)`: si el texto parcial termina en `.`, `?` o `!`, la espera baja a
  **250 ms** (versión inicial, luego ajustada: ver "Ajuste" abajo); si no, se mantienen los **700 ms** (`silencePause`) como
  respaldo.
- No se corta en el acto (0 ms): el reconocedor a veces pone un punto provisional y lo quita al
  oír la palabra siguiente. Si llega texto nuevo en esos 250 ms, la espera vuelve a empezar.
- Abreviaturas que acaban en punto sin cerrar frase (`Mr.`, `Mrs.`, `Ms.`, `Dr.`, `St.`, `Jr.`,
  `Sr.`, `vs.`) usan la pausa larga.
- Efecto secundario bueno: la traducción recibe frases con su puntuación, lo que debería mejorar
  la calidad (sobre todo las preguntas).

### Cómo probarlo

`git pull` y Run (no hay archivos nuevos).

1. **Mismas condiciones que la línea base:** 5 frases cortas, y anotar si es con auriculares o
   altavoz. Apuntar retraso medio y peor, y comparar con 1,2 s / 2,3 s.
2. Abrir el desglose de una frase: **"Pausa hasta cerrar frase"** debería bajar de ~0,7 s a
   ~0,25 s.
   - Si sigue en ~0,7 s en todas las frases: el reconocedor no pone la puntuación en los
     resultados parciales (solo en el final) y este paso no sirve tal cual. Pásame el dato.
3. **Calidad:** que no se corten frases a la mitad. Probar una frase con pausa interna
   ("I went to the store… and bought some milk") y una con abreviatura ("Mr. Smith is here").
4. La tarjeta de inglés ahora muestra puntuación: es normal.

### Resultado de la 1ª prueba (21/10/2026, 250 ms para todo)

| Medida | Línea base (paso 2) | Paso 3, 250 ms |
|---|---|---|
| Retraso última frase | 0,8 s | 0,4 s |
| **Retraso medio** | **1,2 s** | **0,6 s** (−50 %) |
| Peor retraso | 2,3 s | 0,9 s |

(Sin anotar si fue con auriculares o altavoz.)

**Problema:** a veces corta la frase si hay una pausa para pensar a mitad: "I have to go to the
store… to buy some milk" se traducía como dos frases. El reconocedor pone un punto en "store" en
cuanto hay una pausa, y 250 ms no bastan para que llegue la palabra siguiente.

### Ajuste (21/10/2026) — pendiente de probar

- Tras `.` → **400 ms** (`periodPause`): las pausas para pensar suelen acabar en punto.
- Tras `?` o `!` → se mantienen **250 ms** (`questionPause`): una pregunta o exclamación casi
  nunca sigue tras una pausa.
- Sin puntuación → 700 ms, como antes.
- Retraso medio esperado: ~0,75 s (algo peor que 0,6 s, mucho mejor que 1,2 s).
- Para probarlo: repetir la frase de la tienda varias veces y las 5 frases cortas. Si aún corta,
  subir `periodPause` a 500 ms; si ya no corta nunca, se puede intentar bajar a 350 ms.

### Si sale mal

- **Frases cortadas a la mitad:** subir `periodPause` (ya pasó con 250 ms, ver arriba).
- **No mejora nada:** ver punto 2 de arriba. Alternativa: el paso 6 (`SpeechAnalyzer`, iOS 26)
  detecta el final de frase de forma más fiable.

---

## 4. Glosario personal

### Problema

El reconocedor confunde nombres propios y palabras poco comunes (personas, sitios, jerga del
trabajo) con palabras parecidas, y una palabra mal reconocida da una traducción sin sentido.

### Qué se ha hecho

- `GlossaryStore` (nuevo, `App/GlossaryStore.swift`): lista de términos en `UserDefaults`
  (clave `glossary.terms`), máximo 100 (recomendación de Apple para `contextualStrings`). Ignora
  vacíos y repetidos.
- `GlossaryView` (nuevo, `App/GlossaryView.swift`): pantalla nativa de iOS para añadir (campo de
  texto + "Añadir") y borrar (deslizar). Se abre con el icono del libro
  (`character.book.closed`) en la cabecera, entre la goma y el reloj.
- `OnDeviceEngine.beginRecognition()`: `request.contextualStrings = GlossaryStore.savedTerms()`.
  Se relee en cada frase: lo añadido a mitad de sesión se aplica desde la frase siguiente.
- Decisión: pantalla editable en vez de lista fija en el código. Así el usuario lo ajusta sin
  pasar por el Mac. (Iba a ser la base del paso 10, modos de contexto, eliminado del plan.)

### Cómo probarlo

**Hay archivos nuevos: hay que regenerar el proyecto** (si no, error "cannot find
'GlossaryStore' in scope"):

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

Run. Luego:

1. Buscar una palabra o nombre que hoy reconozca mal (un apellido, una marca, una calle).
   Decirlo en una frase **sin** glosario y apuntar qué entiende.
2. Abrir el libro → añadirlo tal cual se escribe en inglés → Hecho.
3. Repetir la misma frase: debería reconocerlo bien (o mejor). No es infalible: el glosario
   *sesga* al reconocedor, no le obliga.
4. Cerrar la app del todo y volver a abrirla: el glosario sigue ahí.
5. Comprobar que el retraso (paso 2) no sube por tener términos en el glosario.

### Observaciones de prueba (21/10/2026)

- **"Raul" → reconoce "Rahul".** El reconocedor en inglés (en-US) conoce "Rahul" como nombre
  común y lo prefiere a "Raul".
- **Con "Raul" en el glosario: a veces acierta y pone "Raul", a veces sigue poniendo "Rahul".**
  El glosario funciona y compila; el usuario lo da por bueno y se pasa al paso 5.
- **Mejora posible (no hecha, aparcada):** corrección tras el reconocimiento: entradas del tipo
  `Rahul → Raul` que sustituyan la palabra en el texto antes de mostrarlo y traducirlo
  (ampliación de `GlossaryStore`). Retomar si las confusiones de nombres molestan en uso real.

---

## 5. Ritmo de voz adaptativo

### Problema

Si la otra persona habla varias frases seguidas sin pausas, las traducciones se encolan y cada
una suena más tarde que la anterior: el retraso crece sin límite mientras dure el monólogo
(el "peor retraso" del paso 2 sube).

### Qué se ha hecho (`AudioEngineManager.swift`)

- Grafo de reproducción: `player → AVAudioUnitTimePitch → mezclador`. El time-pitch cambia la
  velocidad **sin cambiar el tono** de la voz (no suena "de ardilla").
- `PlaybackQueue` lleva, además del número de buffers pendientes (protección contra eco del paso
  1), **los segundos de audio en cola**. Se actualiza al programar cada buffer y al terminar de
  sonar.
- Velocidad según lo que queda en cola (`speedSteps`):

  | Audio en cola | Velocidad |
  |---|---|
  | < 2 s | 1x (efecto desactivado con `bypass`, sin coste ni latencia) |
  | 2-4 s | 1,15x |
  | ≥ 4 s | 1,3x |

- Decisión: se hace en el reproductor y no en el sintetizador (`AVSpeechUtterance.rate`): así se
  acelera también lo que **ya** está en cola, reacciona al instante y vale para cualquier motor
  (también el futuro `HomeServerEngine`).
- La medida del paso 2 tiene en cuenta la velocidad (un buffer a 1,3x dura menos).

### Cómo probarlo

`git pull` y Run (no hay archivos nuevos).

1. **Frases normales con pausas:** todo suena igual que antes, a velocidad normal.
2. **Monólogo:** leer en voz alta un párrafo en inglés de 30-60 s sin pausas largas. La voz en
   español debería acelerar un poco cuando se acumula y volver a la normalidad al final.
3. Apuntar el **peor retraso** del monólogo con este paso. Para comparar habría que hacer el mismo
   monólogo sin él (`speedSteps = []` en `AudioEngineManager`).
4. **Calidad:** a 1,15x y 1,3x la voz se tiene que entender bien. Si 1,3x es demasiado, bajar a
   1,2x.

### Bug: congelación al Detener (21/10/2026)

**Síntoma:** al pulsar Detener la app se queda congelada y hay que cerrarla.

**Causa (deducida del código, sin captura del depurador):** el callback de "buffer terminado"
del reproductor (`scheduleBuffer(…completionCallbackType: .dataPlayedBack)`) leía y cambiaba el
`AVAudioUnitTimePitch` para ajustar la velocidad. `player.stop()`, llamado desde el hilo
principal en `AudioEngineManager.stop()`, dispara esos callbacks para lo que quedaba en cola y
espera a que terminen; si a la vez el callback toca el grafo de audio, los dos hilos se esperan
mutuamente (*deadlock*). Antes del paso 5 el callback solo actualizaba un contador y Detener
funcionaba (probado con el botón de limpiar).

**Arreglo:**
- El callback ya **no toca el grafo de audio**: solo actualiza `PlaybackQueue` (con lock). La
  velocidad se aplica en el hilo principal (`updateRate(forBacklog:)`, vía
  `DispatchQueue.main.async`). La velocidad actual se guarda en `PlaybackQueue.rate` para no
  leer el `timePitch` desde el callback.
- `PlaybackQueue.isStopped` se marca **antes** de `player.stop()`: los callbacks que llegan
  durante la parada salen sin hacer nada.
- Regla para el futuro (comentada en `enqueue`): **nunca tocar `player`/`timePitch`/`engine`
  desde un callback del reproductor**.

**Resultado: confirmado por el usuario, Detener ya no congela la app (21/10/2026).**

**Para probarlo:** `git pull` y Run (no hay archivos nuevos desde el paso 7; si ya regeneraste
para el paso 7, no hace falta otra vez). Hablar varias frases y pulsar **Detener mientras aún
suena una traducción**, que es el caso que se congelaba. Repetir varias veces. Si se sigue
congelando: con la app congelada, pausa (⏸) en Xcode y captura del **Thread 1**.

### Si sale mal

- **Se oyen artefactos o "metálico" a velocidad normal:** el `bypass` no se está aplicando;
  revisar `applyRate`.
- **Acelera demasiado pronto o demasiado tarde:** ajustar los umbrales de `speedSteps`.
- **No acelera nunca:** con frases normales es lo esperado. Si en un monólogo largo tampoco
  acelera, la cola no llega a 2 s: la traducción va al ritmo de quien habla y este paso no hace
  falta en la práctica.

---

## 6. `SpeechAnalyzer` (iOS 26) — REVERTIDO

> **Estado final (21/10/2026):** a petición del usuario, el código de la app se ha devuelto
> exactamente al estado del paso 5 (commit `41bad89`): sin `SpeechAnalyzerEngine`, sin
> `SpanishSpeechOutput`, `OnDeviceEngine` y `ContentView` como estaban (idiomas `en` → `es`).
> Lo de abajo queda como registro de lo que se intentó.
>
> **Si tras revertir sigue sin traducir**, el problema no es del código sino del iPhone: la
> prueba del motor nuevo descargó modelos de voz (`AssetInventory`) y puede haber dejado el
> sistema de traducción en mal estado. Probar en este orden: (1) reiniciar el iPhone; (2) Ajustes
> → Apps → Traducir → Idiomas descargados: borrar inglés y español y volver a descargarlos;
> (3) borrar la app y reinstalarla desde Xcode.
>
> Si se retoma algún día: hacerlo en una rama aparte, y antes diagnosticar el bloqueo con la
> captura del hilo principal (ver abajo).

iPhone del usuario: **iOS 27.0.1** (confirmado el 21/10/2026), así que la API está disponible.

### Problema

`SFSpeechRecognizer` (motor actual, `OnDeviceEngine`):
- Límite de ~1 minuto por petición: hay que renovarla cada 50 s.
- Tras cada frase se cierra el reconocimiento y se abre uno nuevo. En ese arranque en frío se
  pueden perder o retrasar las primeras palabras de la frase siguiente.
- Sus resultados parciales pueden cambiar palabras ya dichas, y se traducía lo que hubiera al
  cerrar la frase.

### Qué se ha hecho

- **`SpeechAnalyzerEngine`** (nuevo, `Engines/SpeechAnalyzerEngine.swift`): reconoce con
  `SpeechAnalyzer` + `SpeechTranscriber` (en-US, con resultados provisionales).
  - Un único flujo continuo por sesión: sin renovaciones ni reinicios.
  - Convierte el audio del micrófono al formato que pide el analizador (normalmente 16 kHz
    mono), siempre a un buffer nuevo.
  - Muestra en la tarjeta de inglés el texto definitivo + el provisional. **Solo traduce texto
    definitivo** (`isFinal`). La frase se cierra cuando no queda texto provisional, tras la
    misma pausa que el otro motor (`PhrasePause`: 250 ms tras `?`/`!`, 400 ms tras `.`, 700 ms
    si no).
  - La primera vez descarga el modelo de inglés (`AssetInventory`), con el aviso "Descargando el
    modelo de voz en inglés…" en la tarjeta de español.
- **`SpanishSpeechOutput`** (nuevo, `Engines/SpanishSpeechOutput.swift`): la traducción, la
  síntesis de voz y la heurística de pausas (`PhrasePause`) salen de `OnDeviceEngine` a un
  archivo común, para que los dos motores usen exactamente lo mismo. `OnDeviceEngine` no
  cambia de comportamiento.
- **`EngineConfiguration.preferSpeechAnalyzer = true`**: en iOS 26+ se usa el motor nuevo.
  Ponerlo a `false` vuelve al de siempre, para comparar.
- **Pendiente:** el glosario del paso 4 todavía **no** se aplica en el motor nuevo (la API de
  contexto de `SpeechAnalyzer` es distinta y se hará cuando el motor funcione). Por eso "Raul"
  puede volver a salir como "Rahul" con este motor.

### Resultado de la 1ª prueba (21/10/2026) — FALLÓ

Compiló, pero en el iPhone:
- **Tarda mucho en aparecer** el texto en inglés.
- **La app se quedó bloqueada**: ningún botón respondía.

Medida tomada: **`preferSpeechAnalyzer = false`**, se vuelve a `OnDeviceEngine` (el motor
probado). El código del motor nuevo se queda en el repo, desactivado.

Sospechas, sin confirmar (no hay logs):
1. **Bloqueo:** algo pesado corriendo en el hilo principal. Candidatos: la creación de
   `SpeechAnalyzer`/`SpeechTranscriber` (carga del modelo) dentro de `start()`, que es
   `@MainActor`; o el bucle de resultados (`transcriber.results`) también en el main actor.
2. **Lentitud:** falta `.fastResults` en `reportingOptions` (el transcriptor prioriza precisión
   sobre rapidez por defecto), o el modelo no está precargado (`prepareToAnalyze(in:)`).

**Para diagnosticarlo (si se retoma):** con `preferSpeechAnalyzer = true`, cuando la app se
quede bloqueada, pulsar el botón de **pausa** (⏸) de la barra de depuración de Xcode y hacer
captura del **Thread 1** (hilo principal) en el panel izquierdo: dice exactamente qué lo está
bloqueando. Con eso el arreglo es directo.

**Decisión pendiente del usuario:** con el motor anterior el retraso ya es bueno (0,6-0,75 s),
así que el beneficio de este paso es menor de lo previsto. Opciones: diagnosticarlo con la
captura de arriba, o aparcarlo y seguir con las funcionalidades (paso 7 en adelante).

### Traducción rota tras volver al motor anterior (21/10/2026)

Con `preferSpeechAnalyzer = false`, la app reconoce el inglés pero **no traduce nada**. Log de
Xcode, repetido en cada frase:

```
Failed to validate requested source locale of en; reporting it's invalid
Failed to determine all preflight information, won't proceed with translation:
Error Domain=TranslationErrorDomain Code=18 "(null)" UserInfo={sourceLocale=…}
```

- **Causa:** `TranslationSessionHost` (al final de `ContentView.swift`) pedía traducir de
  `Locale.Language(identifier: "en")`, sin región, y el framework Translation de iOS 27.0.1 lo
  rechaza como idioma de origen no válido. Antes funcionaba con "en"; no está claro qué lo cambió
  (quizá la descarga del modelo de `SpeechAnalyzer` vía `AssetInventory` en la prueba del motor
  nuevo, o un cambio de iOS). No es culpa del motor de reconocimiento.
- **Arreglo intentado:** origen `en-US` y destino `es-ES` explícitos. **No funcionó**: con los
  idiomas instalados seguía sin traducir. Revertido junto con el resto del paso 6.
- **Diagnóstico añadido:** al abrir la app se imprime en la consola de Xcode
  `[Traductor] Disponibilidad en-US → es-ES: …`. Si **no** dice `installed`, faltan idiomas
  descargados: Ajustes → Apps → Traducir → Idiomas descargados → descargar inglés (EE. UU.) y
  español (España).

Para probarlo: `git pull` y Run (no hay archivos nuevos). Buscar la línea `[Traductor]` en la
consola y comprobar que vuelve a traducir. Si sigue fallando, pasar la línea `[Traductor]` y el
error nuevo.

### Otro aviso en el log (no urgente)

`AVAudioSession_iOS.mm:978 This method can lead to UI unresponsiveness if called on the main
thread`: `AudioSessionConfigurator.activate()`/`deactivate()` se llaman desde el hilo principal.
iOS recomienda la versión asíncrona. No ha causado problemas visibles con el motor anterior, pero
puede ser parte del bloqueo del motor nuevo. Pendiente: pasar la activación de la sesión de audio
fuera del hilo principal.

### Cómo probarlo

**Hay archivos nuevos: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. **Compila.** Es una API nueva y no se ha podido compilar en el servidor: si falla, pásame
   los errores tal cual.
2. **Primera sesión:** puede aparecer el aviso de descarga del modelo; esperar a que termine.
3. **Funciona igual que antes:** se va escribiendo el inglés y llega la traducción.
4. **Retraso:** 5 frases cortas, como en los pasos 2 y 3, y apuntar medio y peor. Comparar con
   el motor anterior (paso 3: medio 0,6 s, peor 0,9 s con 250 ms tras punto).
   - Si es claramente peor: mirar "Pausa hasta cerrar frase" en el desglose. Si es alta, el
     reconocedor tarda en dar el texto por definitivo.
5. **Frase con pausa para pensar** ("I have to go to the store… to buy some milk"): ¿la corta?
6. **Sesión larga** (más de 1 minuto hablando): sigue funcionando sin cortes.
7. Para comparar con el motor anterior: `preferSpeechAnalyzer = false` en
   `EngineConfiguration.swift`, Run, y repetir el punto 4.

### Si sale mal

- **Errores de compilación en `SpeechAnalyzerEngine`:** pasármelos. Mientras tanto se puede
  seguir usando la app con `preferSpeechAnalyzer = false`… pero el archivo tiene que compilar
  igualmente, así que lo más rápido es pasarme el error.
- **Nunca llega la traducción:** el reconocedor no está marcando resultados como definitivos (o
  tarda mucho). Solución posible: cerrar también la frase si el texto provisional no cambia en
  ~1 s.
- **Se repiten palabras o frases:** revisar cómo se juntan los trozos definitivos en
  `handle(text:isFinal:)`.

---

## 6b. Precalentamiento + audio fuera del hilo principal

### Medida de partida (21/10/2026, tras revertir el paso 6)

Frases simples, código del paso 5 (400 ms tras punto, ritmo adaptativo):

| Medida | Paso 2 (línea base) | Paso 3 (250 ms) | **Ahora** |
|---|---|---|---|
| Retraso última frase | 0,8 s | 0,4 s | 0,9 s |
| Retraso medio | 1,2 s | 0,6 s | **1,2 s** |
| Peor retraso | 2,3 s | 0,9 s | 2,0 s |

El paso de 250 → 400 ms tras punto explica ~0,15 s, no el doble. Sospecha: el **arranque en
frío**: tras reinstalar idiomas / reiniciar, la primera traducción y la primera síntesis de
voz cargan sus modelos y tardan mucho más (el "peor" de 2,0 s), y eso arrastra la media en una
sesión corta de pocas frases. Sin el desglose por etapas no se puede confirmar.

### Qué se ha hecho

- **Precalentar la traducción** (`TranslationSessionHost`, al final de `ContentView.swift`): tras
  `prepareTranslation()`, una traducción de prueba ("Hello.") al abrir la app. Así el modelo ya
  está en memoria cuando llega la primera frase real.
- **Precalentar la voz** (`OnDeviceEngine.warmUpSynthesizer()`): al iniciar cada sesión se
  sintetiza "Hola." y se tira el audio. Carga la voz y calcula `bestSpanishVoice` (que recorre
  todas las voces instaladas) antes de la primera frase.
- **Sesión de audio fuera del hilo principal** (`AudioSessionConfigurator`): `activate()` ahora
  es `async` y corre en una cola serie propia; `deactivate()` también va a esa cola. Quita el
  aviso de Xcode "This method can lead to UI unresponsiveness if called on the main thread" y
  el botón Iniciar/Detener responde sin esperar al sistema. La cola serie mantiene el orden:
  parar e iniciar enseguida no desactiva la sesión nueva.
  - `SessionViewModel.beginPipeline()`: arranca el audio cuando termina la activación, y si
    mientras tanto se pulsó Detener (o se recreó la sesión), no lo arranca.

### Cómo probarlo

`git pull` y Run (no hay archivos nuevos).

1. **Mismas condiciones que la medida de partida** (frases simples, 5 frases), anotando si es con
   auriculares o altavoz. Comparar medio y peor con 1,2 s / 2,0 s.
2. **Abrir el desglose de la PRIMERA frase** y el de una frase posterior, y pasar los dos: si
   la teoría del arranque en frío es cierta, ahora la primera debería tardar parecido a las demás.
3. En la consola de Xcode ya **no** debería salir el aviso de `AVAudioSession_iOS.mm:978`.
4. Pulsar Iniciar/Detener varias veces rápido: el micro tiene que funcionar siempre al iniciar.

### Si sale mal

- **Al iniciar no escucha** (sobre todo tras Detener/Iniciar rápido): revisar la comprobación
  `self.audio === audio` en `beginPipeline()`.
- **Se oye "Hola" al iniciar:** no debería (los buffers se tiran); si pasa, quitar
  `warmUpSynthesizer()`.

### Resultado (21/10/2026)

El usuario nota que **ha mejorado el rendimiento** (sin cifras todavía). **Con auriculares
funciona bien**, también reconociendo la frase siguiente mientras suena la traducción.

**Observado con el altavoz:** mientras suena la traducción de una frase, **no se reconoce la
siguiente**. Confirmado que con auriculares no pasa, así que es la protección contra eco (por
diseño), no un bug. Explicación:
- **Con el altavoz:** es la protección contra eco del paso 1 (`AudioEngineManager.isEchoGuardActive`),
  que ignora el micrófono mientras suena la traducción por el altavoz. Es el coste conocido de esa
  protección; sin ella, el micro captaría la propia traducción en español.
- **Con auriculares:** no debería pasar (la protección solo actúa con el altavoz). Sería un bug:
  revisar si la ruta se detecta mal (`outputIsSpeaker`) o si el reinicio del reconocimiento tras
  cada frase pierde el principio de la siguiente.

### Rendimiento: lo que queda después de esto

- **Paso 5 (ritmo adaptativo):** hecho pero sin probar (monólogo de 30-60 s).
- **Paso 6 (`SpeechAnalyzer`):** aparcado.
- Idea sin hacer: dejar de reiniciar `SFSpeechRecognizer` tras cada frase (pierde a veces las
  primeras palabras de la frase siguiente). Delicado porque los resultados parciales pueden
  corregir palabras ya dichas; solo si en uso real se notan palabras perdidas.

Con eso se cierra el bloque de rendimiento y se pasa a funcionalidades.

---

## 7. Resumen y preguntas sobre la conversación

iPhone del usuario: 16 Pro Max con Apple Intelligence, iOS 27.0.1.

### Qué se ha hecho

- **`ConversationAssistant`** (nuevo, `App/ConversationAssistant.swift`): usa el modelo de
  Apple Intelligence del propio iPhone (framework **Foundation Models**, iOS 26+). Gratis, sin
  red, la conversación no sale del dispositivo.
  - `summarize(_:)`: resumen en español, con una frase sobre el tema general y una lista de
    puntos clave (fechas, horas, cifras, precios, nombres, direcciones).
  - `ask(_:about:)`: responde preguntas libres sobre la conversación. Instrucciones: solo con la
    información de la conversación y decir "no aparece" en vez de inventar.
  - Al modelo se le pasa **solo el inglés original** (lo que se dijo de verdad; la traducción
    puede tener errores, y ocupa la mitad). Máximo 7.000 caracteres: si la conversación es más
    larga se queda el final.
  - **Cada petición es una sesión nueva del modelo**: la ventana de contexto es pequeña (~4.000
    tokens). Coste: una pregunta no recuerda las anteriores.
  - `unavailableReason`: si Apple Intelligence no está activado, el iPhone no es compatible o el
    modelo se está descargando, lo explica en vez de fallar.
- **`ConversationAssistantSection`** (nuevo): sección "Asistente" arriba del detalle de cada
  conversación guardada (reloj → conversación): botón "Resumir conversación" / "Volver a
  resumir", campo para preguntar con botón de enviar, y la respuesta debajo. Texto
  seleccionable para copiarlo.
- **`SavedConversation.summary`** (opcional): el resumen se guarda con la conversación en el
  JSON; las conversaciones guardadas antes siguen cargando (el campo falta y queda vacío).
  `ConversationStore.setSummary(_:for:)`.
- Todo con `@available(iOS 26.0, *)`: el proyecto sigue declarando iOS 18 como mínimo.

### Cómo probarlo

**Hay archivos nuevos: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. **Compila.** Foundation Models es API nueva y no se ha podido compilar en el servidor: si
   falla, pásame los errores tal cual.
2. Tener al menos una conversación guardada con varias frases (mejor si incluye una cifra, una
   hora o un nombre).
3. Reloj → abrir la conversación → **Resumir conversación**. Tarda unos segundos la primera vez.
   Comprobar que el resumen es correcto y en español.
4. Salir y volver a entrar: el resumen sigue ahí.
5. **Preguntar** algo concreto ("¿a qué hora quedamos?") y algo que NO se dijo: en lo segundo
   tiene que decir que no aparece, no inventar.
6. Las conversaciones guardadas antes de este cambio se siguen viendo (no desaparecen).

### Resultado (21/10/2026)

**Confirmado por el usuario: "la IA está funcionando muy bien".** Compiló a la primera.

### Si sale mal

- **Desaparecen las conversaciones guardadas:** el JSON no se ha podido leer con el campo nuevo.
  No se borran del disco (`conversations.json` sigue ahí) hasta que se guarde una nueva; avisar
  antes de guardar otra.
- **"No se pudo generar el resumen"** con un error de contexto: la conversación es demasiado
  larga incluso recortada; bajar `maxTranscriptCharacters`.
- **Error de "guardrail"/contenido sensible:** el filtro de seguridad de Apple ha bloqueado la
  respuesta; no se puede desactivar.

---

## Rediseño tipo chat (21/10/2026)

### Petición del usuario

Misma estética, pero en vez de las dos tarjetas (inglés / español) un fondo vacío donde la
conversación se va llenando a medida que se habla: el inglés y debajo el español, pudiendo ver
**toda la conversación** mientras continúa. Pensado para el futuro modo de dos iPhones (ver
`docs/ROADMAP.md`, "Modo conversación entre dos iPhones").

### Backup antes del cambio

- Rama **`backup/tarjetas-2026-10-21`** y etiqueta **`backup-tarjetas-2026-10-21`** (commit
  `3640be6`), subidas a GitHub: la app exactamente como estaba, con las tarjetas.
- Para volver a las tarjetas en el Mac: `git checkout backup/tarjetas-2026-10-21` (y regenerar
  el proyecto). Para volver al chat: `git checkout main`.

### Qué se ha hecho (`ContentView.swift`)

- Fuera las tarjetas EN/ES, el botón "Copiar" y el historial de 5 frases
  (`SessionViewModel.previousExchanges` eliminado).
- **`chatArea`**: un `ScrollView` que ocupa todo el hueco entre la cabecera y el botón del
  micrófono, con **todas** las frases de la sesión (`viewModel.exchanges`):
  - Cada frase: inglés pequeño en gris y, debajo, el español grande (22 pt, seminegrita).
  - Al final, la frase **en vivo**: lo que se está diciendo, con el cursor parpadeante, y los
    puntos de "traduciendo" mientras llega la traducción. No se duplica con la última frase ya
    traducida.
  - Baja solo al llegar texto nuevo (`defaultScrollAnchor(.bottom)` + `scrollTo`).
  - **Mantener pulsada una frase** → "Copiar traducción" / "Copiar inglés".
  - Los errores salen al final del chat. El aviso no bloqueante (`lastError`, p. ej. una frase
    que no se pudo traducir) antes no se mostraba en ningún sitio; ahora sale en naranja.
  - Sin nada: "Pulsa el micrófono para empezar. La conversación irá apareciendo aquí."
- Al pulsar Detener la conversación se queda en pantalla; la goma la limpia (como antes).
- El `VStack` + `Spacer` que se usaba por miedo a la "franja negra" ya no hace falta: aquella
  franja era la falta de `UILaunchScreen` (ver `docs/DEBUG_LOG.md`), no un problema de SwiftUI.

### Cómo probarlo

`git pull` y Run (no hay archivos nuevos).

1. Pantalla vacía con el mensaje inicial, la cabecera arriba y el micrófono abajo, **sin bandas
   negras** y llenando la pantalla.
2. Hablar varias frases: cada una aparece como bloque inglés + español, y la pantalla baja sola.
3. Mientras se habla, la frase en vivo aparece al final; al traducirse se convierte en bloque
   normal **sin quedar repetida**.
4. Con muchas frases: se puede subir para leer las anteriores (y al llegar una nueva vuelve abajo).
5. Mantener pulsada una frase → copiar.
6. Detener → la conversación se queda; goma → se limpia.
7. Modo claro y oscuro.

---

## Eliminar varias conversaciones a la vez (21/10/2026)

### Qué se ha hecho

- `SavedConversationsView` (reloj de la cabecera):
  - Botón **"Seleccionar"** arriba a la izquierda (solo si hay conversaciones). Activa el modo
    edición de la lista: cada fila muestra una casilla y tocarla la marca en vez de abrirla. El
    botón pasa a "Cancelar".
  - Barra inferior en modo selección: **"Seleccionar todo" / "Deseleccionar todo"** y
    **"Eliminar (n)"** (desactivado si no hay nada marcado).
  - **Confirmación** antes de borrar ("¿Eliminar 3 conversaciones? No se puede deshacer."): se
    borran también sus resúmenes de IA.
  - Deslizar para eliminar/renombrar una sola sigue igual.
- `ConversationStore.delete(_ ids: Set<UUID>)`: borra todas de golpe con un único guardado del
  JSON.

### Cómo probarlo

`git pull` y Run (no hay archivos nuevos).

1. Reloj → **Seleccionar** → marcar 2-3 → **Eliminar (n)** → confirmar. Desaparecen y sale del
   modo selección.
2. **Seleccionar todo** → Eliminar → confirmar → lista vacía ("Sin conversaciones guardadas").
3. **Cancelar** sin borrar: no se borra nada.
4. **Fuera del modo selección**, tocar una conversación la sigue abriendo (comprobar esto: con
   `List(selection:)` hay riesgo de que la marque en vez de abrirla).
5. Cerrar y abrir la app: lo borrado no vuelve.

**Resultado:** el usuario confirma que funciona correctamente (21/10/2026).

---

## Preparación: sentido de traducción configurable + quién habla (21/10/2026)

Punto 2 del plan revisado. **No cambia nada visible**: la app sigue traduciendo solo inglés →
español. Deja el código listo para "Responder hablando" y el modo de dos iPhones.

### Qué se ha hecho

- **`TranslationDirection`** (nuevo, `Engines/TranslationDirection.swift`):
  `.englishToSpanish` / `.spanishToEnglish`. Concentra todo lo que depende del idioma:
  reconocedor (`en-US` / `es-ES`), par de traducción (`en`→`es` / `es`→`en`, sin región, que es
  lo probado), voz de destino y frases de precalentamiento.
- **`OnDeviceEngine(direction:)`**: ya no tiene ningún idioma escrito a mano. La mejor voz
  instalada se elige para el idioma de destino, una vez por motor.
- **`TranslationBridge.bridge(for:)`**: un puente por sentido (una `TranslationSession` solo
  traduce el par con el que se creó). `ContentView` monta **dos** `TranslationSessionHost`
  ocultos, uno por sentido, los dos precalentados al abrir la app.
- **`EngineConfiguration.makeEngine(direction:)`**; `makeCurrentEngine()` sigue siendo inglés →
  español.
- **`ConversationExchange`**: añade `direction` (cuál de los dos textos es el original) y
  `speaker` (`.other` / `.me`, desde el punto de vista de este iPhone), más `original` /
  `translation`. Siguen existiendo `english` y `spanish` (siempre hay uno de cada).
  - **Compatibilidad:** lectura a mano (`init(from:)`): las conversaciones guardadas antes no
    tienen esos campos y se leen como "otra persona, inglés → español". Con la lectura
    automática habría fallado el archivo entero y se habrían perdido todas.
- **`ConversationAssistant`**: al modelo se le pasa cada frase en su idioma original con quién
  la dijo ("Otra persona" / "Yo"), en vez de asumir que todo es inglés de la otra persona.

### Cómo probarlo

**Hay un archivo nuevo: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

Es un cambio interno: lo importante es que **todo siga igual**.

1. Compila (si no, pasarme el error).
2. **Las conversaciones guardadas de antes siguen apareciendo** (lo más importante: comprueba
   la compatibilidad del formato nuevo).
3. Traduce igual que antes, con la misma voz en español.
4. El resumen con IA de una conversación antigua sigue funcionando.
5. Al abrir la app por primera vez tras el cambio, **puede salir un aviso del sistema para
   descargar idiomas** (por el segundo traductor, español → inglés). Aceptar.

**Resultado (21/10/2026): el usuario confirma que todo sigue igual que antes.**

---

## Responder hablando (sustituye al paso 9)

### Qué hace

Botón **"Mantén para responder"** debajo del micrófono:
1. **Pulsar:** si la sesión estaba parada, se inicia. El micro deja de ir a la otra persona y
   va a un motor **español → inglés** (`OnDeviceEngine(direction: .spanishToEnglish)`). La
   salida se fuerza al **altavoz del iPhone** aunque haya auriculares, para que la otra persona
   oiga la respuesta. Lo que se va diciendo aparece en vivo a la derecha del chat.
2. **Soltar:** se cierra la frase ya (`finishSpeaking()`: `endAudio` → resultado definitivo →
   traducción), sin esperar la pausa. El micro no escucha a nadie mientras suena la respuesta
   (si no, el motor de la otra persona la oiría por el altavoz y la volvería a traducir).
3. **Al terminar de sonar** (cola vacía + 400 ms sin audio nuevo; o 5 s sin traducción si no se
   dijo nada): el micro vuelve a la otra persona y la salida vuelve a los auriculares.

En el chat, las frases del usuario van **a la derecha**: su español en pequeño y el inglés
debajo en grande (simétrico a las de la otra persona). Igual en el detalle de las
conversaciones guardadas. Se guardan con `speaker: .me` y `direction: .spanishToEnglish`.

### Piezas

- **`AudioInputRouter`** (nuevo, `Audio/`): decide a qué motor va cada buffer del micro
  (`.main` / `.reply` / `.muted`). Lo usa `AudioEngineManager.onBuffer` desde el hilo de audio;
  sobrevive a `recoverPipeline()`.
- **`TranslationEngine.finishSpeaking()`** (con implementación vacía por defecto) y su versión
  en `OnDeviceEngine`: cierra la frase y no vuelve a abrir el reconocimiento (`isFinishing`),
  con un respaldo de 1,5 s si el resultado definitivo no llega.
- **`AudioSessionConfigurator.setForceSpeaker(_:)`**: `overrideOutputAudioPort(.speaker)` en su
  cola serie. Se recuerda y se reaplica si la sesión se reactiva. `activateNow()` ya no vuelve a
  fijar la categoría si no ha cambiado (eso deshacía el altavoz forzado y podía provocar un
  bucle de cambios de ruta).
- **`AudioEngineManager.isPlaybackActive`**: si queda audio por sonar.
- **`SessionViewModel`**: `beginReply()` / `endReply()` / `finishReply()`, `replyPhase`
  (`.idle` / `.speaking` / `.translating`) y `replyTranscript`. Las latencias del desplegable
  siguen siendo solo las de la otra persona.
- **`ContentView`**: `replyButton` (gesto de arrastre con distancia 0 para detectar pulsar y
  soltar por separado), `liveReplyView`, y `messageView` alineado según quién habla.

### Cómo probarlo

**Hay un archivo nuevo: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. **Compila** (si no, pasarme el error).
2. **Con auriculares:** iniciar, que la otra persona (o un vídeo) diga algo en inglés → se
   traduce como siempre. Luego **mantener "Responder"**, decir una frase en español y soltar →
   tiene que sonar en inglés **por el altavoz del iPhone** (no por los auriculares) y aparecer a
   la derecha del chat. Después, la otra persona vuelve a oírse traducida por los auriculares.
3. **Sin auriculares:** lo mismo; la respuesta suena por el altavoz y **no** se vuelve a
   traducir al español.
4. **Con la sesión parada:** mantener "Responder" directamente → inicia la sesión y funciona.
5. **Pulsar y soltar sin decir nada:** a los ~5 s vuelve a la normalidad sin errores.
6. **Detener a mitad de una respuesta:** no se queda pillado.
7. Guardar la conversación y abrirla en el reloj: las respuestas salen a la derecha. Resumir con
   IA: debe distinguir lo que dijiste tú de lo que dijo la otra persona.

### Resultado (22/10/2026)

**El usuario confirma que funciona bien.**

### Riesgos conocidos (a vigilar en la prueba)

- **Las primeras palabras al pulsar** pueden perderse: el motor de la respuesta tarda un
  instante en arrancar, y forzar el altavoz puede hacer que iOS reconfigure el audio
  (`AVAudioEngineConfigurationChange` → la sesión se recrea). Si pasa, esperar medio segundo
  tras pulsar antes de hablar, o arrancar el motor de respuesta por adelantado.
- **Dos reconocedores a la vez** (inglés de la sesión, parado sin audio, y español de la
  respuesta): no debería ser problema, pero si da un error de reconocimiento al responder,
  habría que pausar el de la sesión.
- **Altavoz forzado con auriculares Bluetooth:** si la respuesta sale por los auriculares, el
  override no está funcionando con esa ruta.

---

## 8a. Iniciar/detener con Siri, Atajos y el botón de Acción

### Qué se ha hecho (`App/AppShortcuts.swift`, nuevo)

- **`ToggleTranslationIntent`** (App Intent "Iniciar o detener traducción"): si la sesión está
  parada la inicia, y si está escuchando la detiene. `openAppWhenRun = true`: la app pasa a
  primer plano, porque iOS no deja empezar a grabar el micrófono desde segundo plano.
- **`TranslatorShortcuts`** (`AppShortcutsProvider`): el atajo aparece solo, sin crearlo a mano,
  en la app Atajos, en Spotlight y en el selector del **botón de Acción**, con el nombre
  "Traducir" y el icono `waveform`. Frases para Siri: "Traducir con Traductor", "Iniciar
  Traductor", "Start Traductor".
- **`AppCommands`**: el atajo no tiene acceso a la pantalla, así que apunta la petición en este
  objeto compartido y `ContentView` la recoge (`handleShortcutCommands()`):
  - App ya abierta o en segundo plano → al cambiar el contador (`.onChange`).
  - App cerrada (el atajo la abre en frío) → al aparecer la pantalla, después de comprobar el
    permiso de micrófono.
- Sin extensiones ni targets nuevos: va dentro de la propia app, así que se firma igual con la
  cuenta gratuita.

### Cómo probarlo

**Hay un archivo nuevo: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. **Compila.** App Intents se procesa al compilar: si da error, pásamelo tal cual.
2. **Atajos:** abrir la app Atajos → pestaña "Atajos de apps" (o buscar "Traductor") → debe
   aparecer "Traducir". Tocarlo: abre la app y empieza a escuchar. Tocarlo otra vez: se detiene.
3. **Botón de Acción:** Ajustes → Botón de Acción → deslizar hasta **Atajo** → elegir
   **Traductor → Traducir**. Mantener pulsado el botón: abre la app y empieza a traducir; otra
   vez: se detiene.
4. **Con la app cerrada del todo** (deslizada en el selector de apps): el botón de Acción la
   abre y empieza a escuchar sin tocar nada más.
5. **Siri:** "Oye Siri, traducir con Traductor". Puede que Siri **no** reconozca las frases en
   español: la app se declara en inglés (`DEVELOPMENT_LANGUAGE`) y las frases no están
   traducidas a un catálogo (`.xcstrings`). Si no las reconoce, probar "Start Traductor"; si
   hace falta, se añade el catálogo de frases en español. Atajos y el botón de Acción funcionan
   igual.

### Resultado (21/10/2026)

Compila y el atajo "Traducir" **aparece en la app Atajos**. El usuario prefiere **dejarlo a un
lado por ahora**: sin probar todavía el botón de Acción, el arranque con la app cerrada ni
Siri. Retomar con los puntos 3-5 de "Cómo probarlo".

## Siguiente: 8b. Centro de Control + Live Activity

**Hecho el 23/10/2026** — ver "8b. Pantalla de bloqueo, Dynamic Island y Centro de Control" al
final. Idea original:
- **Control en el Centro de Control** (`ControlWidget`, iOS 18) que lance el mismo
  `ToggleTranslationIntent`.
- **Live Activity** en la pantalla de bloqueo y la Dynamic Island con la última traducción
  (ActivityKit).
- Los dos necesitan un **target de extensión de widgets** nuevo en `project.yml` (más
  complejo). Hay que comprobar que la cuenta gratuita lo puede firmar: las cuentas gratuitas
  tienen límites de App IDs y algunas capacidades no están disponibles.

---

## 11. Marcar palabras dudosas (22/10/2026)

### Problema y obstáculo técnico

Cuando el reconocedor entiende mal una palabra ("Raul" → "Rahul"), la traducción sale rara y no
hay forma de saber por qué. `SFSpeechRecognizer` da la **confianza** de cada palabra
(`SFTranscriptionSegment.confidence`, de 0 a 1), pero **solo en el resultado definitivo**: en
los parciales es 0. Y la app no esperaba ese resultado: al cerrar una frase cancelaba su
reconocimiento al instante para empezar el siguiente (rapidez).

### Qué se ha hecho

- **Sin retrasar la traducción:** al cerrar una frase se traduce igual que antes, pero su
  reconocimiento ya no se cancela en el acto. Solo se le deja de pasar audio (`endAudio`), así
  da su resultado definitivo unas décimas después, en segundo plano. Se cancela a los 2 s por si
  no llega (`endRecognition(lettingFinalResultArrive:)`). Al parar la sesión, cancelación
  inmediata como antes.
- **`OnDeviceEngine`:** cada reconocimiento lleva un número de frase. Un resultado de una frase
  ya cerrada (`handleLateResult`) solo se usa para las confianzas; sus errores ("no speech
  detected", "cancelado") se ignoran — antes podían aparecer como aviso.
  - Palabra dudosa = confianza > 0 y < **0,5** (`uncertaintyThreshold`). 0 = sin dato, no cuenta.
  - Nuevo evento `TranslationEngineEvent.uncertainWords(source:words:)`.
- **`ConversationExchange.uncertainWords`** (se guarda en el JSON; las conversaciones antiguas
  se leen con la lista vacía).
- **`SessionViewModel`:** las palabras dudosas pueden llegar antes o después de la traducción;
  `markUncertain` las pone en la frase si ya está en el chat o las guarda hasta que llegue
  (`appendExchange`). Igual para "Responder hablando".
- **Pantalla** (`UncertainWordsHighlight.swift`, nuevo): en el chat en vivo y en las
  conversaciones guardadas, las palabras dudosas del original salen **en naranja y
  subrayadas**, y bajo la traducción un aviso pequeño: **"Puede que no se haya entendido
  bien"**.

### Cómo probarlo

**Archivo nuevo: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. Compila (si no, pasarme el error).
2. Hablar normal y claro: casi ninguna frase debería tener aviso.
3. Decir frases con nombres raros, hablando bajo, rápido o lejos del iPhone: deberían salir
   palabras en naranja y el aviso.
4. **El retraso no debe empeorar** (comparar con el desplegable "Detalles técnicos").
5. Conversaciones guardadas antiguas: se siguen viendo.

### Resultado (22/10/2026)

Compila y todo funciona, pero **en el uso normal todavía no ha salido ninguna palabra en
naranja**. Puede ser lo esperado (si se habla claro, el reconocedor está seguro) o que no lleguen
las confianzas (ver abajo). El usuario avisará si alguna vez sale. Para salir de dudas antes:
probar a propósito hablando bajo, rápido o lejos del iPhone, o añadir un `print` temporal con
las confianzas.

### Si sale mal

- **Nunca sale ninguna palabra en naranja**, ni hablando mal: puede que el reconocimiento en el
  iPhone (`requiresOnDeviceRecognition`) no dé confianzas, o que el resultado definitivo no
  llegue tras `endAudio`. Habría que mirar los valores con un `print` en `handleLateResult`.
- **Salen demasiadas:** subir/bajar `uncertaintyThreshold` (p. ej. 0,35).

---

## 12. Aprender inglés con las conversaciones (22/10/2026)

Propuesta aceptada por el usuario, con un añadido suyo: guardar frases también desde el
historial de conversaciones, no solo desde el chat en vivo.

### Qué se ha hecho

- **Guardar frases:** al mantener pulsada una frase, **en el chat en vivo y en el detalle de
  una conversación guardada**, el menú tiene **"Guardar para repasar"** (`StudySaveButton`). Si
  ya está guardada, sale "Ya está en Repaso". Vibración de confirmación al guardar. Valen las
  frases de la otra persona y las propias ("Responder hablando").
- **`StudyStore`** (nuevo, `App/StudyStore.swift`): las tarjetas (`StudyCard`: inglés,
  español, nivel, próximo repaso, veces repasada, explicación) en `Documents/study_cards.json`.
  Sin duplicados (misma frase en inglés y español).
- **Repetición espaciada (sistema Leitner):** cada acierto sube un nivel y aleja el siguiente
  repaso **1, 3, 7, 14 y 30 días**; un fallo vuelve al nivel 0. Las falladas se vuelven a
  preguntar al final de la misma sesión.
- **Pantalla "Repaso"** (`App/StudyView.swift`, nuevo), con el icono del **birrete** en la
  cabecera (punto naranja si hay frases para hoy):
  - Botón "Repasar N frases" (las que tocan hoy) y lista de todas con su nivel y próximo
    repaso; deslizar para borrar.
  - **Detalle de una frase:** inglés con botón de **pronunciación** (voz inglesa de mejor
    calidad, un poco más lenta), español, progreso, y **"Explicar con IA"**: 2-4 puntos en
    español sobre vocabulario, expresiones y gramática, con Apple Intelligence en el iPhone
    (`ConversationAssistant.explain`). Se guarda con la tarjeta.
  - **Repaso a pantalla completa:** "¿Cómo se dice en inglés?" + la frase en español → "Ver
    respuesta" (inglés, pronunciación y explicación si la hay) → **"No la sabía" / "La
    sabía"**. Al acabar: respuestas y aciertos.

### Cómo probarlo

**Archivos nuevos: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. Compila (si no, pasarme el error).
2. **Chat en vivo:** mantener pulsada una frase → "Guardar para repasar" → vibra. Volver a
   mantenerla: "Ya está en Repaso".
3. **Historial:** reloj → una conversación → mantener pulsada una frase → guardar.
4. Birrete (con punto naranja) → "Repasar N frases" → hacer el repaso: fallar una (debe volver
   a salir al final) y acertar otras.
5. Al volver a la lista: las acertadas dicen "próximo repaso: <mañana>"; la fallada, "para
   repasar hoy".
6. Abrir una frase → altavoz (pronunciación) → **Explicar con IA**. Luego, en un repaso, la
   explicación aparece al ver la respuesta.
7. Cerrar y abrir la app: las frases y su progreso siguen ahí.

### Resultado de la 1ª versión y cambios pedidos (22/10/2026)

El usuario confirma que **funciona bien**. Pide dos cambios:

**1. Cabecera demasiado llena.** Con "EN → ES", la goma, el glosario, el repaso y el reloj
quedaba fea. Ahora solo quedan **"EN → ES" y la goma**; lo demás va en un **menú ⋯**
(`ContentView.moreMenu`): *Conversaciones guardadas*, *Repaso* (con "N para hoy") y *Glosario*.
El punto naranja de "hay frases para hoy" pasa al ⋯. Abrir *Repaso* detiene (y guarda) la sesión
de traducción si estaba en marcha, porque el repaso usa el micrófono.

**2. Repaso hablado en vez de "La sabía / No la sabía".** Ahora hay que **decir la frase**:
- Se ve el español → **mantener pulsado el micrófono** y decirla en inglés → soltar.
- `SpeechPractice` (nuevo, `App/StudyPractice.swift`): reconoce en inglés (en el iPhone) con un
  `AudioEngineManager` propio, y al soltar espera el resultado definitivo (hasta 1,5 s) para
  tener la confianza de cada palabra.
- `PracticeScoring`: compara palabra a palabra con la frase correcta (subsecuencia común más
  larga: perdona palabras de más o de menos), sin mayúsculas ni signos, con contracciones
  desplegadas ("I'm" = "I am") y números 0-12 ("2" = "two"). Bien dicha si acierta **≥ 90 %**
  de las palabras (en frases cortas, todas).
- Resultado: la frase correcta con las palabras dichas bien en **verde**, las que faltan en
  **rojo** (ocultas como "•••" mientras no se pida pista, para que reintentar siga siendo
  recordar y no leer) y las de **pronunciación mejorable en naranja** (las entendió, pero con
  confianza < 0,5). Debajo: "Has dicho: «…»".
- **Reintentar** las veces que haga falta. Ayudas: **Escuchar** (pronunciación), **Pista**
  (muestra la frase) y **Saltar**.
- Progreso (`StudyStore.review(_:result:)`): **a la primera y sin ayudas** → sube de nivel;
  **tras reintentos o con ayuda** → nivel 0, vuelve mañana; **saltada** → nivel 0 y se
  pregunta otra vez al final de la sesión.
- **Límite honesto:** el iPhone no puntúa la pronunciación como tal (no hay API gratuita para
  eso); mide si te entiende y con qué seguridad, que es lo que importa para que te entiendan
  al hablar.

### Cómo probar la 2ª versión

**Archivo nuevo: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. Compila (si no, pasarme el error).
2. Cabecera: solo "EN → ES", la goma (al terminar) y ⋯. El menú abre las tres pantallas.
3. Repaso → "Repasar N frases" → mantener el micro y decir la frase **bien** → "¡Muy bien!" en
   verde → Siguiente.
4. Decirla **mal o incompleta** → palabras que faltan en rojo como "•••" → reintentar hasta
   decirla bien.
5. Probar Escuchar, Pista y Saltar (la saltada vuelve al final).
6. Frases con "I'm", "don't" o números: decirlas de la otra forma ("I am") también vale.
7. Al cerrar el repaso y volver al traductor, el micro funciona normal.

### Añadir palabras a mano (22/10/2026)

Petición del usuario: hay palabras que sabe escribir pero no pronunciar; quiere añadirlas a mano
y que la app le enseñe a pronunciarlas y su significado.

- **Botón +** en la pantalla Repaso → `AddStudyCardView` (en `StudyView.swift`): palabra o
  frase en inglés + significado **opcional** (si se deja vacío, se traduce solo con el mismo
  traductor de la conversación). Botones para escucharla mientras se escribe.
- **`StudyStore.addManual(english:spanish:)`**: sin duplicados (sin distinguir mayúsculas).
- **Explicación automática al guardar** (si hay Apple Intelligence), en segundo plano. Para
  palabras sueltas (hasta 3 palabras) el prompt es distinto (`ConversationAssistant.wordPrompt`):
  **significados** más comunes, **ejemplo** con traducción y **pronunciación aproximada con
  letras del español**, sílaba tónica y error típico de un hispanohablante. Ojo: la
  pronunciación "con letras españolas" la escribe el modelo y puede no ser exacta; la referencia
  fiable es escucharla.
- **Escuchar despacio** (🐢): `PronounceButton` ahora tiene dos botones, normal (0,9×) y lento
  (0,5×), en el detalle, en el repaso y al añadir.
- Se practican igual que las demás: decirlas en voz alta en el repaso hablado.

**Probarlo:** Repaso → + → escribir p. ej. "thought" (sin significado) → escuchar normal y
despacio → Guardar → abrir la tarjeta: significado traducido y, a los pocos segundos, la
explicación con la pronunciación → repasarla diciéndola.

---

## 13. Buscar en el historial y exportar (22/10/2026)

Después de este paso: **prototipo del modo de dos iPhones**, cuando el usuario dé el OK (con el
iPhone de su pareja).

### Qué se ha hecho

- **Buscar** (`SavedConversationsView`): buscador nativo (`.searchable`) en Conversaciones
  guardadas. Encuentra el texto en el **nombre, el resumen o cualquier frase** (original o
  traducción), sin distinguir mayúsculas ni tildes (`localizedStandardContains`).
  - Cada resultado muestra la **frase donde aparece**, con la coincidencia **resaltada en
    amarillo**.
  - Al abrir la conversación desde la búsqueda, las coincidencias salen resaltadas en todas sus
    frases (conservando el naranja de las palabras dudosas).
  - "Sin resultados" nativo si no hay nada. Con búsqueda activa, "Seleccionar todo" marca solo
    los resultados visibles.
- **Exportar** (botón compartir en el detalle de una conversación):
  - **Como texto:** nombre, fecha, resumen (si lo hay) y cada frase con quién la dijo ("Yo" /
    "Otra persona") y su traducción. Para WhatsApp, Notas, correo…
  - **Como PDF** A4 con formato: título, fecha, resumen en un recuadro, frases de la otra
    persona a la izquierda y las propias a la derecha, varias páginas si hace falta. Se genera
    al abrir la conversación (y si cambia el resumen) desde HTML con el motor de impresión de
    iOS (`UIMarkupTextPrintFormatter`).
- Todo en `App/ConversationExport.swift` (nuevo): `SavedConversation.matches`,
  `SearchHighlight`, `ConversationExport.plainText` / `makePDF`.

### Cómo probarlo

**Archivo nuevo: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. Compila (si no, pasarme el error).
2. ⋯ → Conversaciones guardadas → tirar hacia abajo para ver el buscador → buscar una palabra
   dicha (en inglés o en español, con o sin tilde) → la fila muestra la frase resaltada.
3. Abrir el resultado: la palabra sale resaltada en la conversación.
4. Buscar algo que no existe: "Sin resultados".
5. En una conversación: botón compartir (arriba a la derecha) → **Compartir como texto** →
   WhatsApp o Notas: comprobar el formato.
6. **Compartir como PDF** → Guardar en Archivos o Mail → abrirlo: título, resumen, frases a
   izquierda/derecha.

**Resultado:** el usuario confirma que funciona (22/10/2026).

---

## Prueba: menú lateral a pantalla completa (22/10/2026)

Petición del usuario, **como prueba**: en vez del menú flotante del ⋯, un menú entero que se
abra con el ⋯ **o deslizando el dedo desde el borde de la pantalla**.

### Backup antes del cambio

- Carpeta **`backup-menu-flotante-2026-10-22/`** en la raíz del repo: copia de `TranslatorApp/`
  (sin `.xcodeproj`) con un README de cómo restaurarla. No se compila (el proyecto solo usa
  `TranslatorApp/Sources`).
- Rama **`backup/menu-flotante-2026-10-22`** y etiqueta **`backup-menu-flotante-2026-10-22`**:
  `git checkout backup/menu-flotante-2026-10-22` para probar esa versión, `git checkout main`
  para volver.

### Qué se ha hecho (`ContentView.swift`)

- El ⋯ ya no abre un `Menu` flotante: abre un **panel lateral** (`sideMenuLayer` /
  `sideMenuPanel`) que entra **desde la derecha** (el mismo lado que el ⋯), ocupa casi todo el
  ancho (84 %, máx. 340 pt) y todo el alto, y oscurece el resto.
- **Abrir deslizando:** franja invisible de 22 pt en el borde derecho; el panel sigue al dedo y
  se abre si se arrastra más de un 30 % (o con un gesto rápido).
- **Cerrar:** tocar fuera, la X, o arrastrar el panel hacia la derecha.
- Contenido: título "Menú" y filas grandes con icono, título y subtítulo:
  - **Conversaciones guardadas** — "N conversaciones".
  - **Repaso** — "N para repasar hoy" + insignia naranja con el número.
  - **Glosario** — "N palabras".
- Al elegir una opción, el panel se cierra y se abre la pantalla correspondiente.
- **Si se prefiere desde la izquierda:** cambiar la alineación a `.leading`, el signo de los
  desplazamientos y mover la franja al borde izquierdo.

### Cómo probarlo

`git pull` y Run (no hay archivos nuevos).

1. Tocar ⋯ → entra el panel desde la derecha con el fondo oscurecido.
2. Cerrar tocando fuera, con la X y arrastrando el panel hacia la derecha.
3. Desde la pantalla principal, deslizar desde el borde derecho hacia la izquierda → el panel
   sigue al dedo; soltar a medias → vuelve; soltar pasado el 30 % → se abre.
4. Cada opción abre su pantalla.
5. Comprobar que el gesto del borde no molesta al usar el chat ni el botón de responder.
6. Modo claro y oscuro.

**Resultado:** el usuario se queda con el menú lateral (22/10/2026).

---

## Editar frases a mano + botón de pausa (22/10/2026)

Peticiones del usuario.

### Editar frases

Para corregir una frase que no se entendió bien, **en la conversación en marcha y en el
historial**:
- Mantener pulsada la frase → **"Editar frase"** → hoja `EditExchangeView` (nuevo,
  `App/EditExchangeView.swift`): lo que se dijo (en su idioma) y la traducción, los dos
  editables. **"Volver a traducir"** rehace la traducción a partir del original corregido (mismo
  traductor de la app), o se corrige la traducción a mano.
- `ConversationExchange.update(original:translation:)`: cambia los textos según el sentido de la
  frase, quita las palabras dudosas (ya revisada) y marca `isEdited` (se guarda; las antiguas se
  leen como no editadas). Las frases corregidas muestran una etiqueta **"Editada"**.
- En vivo: `SessionViewModel.updateExchange` — la corrección se guarda al pulsar Detener. En el
  historial: `ConversationStore.updateExchange(_:in:original:translation:)` — se guarda al
  momento; el detalle ahora lee las frases del store (`current`), así que se ve enseguida, y el
  PDF, el resumen y las preguntas usan la versión corregida.

### Botón de pausa

- Nuevo estado **`SessionState.paused`**. Botón **pequeño** (54 pt) a la izquierda del botón
  principal, solo con una conversación en marcha: **pausa** ↔ **reanudar** (▶ verde en pausa).
- **Pausar** (`pauseSession`): deja de escuchar y libera micrófono y audio (como al detener),
  pero **no guarda ni borra**: la conversación sigue en pantalla. La frase que se estuviera
  traduciendo en ese momento todavía llega al chat.
- **Reanudar** (`resumeSession`): motor y audio nuevos, misma conversación.
- **Detener** (botón grande) termina y guarda, también desde la pausa. La cabecera muestra
  **"En pausa"** en amarillo. En pausa no aparece la goma (la conversación aún no está guardada).
- "Responder hablando" en pausa reanuda la misma conversación (no empieza otra).

### Cómo probarlo

**Archivo nuevo: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. Compila (si no, pasarme el error).
2. **Editar en vivo:** con la conversación en marcha, mantener una frase → Editar → cambiar lo
   que se dijo → Volver a traducir → Guardar: se ve corregida con "Editada". Detener y abrirla
   en el historial: sigue corregida.
3. **Editar en el historial:** abrir una conversación → mantener una frase → Editar → Guardar.
   Salir y entrar: sigue corregida. Exportar a PDF: sale la versión corregida.
4. **Pausa:** iniciar, hablar, pulsar pausa → "En pausa", no escucha (hablar y comprobar que no
   aparece nada). Reanudar → sigue la misma conversación. Detener → se guarda entera.
5. En pausa, mantener "Responder" → reanuda y responde en la misma conversación.

---

## Bug: el botón Iniciar se queda en blanco antes de ponerse verde (22/10/2026)

**Síntoma:** al pulsar Iniciar, el botón se queda un momento en blanco y de repente se pone
verde.

**Causa:** el código cambia el estado a "escuchando" al instante, así que el retraso era el hilo
principal bloqueado justo después del toque, sin poder redibujar. Lo bloqueaba
`AVSpeechSynthesisVoice.speechVoices()` (recorre todas las voces instaladas para elegir la mejor),
que desde la preparación para los dos sentidos se llamaba **en cada `OnDeviceEngine.init`**, es
decir, en cada Iniciar. Antes era un `static let` calculado una sola vez.

**Arreglo:**
- `OnDeviceEngine.spanishVoice` / `englishVoice`: `static let` (una vez por idioma y por
  ejecución, seguro entre hilos); `cachedVoice(for:)` para usarlas.
- `OnDeviceEngine.prewarmVoices()`: `ContentView` lo llama al abrir la app en una tarea en segundo
  plano, así que al pulsar Iniciar ya están calculadas.
- `Pronunciation` (repaso) usa la misma voz inglesa ya calculada en vez de recorrer las voces
  otra vez.

**Regla:** no llamar a `speechVoices()` (ni nada que recorra recursos del sistema) en el camino
del botón Iniciar.

**Probarlo:** `git pull` y Run. Pulsar Iniciar varias veces: tiene que ponerse verde al instante.

### 2º intento (22/10/2026): el primero no bastó

**Seguía pasando.** Captura del usuario: fotograma **congelado a mitad de la animación** (textos
"Detenido"/"Escuchando…" e "Iniciar"/"Detener" superpuestos, anillos ya puestos, círculo aún
blanco). O sea: la animación empieza al instante, pero el hilo principal se bloquea justo
después. Las voces eran una parte; quedaban tres trabajos lentos en el hilo principal:

1. **`AVAudioEngine.start()`** (`AudioEngineManager.start()`) → ahora en `Task.detached` desde
   `SessionViewModel.beginPipeline()`. `AudioEngineManager` pasa a `@unchecked Sendable` (ya
   estaba pensado para varios hilos). Si se pulsa Detener mientras arranca, se para y se descarta.
2. **Crear `SFSpeechRecognizer`** (carga el modelo de idioma) → `OnDeviceEngine.makeRecognizer`,
   `@concurrent` (con la "concurrencia accesible" del proyecto, una función `nonisolated async`
   correría en el main actor si no) y `-> sending`.
3. **Precalentar la voz** (`synthesizer.write`) → `Task.detached`.

Si aun así se congela: con la app en ese momento, pausa (⏸) en Xcode y captura del **Thread 1**
para ver qué más lo bloquea. Posible error de compilación nuevo: `@concurrent` necesita Swift 6.2
(Xcode 26), que es lo que hay en el Mac.

### Compilación del 2º intento (22/10/2026)

- **Errores "Cannot find 'EditExchangeView' / 'EditedBadge' in scope":** el `.xcodeproj` era
  anterior al archivo nuevo `EditExchangeView.swift` (edición de frases). No es un fallo de
  código: **regenerar el proyecto** (`rm -rf TranslatorApp.xcodeproj && xcodegen generate`).
- **Avisos "'nonisolated(unsafe)' is unnecessary for a constant with 'Sendable' type":** con el
  SDK de iOS 26, `AVSpeechSynthesisVoice`, `AsyncStream.Continuation` y `AudioEngineManager` (ya
  `@unchecked Sendable`) son `Sendable`. Cambiados a `nonisolated` sin `unsafe` (o quitado) en
  `OnDeviceEngine` (continuación y voces) y `AudioEngineManager` (`manager`). Solo eran avisos.
- **Aviso "Update to recommended settings":** **no aplicarlo**. Modifica el `.xcodeproj`
  generado y se pierde al regenerar; en su día se sospechó que había causado problemas (ver
  `docs/DEBUG_LOG.md`). Si algún ajuste hace falta, va en `project.yml`.

**Resultado:** compila y el botón Iniciar ya va bien (22/10/2026).

---

## Bugs de la pausa (22/10/2026)

Al probar la pausa el usuario encontró:

1. **Si se pausa antes de que se traduzca lo dicho, la frase se borra.**
   - Causa: `pauseSession()` paraba el motor en seco (`stop()` cancela el reconocimiento) y el
     texto a medias se tiraba.
   - Arreglo: al pausar se llama a **`engine.finishSpeaking()`** (como al soltar "Responder"):
     la frase se cierra y se traduce, y llega al chat porque la escucha de eventos de ese motor
     sigue viva 10 s más (luego se cancela). El motor se para a los 3 s. La voz de esa frase no
     suena (audio ya parado), salvo que se reanude antes, en cuyo caso suena con el audio nuevo.
2. **Tras reanudar, las frases siguientes se quedan en "Traduciendo…".**
   - Causa exacta **sin confirmar** (sin logs). Dos defectos encontrados que encajan:
     - El motor parado podía **reabrir el reconocimiento** si le llegaba un resultado tardío
       (`commitSegment` → `restartRecognitionUnlessFinishing`), y quedarse funcionando en
       paralelo al nuevo. Arreglo: `OnDeviceEngine.stop()` marca `isFinishing` antes de nada.
     - Si una traducción se atasca, el traductor procesa las peticiones **en orden**, así que
       todas las siguientes esperan para siempre (y la UI se queda en "Traduciendo…").
       Arreglo: **tiempo máximo de 8 s** por traducción en `TranslationBridge` (`Reply` que
       solo se responde una vez: o la traducción o el temporizador). Si salta, aviso: "La
       traducción no ha respondido a tiempo…" en vez de quedarse colgado.
   - **Diagnóstico añadido** en la consola de Xcode: `[Traductor] Traduciendo (…)`,
     `[Traductor] Traducido: …`, `[Traductor] Error de traducción: …` y `[Traductor] La sesión de
     traducción (…) ha terminado` (esta última significaría que el traductor se ha cerrado y ese
     sentido ya no traduce hasta reabrir la app).
   - `resumeSession()` también resetea `isTranslating`.

**Probarlo:** `git pull` y Run (no hay archivos nuevos). Hablar y pausar **antes** de que salga
la traducción → la frase aparece en el chat igualmente. Reanudar y hablar varias frases → se
traducen. **Si vuelve a quedarse en "Traduciendo…"**, copiar las líneas `[Traductor]` de la
consola de Xcode: dirán si la petición llega, si responde o si el traductor se ha cerrado.

---

## Bug: al abrir la app sale (dos veces) el aviso de idiomas (22/10/2026)

**Síntoma:** a veces, al abrir la app, aparece el menú del sistema con los idiomas del iPhone, se
cierra y se abre unas 2 veces rápido, y luego ya no sale.

**Causa:** cada `TranslationSessionHost` (hay dos: inglés → español y español → inglés) llamaba
a `session.prepareTranslation()` al abrir. Esa llamada puede mostrar el aviso de descarga/
confirmación de idiomas **aunque ya estén descargados**, y al haber dos traductores salía dos
veces seguidas.

**Arreglo** (`TranslationSessionHost`, al final de `ContentView.swift`):
- Se consulta antes `LanguageAvailability().status(from:to:)` (y se imprime en la consola:
  `[Traductor] Idiomas …: installed/supported`).
- **Si ya está `installed`, no se llama a `prepareTranslation()`**: no sale ningún aviso.
- Si faltan idiomas, solo lo pide el sentido principal (inglés → español), una vez. Los dos
  sentidos usan los mismos paquetes de inglés y español.
- El sentido español → inglés sigue atendiendo peticiones siempre; su precalentamiento solo se
  hace si todo está instalado (la traducción de prueba también podría abrir el aviso).

**Probarlo:** `git pull` y Run. Cerrar la app del todo y abrirla varias veces: no debe salir el
aviso. En la consola, las dos líneas `[Traductor] Idiomas …` deberían decir `installed`.

---

## Revisión de rendimiento del código completo (22/10/2026)

Revisión pedida por el usuario centrada en lo que se ejecuta **mientras la app escucha**. Seis
mejoras, todas sin cambios visibles:

1. **Animaciones a la frecuencia de pantalla.** `PulsingRings` (anillos del botón, durante toda
   la conversación), `BlinkingCaret` y `TypingDots` usaban `TimelineView(.animation)`, que
   recalcula la vista en **cada fotograma** (hasta 120/s con ProMotion): batería y hilo
   principal ocupados (probable causa del "Energy Impact High" de Fase 1). Ahora anillos y
   puntos son animaciones `repeatForever` (SwiftUI solo interpola escala/opacidad) y el cursor
   usa `TimelineView(.periodic(by: 0.5))` (2 veces por segundo). Se mantiene la regla de no
   cambiar `.frame()` en animaciones continuas.
2. **Cada palabra redibujaba toda la pantalla.** `ContentView` (≈1.000 líneas) leía el
   transcript en su `body`, así que cada resultado parcial recalculaba cabecera, menú, botones
   y chat. El chat es ahora una vista aparte (`ChatView`, en el mismo archivo): solo él se
   redibuja mientras se habla. Además el view model ignora los resultados repetidos (mismo
   texto), que `@Observable` notificaba igualmente.
3. **Desplazamiento animado por palabra.** Antes, una animación de "bajar al final" por cada
   palabra (varias por segundo, acumulándose). Ahora solo se anima al llegar una frase nueva o
   cambiar la respuesta; con la frase en vivo, `scrollTo` sin animar. (Se probó también
   `defaultScrollAnchor(.bottom, for: .sizeChanges)` y se quitó: hacía desaparecer el chat al
   pausar y reanudar — ver abajo.)
4. **PDF generado al abrir cada conversación.** `.task(id: current)` lo creaba al entrar y en
   cada cambio aunque no se compartiera. Ahora se genera al pulsar "Compartir como PDF" y se
   abre la hoja de compartir del sistema (`ActivityShareSheet`).
5. **Guardado en disco en el hilo principal.** `ConversationStore` y `StudyStore` reescriben su
   JSON entero en cada cambio; el de conversaciones crece con el historial. La escritura va
   ahora a `DiskWriter` (cola en serie en segundo plano: orden garantizado). La codificación a
   JSON sigue en el hilo principal (sacarla exigiría hacer `nonisolated` los modelos; no
   compensa todavía).
6. **Cálculos repetidos.** `StudyStore.dueCount` (solo cuenta, sin filtrar ni ordenar) para el
   punto naranja y el menú, en vez de `dueCards` varias veces por redibujado.

Revisado y sin cambios: audio, reconocimiento y traducción ya no bloquean el hilo principal
(arreglos del botón Iniciar); el chat es perezoso (`LazyVStack`); reiniciar el reconocedor por
frase es necesario.

### Cómo probarlo

`git pull` y Run (no hay archivos nuevos).

1. Los anillos del botón, el cursor y los puntos de "traduciendo" se ven igual (o más suaves).
2. Hablar varias frases: el chat baja solo, sin tirones; al llegar cada traducción, desplazamiento
   suave.
3. Subir en el chat a mitad de conversación y seguir hablando: comprobar el comportamiento (con
   el anclaje abajo puede volver al final al crecer; si molesta, se ajusta).
4. Conversaciones guardadas: abrir una larga → entra sin tirón. Compartir como PDF → se genera
   y sale la hoja de compartir.
5. Detener, editar, renombrar, repasar: todo se sigue guardando (cerrar y abrir la app para
   comprobarlo).
6. Opcional: en Xcode, Debug Navigator (⌘7) → **Energy Impact** durante una conversación:
   debería bajar respecto a antes.

### Error de compilación: "Extraneous '}' at top level" (22/10/2026)

Al añadir los mensajes `[Traductor]` en `TranslationSessionHost` (arreglo de la pausa, commit
`a3e39e1`) quedó una `}` de más al final de `ContentView.swift`. El usuario la quitó en local,
lo que luego bloqueó el `git pull` ("Los cambios locales… serán sobrescritos"). Corregido en el
repo; comprobado que las llaves cuadran en todos los `.swift`.

Si un `git pull` se queja de cambios locales en un archivo que ya se ha arreglado en el repo:
`git checkout -- <archivo>` (descarta la copia local) y `git pull`.

### Bug: el chat desaparece al pausar y reanudar (22/10/2026)

Tras las mejoras de rendimiento, al pausar y reanudar el chat se quedaba en blanco y reaparecía
al decir algo. Antes de esas mejoras no pasaba. Causa probable: el anclaje
`.defaultScrollAnchor(.bottom, for: .sizeChanges)` junto con la lista perezosa (`LazyVStack`):
al pausar el contenido encoge (desaparece la frase en vivo) y la vista quedaba en una posición
sin filas dibujadas. Arreglo: quitado ese anclaje (se mantiene `defaultScrollAnchor(.bottom)`
para empezar abajo) y se recoloca abajo sin animar también al cambiar de estado (pausa/reanudar).
**Probarlo:** hablar, pausar, reanudar → el chat sigue visible.

---

## Bug: tras "Responder hablando" tarda en volver a reconocer el inglés, o no lo reconoce (22/10/2026)

**Síntoma:** después de soltar el botón de responder, el inglés de la otra persona tarda un rato
en detectarse o no se detecta.

**Causa:** mientras se responde, el micro va al motor español → inglés y el de la otra persona
no recibe audio. El reconocedor de Apple, tras un rato sin oír nada, **termina solo** con un
error ("no speech detected"). `OnDeviceEngine` filtraba ese error (para no enseñarlo) pero **no
volvía a abrir el reconocimiento**: el motor quedaba sordo hasta la renovación de los 50 s, o
para siempre si se había cancelado.

**Arreglo:**
- `OnDeviceEngine.restartAfterRecognitionEnded()`: cualquier error en la frase en curso (= su
  reconocimiento ha terminado) reabre el reconocimiento tras 300 ms (pausa para no entrar en
  bucle si el error se repite); si había texto a medias, se traduce. No actúa tras `stop()` /
  `finishSpeaking()` (`isFinishing`). Protege también ante silencios largos en una conversación
  normal.
- `TranslationEngine.resumeListening()` (vacío por defecto) y su versión en `OnDeviceEngine`:
  vuelve a escuchar desde cero al momento. `SessionViewModel.finishReply()` lo llama al terminar
  la respuesta, así que el inglés se detecta en cuanto acaba de sonar la respuesta.

**Probarlo:** `git pull` y Run. Iniciar, responder (mantener, hablar en español, soltar),
esperar a que suene en inglés y que la otra persona (o un vídeo) hable en inglés: se tiene que
detectar enseguida. Probar también una respuesta larga (más de 10 s manteniendo el botón) y un
silencio largo (un minuto sin hablar) seguido de una frase en inglés.

### 2º intento (22/10/2026): el primero no bastó

El usuario confirma que **sigue sin detectar el inglés** tras responder. Log de esa prueba: la
respuesta se partió en dos traducciones ("Esto es una" y "Esto es una prueba") y aparecen muchas
líneas `AVAudioBuffer.mm:291 mBuffers[0].mDataByteSize (0) should be non-zero` (del sistema, al
sintetizar; no parecen la causa).

**Causa más probable:** tras soltar, el micro queda en `.muted` (para que no se traduzca la propia
respuesta) hasta que `waitForReplyToFinish` decide que ha terminado de sonar. Esa decisión
dependía de `AudioEngineManager.isPlaybackActive`, que cuenta con los avisos `.dataPlayedBack`
del reproductor; si alguno se pierde (p. ej. al cambiar la salida al altavoz forzado), el
contador no baja y el micro seguía sordo **hasta el máximo de 30 s**. Además, si la respuesta se
partía en varias frases, podía darse por terminada antes de la segunda.

**Arreglo** (`SessionViewModel`):
- `replyAudioEndsAt`: final de la respuesta **calculado** con la duración de cada trozo de audio
  (no depende de los avisos del reproductor). Si el reproductor sigue diciendo que suena, como
  mucho 1,5 s después del final calculado.
- `replyPendingTranslations` (frases mandadas a traducir y aún sin volver) y `replyFinalSeen`
  (llegó el resultado definitivo tras soltar, o 1,6 s): no se termina hasta tener la respuesta
  entera.
- Si no se dijo nada, se termina enseguida. Máximo absoluto 20 s.
- **Consola:** `[Traductor] Respuesta: empieza / botón soltado / termina (motivo)`,
  `[Traductor] Micro → inglés`, `[Traductor] Reconocimiento (…): se reabre tras la respuesta` y
  `… había terminado solo, se reabre`.

**Probarlo:** responder y, en cuanto acabe de sonar, hablar en inglés. Si falla, pasar las líneas
`[Traductor]` de esa prueba (dirán si el micro volvió al inglés y si el reconocimiento se
reabrió).

### Consumo de energía (informe de Xcode del usuario, 22/10/2026)

Energy Impact medio **"High"** (zona baja de "High"); reparto: CPU 70 %, GPU 17 %, pantalla 13 %;
CPU instantánea ~12 %, memoria 43 MB, sin red ni disco. Lectura:
- Es esperable en una app que tiene **micrófono + reconocimiento de voz + traducción + síntesis
  funcionando continuamente**; buena parte del reconocimiento lo hace el sistema por la app. La
  traducción en directo de Apple también consume mucho.
- La GPU (17 %) es sobre todo la animación de los anillos mientras se escucha.
- Ideas para bajarlo más, **sin hacer** (decidir con el usuario): (1) atenuar o parar los anillos
  tras unos segundos sin voz; (2) pausar el reconocimiento en silencio (detección de voz) — es lo
  que más ahorraría pero puede perder el principio de las frases; (3) búferes de micro más
  grandes (menos llamadas por segundo, algo más de retraso).

### 3er intento (22/10/2026): causa real encontrada con los logs

Con el 2º intento, **al mantener el botón ya no se reconocía el español**. Log: mientras se
mantenía, `Reconocimiento (englishToSpanish): había terminado solo, se reabre` y
`Reconocimiento (spanishToEnglish): había terminado solo, se reabre` **alternándose** sin parar.

**Causa real (confirmada por el log):** el iPhone solo permite **un reconocimiento de voz activo
a la vez** en la app: al empezar uno, corta al otro. Era el riesgo anotado en "Responder
hablando" ("dos reconocedores a la vez"). Con el reabrir automático del 1er intento, inglés y
español se cortaban mutuamente en bucle. Y explica el bug original: al responder, el español
cortaba al inglés y este se quedaba muerto.

**Arreglo:**
- `TranslationEngine.suspendListening()` (vacío por defecto) y su versión en `OnDeviceEngine`
  (`isSuspended`): deja de reconocer a propósito; lo que la otra persona estuviera diciendo a
  medias se traduce antes. Sin reabrir automático ni renovación mientras está suspendido.
- `SessionViewModel.beginReply()` suspende el motor de la otra persona **antes** de arrancar el
  de la respuesta; `finishReply()` lo reanuda (`resumeListening()`, que quita la suspensión). Si
  la sesión se recrea en mitad de una respuesta, el motor nuevo se suspende al arrancar.
- Al cerrar una frase con el motor suspendido o terminando, su reconocimiento se **cancela ya**
  (antes se dejaba 2 s vivo para las palabras dudosas, ocupando el reconocedor).
- **Freno** en el reabrir automático: si se reabrió hace menos de 2 s, espera 2 s. Ningún bucle
  así puede volver a ser rápido.

**Probarlo:** mantener Responder y hablar en español → se reconoce; soltar → suena en inglés →
hablar en inglés → se reconoce. En la consola deberían salir, en orden: `Respuesta: empieza`,
`Reconocimiento (englishToSpanish): se suspende`, `botón soltado`, `termina (…)`,
`se reabre tras la respuesta`, `Micro → inglés` — y **ningún** "había terminado solo" en bucle.

**Resultado del 3er intento: funciona (22/10/2026).** Responder y volver a detectar el inglés
va bien.

---

## Backup antes del modo de dos iPhones (22/10/2026)

Carpeta **`backup-antes-dos-iphones-2026-10-22/`** (con README), rama
**`backup/antes-dos-iphones-2026-10-22`** y etiqueta del mismo nombre: la app completa y probada
justo antes de empezar el modo de dos iPhones. Los backups anteriores se mantienen.

---

## Modo de dos iPhones — prototipo (22/10/2026)

Petición del usuario: un modo **aparte** del actual (que no cambia) para conversar con otro
iPhone que tenga la app: cada persona habla en su idioma por su iPhone y oye a la otra traducida
en el suyo; los dos ven el mismo chat y cada uno guarda la conversación.

### Cómo funciona

- **Menú lateral → "Dos iPhones"** → pantalla completa `TwoPhoneView`. Si había una
  conversación normal en marcha o en pausa, se termina y se guarda antes (usa su propio micro).
- **1. Preparar:** "Yo hablo: Español / English" y un nombre (lo ve el otro iPhone; se
  recuerda). "Buscar el otro iPhone".
- **2. Conectar:** los dos iPhones se anuncian y se buscan a la vez (MultipeerConnectivity:
  wifi/Bluetooth directo, **sin internet ni servidor, gratis**, cifrado). Uno toca al otro en
  "iPhones cercanos" (se ve qué idioma habla) y el otro acepta la invitación.
- **3. Conversación:** cada iPhone escucha **solo a su dueño en su idioma**, reconoce, traduce y
  **envía el texto ya traducido**; el otro iPhone lo **dice en voz alta** en su idioma (por
  auriculares o altavoz) y lo añade al chat. Lo propio a la derecha, lo del otro a la izquierda.
  - El iPhone que habla **no sintetiza** su traducción (`OnDeviceEngine.speaksTranslation =
    false`): la voz la pone el otro → menos CPU.
  - Botón de micro: silenciar/activar el micro propio (suspende el reconocedor); **se sigue
    oyendo al otro**.
  - Sin auriculares, la protección contra eco evita que el micro recoja la voz del otro que
    suena por el altavoz.
  - La pantalla no se apaga sola mientras se está conectado.
  - Avisos: si los dos eligen el mismo idioma, si se pierde la conexión (vuelve a buscar) o si
    el otro termina.
- **Terminar:** avisa al otro, desconecta y guarda la conversación en el historial de **este**
  iPhone (el otro guarda la suya).

### Piezas (`Sources/TwoPhone/`, nuevo)

- **`PeerLink`**: conexión (`MCSession` cifrada, anunciante + buscador). Anuncia el idioma en
  `discoveryInfo`. Invitaciones con aceptar/rechazar. Mensajes `PeerMessage` en JSON: `hello`
  (idioma), `phrase` (original + traducción + sentido), `bye`.
- **`TwoPhoneSession`**: motor propio en el idioma del dueño (sin voz), audio propio,
  `AudioInputRouter` para silenciar, `AVSpeechSynthesizer` para decir las frases que llegan (voz
  del idioma propio) por `AudioEngineManager`.
- **`TwoPhoneView`**: las tres pantallas.
- **Info.plist:** `NSLocalNetworkUsageDescription` (también como `INFOPLIST_KEY_*` en
  `project.yml`) y `NSBonjourServices` (`_traductor-chat._tcp` / `_udp`, solo en
  `Resources/Info.plist` porque es una lista).

### Cómo probarlo (con el iPhone de la pareja)

**Archivos nuevos y cambios en Info.plist: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. **Instalar en el segundo iPhone:** conectarlo al Mac, elegirlo como destino en Xcode y Run.
   La primera vez: en ese iPhone, Ajustes → General → VPN y gestión de dispositivos → confiar en
   el perfil de desarrollador. La cuenta gratuita permite hasta 3 dispositivos; caduca a los 7
   días como en el tuyo. En ese iPhone tienen que estar descargados los idiomas de Traducir
   (inglés y español).
2. En los dos: menú → Dos iPhones. Cada uno elige su idioma (uno Español, otro English) y un
   nombre → Buscar. **La primera vez, iOS pide permiso de "red local": aceptar** (si se
   rechaza, no se encuentran; se cambia en Ajustes → Privacidad → Red local).
3. En uno, tocar al otro en la lista; en el otro, Aceptar.
4. Hablar cada uno en su idioma: el otro iPhone debe decir la traducción en voz alta y los dos
   chats deben mostrar lo mismo.
5. Silenciar el micro en uno: deja de enviar, pero sigue oyendo al otro.
6. Terminar en uno: el otro ve el aviso. Las conversaciones aparecen en el historial de cada uno.
7. Consola: líneas `[Traductor] Dos iPhones: …` (búsqueda, estados de conexión, errores).

### Riesgos conocidos del prototipo

- **En la misma habitación**, el micro de cada iPhone puede oír también a la otra persona (en
  otro idioma) y reconocer algo raro. Con cada uno hablando cerca de su iPhone debería ir bien;
  si molesta, siguiente paso: modo "mantener para hablar".
- Si un iPhone se bloquea o la app pasa a segundo plano, la conexión puede caerse (vuelve a
  buscar sola).
- La primera vez puede tardar unos segundos en verse el otro iPhone.

---

## Batería: cómo bajar la CPU sin perder rendimiento (exploración, 22/10/2026)

Medida de partida (Xcode, modo normal): Energy Impact "High" (zona baja), CPU 70 % del consumo,
GPU 17 %, pantalla 13 %; CPU instantánea ~12 %.

**Dónde se va la CPU** (de más a menos, estimado):
1. **Reconocimiento de voz continuo**: procesa audio sin parar, también en los silencios (que
   en una conversación son buena parte del tiempo). Es lo que más pesa.
2. **Motor de audio** (entrada + salida a 48 kHz siempre en marcha; la salida es necesaria
   porque comparte motor con la entrada).
3. Traducción y síntesis: a ráfagas, solo al cerrar frases.
4. Nuestro código en el hilo principal: ya bajo tras las mejoras de rendimiento.

**Opciones**, por relación ahorro/riesgo:

| # | Idea | Ahorro | Riesgo / coste | Recomendación |
|---|---|---|---|---|
| A | **Puerta de voz (VAD) con pre-escucha**: medir la energía de cada búfer del micro (muy barato); tras ~1,5 s de silencio, suspender el reconocimiento (`suspendListening`, ya existe); guardar siempre el último ~0,5 s de audio; al detectar voz, reanudar y pasarle primero ese medio segundo para no perder el principio de la frase | **Alto** (el reconocedor no trabaja en los silencios) | Medio: unas décimas más de retraso en la primera palabra tras un silencio; umbral a ajustar con ruido ambiente | **Sí, la siguiente** |
| B | Anillos del botón: atenuarlos/pararlos mientras no hay voz (usa la misma señal de A) | Medio en GPU (17 %) | Bajo | Sí, junto con A |
| C | Búfer del micro de 1024 a 4096 muestras: 4 veces menos llamadas por segundo | Bajo | Bajo (≤ 60 ms de retraso) | Opcional, medir |
| D | Dar al reconocedor audio ya a 16 kHz mono | Dudoso (movemos el trabajo, no lo quitamos) | Medio | No |
| E | Parar la salida de audio cuando no suena nada | Muy bajo | Medio (comparte motor con el micro) | No |

En el modo de dos iPhones ya se ahorra: cada iPhone tiene un solo reconocedor y no sintetiza
sus propias frases.

**Cómo medirlo:** misma prueba antes y después (p. ej. 2 minutos de conversación con pausas
normales), mirando Energy Impact y CPU en Xcode (⌘7).

### Primera prueba con dos iPhones (22/10/2026)

El modo funciona (conectan y se traducen). Problemas encontrados por el usuario:

**1. Tras silenciar y reactivar el micro, a veces deja de detectar y se queda en silencio.**
Dos causas probables, ambas silenciosas:
- **Protección contra eco atascada** (`AudioEngineManager.isEchoGuardActive`): sin auriculares,
  mientras suena algo por el altavoz se ignora el micro, y "suena algo" dependía solo del
  contador de avisos `.dataPlayedBack` del reproductor; si se perdía uno, **el micro quedaba
  ignorado para siempre**. Arreglo (sirve para todos los modos): `PlaybackQueue.estimatedEnd`,
  final calculado con la duración de cada búfer; la protección dura hasta ese final + 300 ms, y
  el contador solo cuenta como mucho 1,5 s más allá. `isPlaybackActive` usa lo mismo.
- **Sin reinicio si iOS para el audio** en este modo (el modo normal sí lo hacía con
  `onConfigurationChange`). Arreglo: `TwoPhoneSession.restartAudio()`.

**2. Cada iPhone oye y traduce también a la otra persona** (estando cerca).
- Arreglo: modo **"Mantener para hablar"** (`TwoPhoneSession.holdToTalk`), **por defecto**: el
  micro solo escucha mientras se mantiene el botón; al soltar sigue 0,5 s (el reconocedor va
  por detrás de la voz) y luego cierra la frase (`suspendListening` la traduce y la envía). Se
  puede cambiar a "Siempre escuchando" con un selector en la conversación; se recuerda.
- Pendiente (opcional): en "Siempre escuchando", filtrar por **volumen** para quedarse solo con
  la voz cercana — usa la misma medición que la puerta de voz de la batería (opción A).

**3. Nombre de las conversaciones compartidas** → **"Con <nombre> · <fecha>"**
(`ConversationStore.save(_:title:)`, `TwoPhoneSession.peerName`).

**Probarlo:** `git pull` y Run en los dos iPhones (no hay archivos nuevos). Conectar; en
"Mantener para hablar" cada uno pulsa mientras habla: el otro iPhone no debe traducir lo que no
se ha dicho pulsando. Probar "Siempre escuchando" silenciando y reactivando varias veces. Al
terminar, la conversación aparece como "Con <nombre> · …". Consola: `Dos iPhones: micro
activado/silenciado` y `el sistema paró el audio, se reinicia`.

---

## Repaso: guardar solo una parte de una frase (22/10/2026)

Petición del usuario: en frases largas no siempre interesa aprender la frase entera, sino unas
palabras que no se entendieron o un trozo.

- Al mantener pulsada una frase (chat en vivo o conversación guardada), además de "Guardar para
  repasar" hay **"Guardar una parte…"** (`StudySaveButton.onSavePart`).
- **`PartialStudySaveView`** (nuevo, `App/PartialStudySaveView.swift`): la frase en inglés como
  **palabras que se tocan** (`WordFlowLayout`, filas que se reparten como un texto):
  - un toque = esa palabra; un segundo toque en otra = el trozo entre las dos; tocar de nuevo =
    empezar otra selección. La primera palabra de un trozo pendiente se marca con borde.
  - Debajo: lo elegido (sin signos en los extremos), escucharlo, y el **significado traducido
    solo** (se puede corregir). Se ve también la frase completa en español.
- **Contexto:** `StudyCard.context` guarda la frase completa en inglés (opcional; las tarjetas
  antiguas no lo tienen). La explicación de la IA (`ConversationAssistant.explain(…context:)`)
  explica el sentido que tiene **en esa frase**. Se muestra en el detalle de la tarjeta ("En la
  frase") y en el repaso **solo al acertar** (antes desvelaría la respuesta).
- `StudyCardSaver`: lo común a "Añadir palabra" y "Guardar una parte" (traducir si falta el
  significado, guardar, pedir la explicación en segundo plano).

**Probarlo** (archivo nuevo: regenerar el proyecto): mantener una frase larga → Guardar una
parte… → tocar una palabra → se traduce → Guardar. Otra vez con un trozo (primera y última
palabra). Repaso → abrir la tarjeta: "En la frase" y la explicación con ese sentido. Repasarla:
la frase de contexto aparece al acertar.

---

## Bug: con auriculares, la respuesta sonaba bajito por el auricular de llamadas (22/10/2026)

**Síntoma:** con un auricular puesto, al responder (mantener, hablar español, soltar), el
inglés no salía por el altavoz sino por el iPhone **muy bajo, "como una llamada sin altavoz"**
(= el auricular de llamadas del iPhone, el que se pone en la oreja).

**Causa:** `setForceSpeaker(true)` aplica `overrideOutputAudioPort(.speaker)`. Ese cambio de
ruta hace que iOS reconfigure el audio → la sesión se reactiva → `activateNow()` vuelve a elegir
el micro integrado (`setPreferredInput`), lo que puede mandar la salida al **auricular de
llamadas** y quitar el override. `applySpeakerOverride` tenía `guard forceSpeaker !=
isSpeakerOverridden`: como ya constaba como forzado, **no lo volvía a forzar**.

**Arreglo** (`AudioSessionConfigurator.applySpeakerOverride`):
- Mientras se fuerza el altavoz, el override se **reaplica siempre** que se activa la sesión
  (después de elegir el micro integrado).
- **Plan B:** si tras el override la salida sigue sin ser el altavoz (`currentRoute`), se quita
  el Bluetooth de la categoría (`[.defaultToSpeaker]`) mientras dura la respuesta; al dejar de
  forzar se restauran las opciones normales (`desiredOptions` mantiene esto coherente al
  reactivar).
- Consola: `[Traductor] Altavoz forzado; salida: …` y `Altavoz ya no forzado; salida: …` con el
  nombre de la salida real.

**Probarlo:** con un auricular puesto, responder: el inglés debe sonar **alto por el altavoz**;
después, la otra persona se vuelve a oír por el auricular. En la consola, la línea "Altavoz
forzado; salida:" debería decir "Altavoz" (o "Speaker"); si dice "Receptor"/"Receiver", pasármela.

---

## Estado al cierre del 22/10/2026

**Confirmado por el usuario: todo lo probado funciona** — modo de dos iPhones con sus arreglos
("Mantener para hablar", micro que se quedaba mudo, nombre "Con <persona>"), guardar una parte
de una frase para el Repaso, y la respuesta en inglés alta por el altavoz con auriculares.

**Quedan sin confirmar** (no son fallos conocidos, solo falta probarlos a propósito):
- Paso 3: ajuste a 400 ms tras punto (que no corte frases con pausa para pensar).
- Paso 5: ritmo adaptativo de la voz en un monólogo largo.
- Paso 8a: atajo con el botón de Acción, con la app cerrada y con Siri.
- Paso 11: palabras dudosas en naranja (todavía no ha salido ninguna).
- Recuperación del audio tras una llamada o al conectar/desconectar auriculares.

**Siguiente propuesto:**
1. **Batería — puerta de voz (VAD)** con pre-escucha + parar los anillos en silencio (opciones A
   y B del análisis de batería). Con la misma medición de volumen: en el modo de dos iPhones
   "Siempre escuchando", quedarse solo con la voz cercana.
2. 8b: control en el Centro de Control y traducción en la pantalla de bloqueo (necesita
   extensión de widgets).
3. Fase 4: distribución (TestFlight / App Store, cuenta de pago) — imprescindible para que el
   modo de dos iPhones lo use alguien que no sea de casa.

**Backups disponibles:** `backup/tarjetas-2026-10-21`, `backup/menu-flotante-2026-10-22`,
`backup/antes-dos-iphones-2026-10-22` (ramas, con carpeta y README las dos últimas).

---

## Batería: puerta de voz (VAD) — opciones A y B (22/10/2026)

### Qué se ha hecho

- **`VoiceActivityGate`** (nuevo, `Audio/VoiceActivityGate.swift`), entre el micro y el router:
  - Mide el volumen de cada búfer (RMS con Accelerate, en el hilo de audio, coste mínimo) y
    **aprende el ruido de fondo** (media lenta cuando no hay voz). Es "voz" lo que supera el
    ruido en `marginDB` y un mínimo absoluto, durante 2 búferes seguidos (~40 ms).
  - Tras **1,5 s sin voz** → `onSpeechEnd` → el reconocedor se **suspende**
    (`suspendListening`, que antes traduce lo dicho a medias). Es lo que más ahorra: el
    reconocedor ya no trabaja en los silencios.
  - Al empezar la voz → `onSpeechStart` → el reconocedor se **reanuda** (`resumeListening`) y
    `markReady()`. Mientras arranca se guarda el audio, y se le pasa primero el **último medio
    segundo de antes de la voz** (`preRoll`, copias de los búferes): no se pierde el principio.
  - Sensibilidad `normal` (margen 12 dB, mínimo −55 dBFS) o `nearVoiceOnly` (18 dB, −38 dBFS).
  - `setBypass` (todo pasa directo) y `requestReset` (volver a "silencio").
- **Modo normal** (`SessionViewModel`): puerta `normal`. Tras arrancar, el reconocedor se suspende
  si nadie habla. Mientras se responde, la puerta deja pasar todo (bypass); al terminar la
  respuesta vuelve a "silencio" y el reconocedor de la otra persona se reanuda **cuando la
  puerta oye hablar** (sustituye al `resumeListening` inmediato del arreglo anterior).
- **Anillos del botón solo con voz** (`isVoiceDetected`): ahorra GPU y sirve de indicador "te
  estoy oyendo".
- **Dos iPhones, "Siempre escuchando"**: puerta `nearVoiceOnly` → **solo la voz cercana** (el
  dueño hablándole a su iPhone), no la otra persona a un metro. En "Mantener para hablar", bypass.
- Consola: `[Traductor] Puerta de voz: voz → reconocedor activo` / `silencio → reconocedor en
  pausa` (y `Dos iPhones: voz cercana…`).

### Cómo probarlo

**Archivo nuevo: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. Iniciar y quedarse en silencio: los anillos no laten; consola "silencio → reconocedor en
   pausa" a los ~1,5 s.
2. Hablar en inglés (o un vídeo): los anillos laten, se traduce **sin perder las primeras
   palabras**. Apuntar si la primera palabra tarda más en aparecer.
3. Ruido de fondo (tele, calle): ¿se abre la puerta sola? (si pasa mucho, subir `marginDB`).
   Hablar bajo o lejos: ¿se queda cerrada? (si pasa, bajarlo).
4. Responder y luego hablar en inglés: sigue funcionando.
5. **Batería:** misma prueba que antes (Xcode ⌘7, Energy Impact) con una conversación con
   pausas normales: debería bajar respecto a "High".
6. Dos iPhones en "Siempre escuchando": cada iPhone debería traducir solo a su dueño. Si no
   recoge al dueño cuando habla normal, la sensibilidad cercana es demasiado estricta (bajar
   `minimumDB` de `nearVoiceOnly`).

---

## Principio de las frases perdido + comparación con el Traducir de Apple (22/10/2026)

**Síntoma (usuario):** "no suele escuchar el principio de las frases". Pide quitar lo que lo
cause y aplicar lo que hace mejor el Traducir de Apple (reconoce mejor y no corta igual).

### Causas encontradas

1. **Paso 11 (palabras dudosas):** al cerrar una frase, su reconocimiento se dejaba vivo 2 s
   (`endRecognition(lettingFinalResultArrive:)`) para recibir las confianzas, mientras arrancaba
   el de la frase siguiente. Pero el iPhone **solo permite un reconocimiento activo a la vez**
   (descubierto con "Responder"): el viejo le quitaba el sitio al nuevo justo al empezar la
   frase siguiente. **Quitado:** el anterior se cancela al momento.
2. **De fondo: reinicio en cada frase.** Cada frase cerraba el reconocimiento y abría otro
   (`endRecognition` + `beginRecognition`); en cada arranque se pierden décimas, y con ellas el
   principio de la frase siguiente si se habla seguido.
3. **Puerta de voz con 1,5 s:** en las pausas normales entre frases se pausaba el reconocedor y
   cada reanudación era otro arranque nuevo.

### Por qué el Traducir de Apple va mejor

| | Traducir / Traducción en directo de Apple | Esta app (hasta hoy) |
|---|---|---|
| Reconocimiento | **Un único reconocimiento continuo** (API `SpeechAnalyzer`/`SpeechTranscriber` de iOS 26, pensada para audio largo) | Se cerraba y reabría en cada frase |
| Dónde cortar | El propio modelo decide qué trozo es definitivo (resultados "volátiles" y "finales") | Temporizadores de pausa (0,25/0,4/0,7 s) |
| Micrófono | Aislamiento de voz de los AirPods (varios micrófonos + procesado) | Un micro del iPhone sin procesar (el procesado de voz de Apple dejó el micro mudo en el paso 1) |
| Integración | Del sistema, sin límites de app | Límite de ~1 minuto por reconocimiento (`SFSpeechRecognizer`) |

### Qué se ha aplicado

- **Reconocimiento continuo** (`OnDeviceEngine`): el reconocimiento ya **no se reinicia en cada
  frase**. El reconocedor devuelve todo lo dicho desde que empezó; `committedWordCount` cuenta
  las palabras ya mandadas a traducir, y la frase en curso es lo que viene después
  (`pendingPart`, con la posición de cada palabra en el texto, `endOffset`). Al cerrar una frase
  por pausa solo se avanza ese contador. Se reinicia únicamente cuando hace falta: resultado
  definitivo (fin del reconocimiento), error, suspensión, o la **renovación de los ~50 s**, que
  ahora **espera** (hasta 8 s) a que no se esté hablando. La tarjeta "en vivo" muestra solo la
  frase en curso.
- **Sin dos reconocimientos a la vez:** fuera el retraso de 2 s del paso 11. Las palabras dudosas
  solo se marcan cuando llega un resultado definitivo (menos a menudo; nunca habían salido).
- **Puerta de voz menos agresiva:** pausa el reconocedor tras **4 s** de silencio (no 1,5 s), así
  que no se pausa entre las frases de una conversación normal; pre-escucha de **1 s**.
- **No aplicado (y por qué):**
  - `SpeechAnalyzer` (la API que usa Apple): falló en el paso 6 (bloqueó la app); el
    reconocimiento continuo da su principal ventaja con el motor que ya funciona. Si no basta,
    se puede reintentar con lo aprendido (todo fuera del hilo principal, `.fastResults`).
  - Aislamiento de voz: el procesado de voz de Apple dejó el micro mudo en el paso 1; ahora hay
    reinicio ante cambios de configuración, así que se podría reintentar como opción aparte.

### Aviso de idiomas al abrir (3er arreglo)

Seguía saliendo. Ahora **nunca** se llama a `prepareTranslation()` al abrir; la traducción de
prueba solo se hace si el par está `installed`. Si faltara un idioma de verdad, el sistema lo
pedirá al traducir la primera frase. **Si vuelve a salir:** pasar las líneas `[Traductor] Idiomas
…` de la consola (dicen qué estado ve la app).

### Cómo probarlo

`git pull` y Run (no hay archivos nuevos).
1. Hablar varias frases seguidas, con pausas cortas: **no debe perderse el principio** de
   ninguna. La frase en vivo solo muestra lo que se está diciendo ahora.
2. Que no corte frases a la mitad más que antes, y que las traducciones lleguen igual de rápido.
3. Una conversación de más de un minuto: en la renovación (~50 s) no debe cortarse una frase.
4. Silencio de más de 4 s → consola "silencio → reconocedor en pausa"; al volver a hablar, no se
   pierde el principio.
5. Responder y la pausa siguen funcionando.
6. Abrir la app varias veces: sin aviso de idiomas.

---

## Bug: tras la primera frase ya no escucha más (23/10/2026)

**Síntoma (usuario):** con el reconocimiento continuo, traduce la primera frase y después nada.

**Causa:** el reconocimiento continuo da por hecho que el reconocedor devuelve **todo** lo dicho
desde que empezó, y traduce solo lo que va después de las palabras ya traducidas
(`committedWordCount`). Pero tras una pausa el reconocedor del iPhone a veces **empieza de cero**
(devuelve solo lo nuevo). Con menos palabras que las ya traducidas, `pendingPart` no veía nada
nuevo → sordo hasta decir una frase más larga que todo lo anterior, o hasta la renovación de 50 s.

**Arreglo (`OnDeviceEngine`):** se guardan las palabras ya traducidas (`committedWords`) y en cada
resultado se comparan con el principio del texto (`transcriptionWasReset`). Si no coinciden (menos
de la mitad en su sitio, o hay menos palabras y alguna cambia), es un texto nuevo: se vuelve a
contar desde cero. Consola: `[Traductor] Reconocimiento (…): el reconocedor empezó de cero tras
una pausa`.

**Probarlo:** `git pull` y Run (no hay archivos nuevos). Decir varias frases con pausas de 1-3 s:
todas deben traducirse, sin repetir ninguna ya traducida. Si se repite una frase o vuelve a
quedarse sordo, pasar la consola (las líneas `[Traductor]`).

### Repetía una frase de antes al pulsar "Responder" (23/10/2026)

**Síntoma (usuario):** con el arreglo anterior funciona, pero alguna vez, al pulsar para hablar en
español (la 2ª vez), ha sonado una frase ya traducida.

**Causa:** al pulsar Responder, el reconocimiento del inglés se cierra (`endRecognition` →
`endAudio`). Eso hace que el reconocedor mande un último resultado con **todo** lo dicho, que
llegaba todavía con el número del reconocimiento activo. Como el reconocedor había empezado de
cero entre medias, ese texto completo no coincidía con la última frase y se tomaba por nuevo →
se traducía otra vez.

**Arreglo (`OnDeviceEngine`):**
- `endRecognition` sube `phraseNumber`: lo que llegue de un reconocimiento cerrado se ignora.
- `committedHistory`: todo lo traducido en el reconocimiento actual. Si el reconocedor vuelve a
  dar el texto completo tras haber empezado de cero, se reconoce y no se repite (consola:
  `vuelve el texto completo, no se repite`).

**Probarlo:** `git pull` y Run. Hablar varias frases en inglés con pausas, Responder, más inglés,
Responder otra vez (varias veces): no debe sonar ninguna frase ya traducida.

### Repetía la primera frase en cuanto se empezaba a decir la segunda (23/10/2026)

**Síntoma (usuario):** traduce la primera frase en inglés; al empezar a decir la siguiente, en
cuanto detecta voz, vuelve a decir la primera.

**Causa:** el reconocedor alterna. Tras la pausa empieza de cero (se detecta y el contador de
palabras traducidas pasa a 0), pero al seguir hablando a veces **vuelve a dar el texto completo**
(frase 1 + lo nuevo). Con el contador a 0, todo parecía nuevo y la frase 1 se traducía otra vez.
La comprobación del "texto completo" del arreglo anterior solo actuaba con el contador por encima
de 0, justo al revés de lo que hacía falta.

**Arreglo (`OnDeviceEngine`):** `containsFullHistory` se comprueba **siempre, antes** de mirar si
ha empezado de cero: si el texto empieza por todo lo traducido en este reconocimiento
(`committedHistory`), el contador se pone a ese total y solo se traduce lo de después. Con
historiales muy cortos (1-2 palabras) se exige coincidencia exacta.

**Probarlo:** `git pull` y Run. Frase en inglés → esperar a que suene → otra frase, varias veces
y con pausas de distinta duración: ninguna debe repetirse ni perderse. Si pasa, pasar las líneas
`[Traductor] Reconocimiento` de la consola ("empezó de cero" / "vuelve el texto completo").

### Se descarta el reconocimiento continuo: un reconocimiento por frase + audio reciente (23/10/2026)

**Síntoma (usuario), tras los arreglos anteriores:** a veces repite frases juntas y no oye la
primera palabra.

**Decisión:** el reconocimiento continuo depende de cómo el reconocedor rehace el texto tras cada
pausa (a veces empieza de cero, a veces vuelve a dar todo, a veces rehace palabras), sin avisar y
sin documentar. Cada parche arreglaba un caso y abría otro. **Se vuelve a un reconocimiento nuevo
por frase** (lo que funcionaba), manteniendo lo bueno de los arreglos de ayer: nunca dos
reconocimientos a la vez (cancelación inmediata), puerta de voz a 4 s, la renovación de los 50 s
espera a que no se hable, y lo que llega de un reconocimiento cerrado se ignora.

**La causa real de perder la primera palabra:** si la persona empezaba la frase siguiente justo
al cerrarse la anterior, ese audio iba al reconocimiento que se cancelaba (el reconocedor tarda
unas décimas en sacar texto, así que la frase aún no se veía "empezada"). **Arreglo:** el motor
guarda el último 1,5 s de audio (`AudioState.recent`, copias, con lock compartido con `submit`) y
al abrir el reconocimiento de la frase siguiente le pasa primero lo que sonó **desde la última
palabra reconocida** (la pausa y el principio de lo nuevo). Consola: `[Traductor]
Reconocimiento: se le pasan N búferes de audio reciente`. Tras reanudar por la puerta de voz no se
hace (la puerta ya pasa su propia pre-escucha).

**Probarlo:** `git pull` y Run (no hay archivos nuevos).
1. Frases seguidas con pausas cortas y largas: ninguna se repite y no se pierde la primera
   palabra (probar a empezar la siguiente justo al acabar la anterior).
2. Responder, pausa y silencio de más de 4 s siguen funcionando.

---

## Paso 6, 2º intento: `SpeechAnalyzer` (iOS 26) — rama `speechanalyzer` (23/10/2026)

En **rama aparte** (`speechanalyzer`), como pedía la nota del 1er intento: `main` sigue con el
motor de siempre, que funciona.

### Por qué ahora

Es la API que usa el Traducir de Apple: **un único reconocimiento continuo** en el que el propio
reconocedor dice qué texto es **provisional** y cuál **definitivo**. Con `SFSpeechRecognizer` el
reconocimiento continuo falló (había que adivinar qué parte era nueva: frases repetidas o sordo),
y reiniciar en cada frase se come el principio de la siguiente. Esto ataca la raíz.

### Qué se ha hecho

- **`SpeechAnalyzerEngine`** (nuevo, `Engines/SpeechAnalyzerEngine.swift`), los dos sentidos
  (inglés → español y "Responder"/dos iPhones):
  - Lo pesado (crear el transcriptor, descargar el modelo la 1ª vez, `prepareToAnalyze`) va
    **fuera del hilo principal** (`makeAnalyzer`, `@concurrent`). Cada paso deja su tiempo en la
    consola: `[Traductor] SpeechAnalyzer: transcriptor creado / modelo cargado en …` y `listo en …`.
  - `.fastResults` + `.volatileResults`.
  - Al parar, `cancelAndFinishNow()` (en el 1er intento se esperaba a que terminase de analizar).
  - Solo se traduce texto **definitivo**. Tras la pausa de siempre (250/400/700 ms,
    `OnDeviceEngine.pauseBeforeCommit`) se cierra la frase; si queda algo provisional, se pide al
    analizador que lo dé por definitivo (`finalize`) y se cierra en cuanto llega (respaldo 1,5 s).
  - **Puerta de voz sin reinicios:** en los silencios largos y al "Responder" simplemente no se le
    pasa audio (`FeedState.isFeeding`); lo que hubiera a medias se traduce.
  - **Audio mientras arranca:** cargar el modelo tarda más; el audio de esos momentos se guarda
    (hasta 5 s) y se le pasa al estar listo (p. ej. pulsar Responder y hablar enseguida).
  - **Glosario:** como contexto del analizador (`AnalysisContext.contextualStrings`), toda la sesión.
  - Sin palabras dudosas (paso 11) en este motor.
- **`EngineConfiguration.preferSpeechAnalyzer = true`**: en iOS 26+ se usa el motor nuevo.
  `false` → el de siempre, sin tocar nada más.

### Cómo probarlo

**Archivo nuevo y rama nueva:**

```bash
git fetch origin && git checkout speechanalyzer && git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. **Compila.** API nueva, sin poder compilar en el servidor: si falla, pasar los errores tal cual
   (lo más probable: nombres de `AnalysisContext`, `prepareToAnalyze` o `finalize`).
2. **Arranque:** pulsar Iniciar. La 1ª vez puede salir "Descargando el modelo de voz…". Apuntar
   los tiempos `[Traductor] SpeechAnalyzer:` de la consola. **La app no debe bloquearse.** Si se
   bloquea: botón de pausa (⏸) de Xcode y captura del hilo 1 (Thread 1).
3. **Frases seguidas** con pausas cortas y largas: ninguna repetida, ninguna perdida, sin perder
   la primera palabra. Apuntar si la traducción llega más rápida o más lenta que con `main`.
4. **Más de 1 minuto** hablando: sin cortes.
5. **Responder** (también hablando nada más pulsar), **pausa**, silencio de más de 4 s.
6. **Glosario:** decir "Raul" → ¿sale bien?
7. Dos iPhones, si se puede.

**Volver al motor de siempre:** `git checkout main` (o `preferSpeechAnalyzer = false`). Si va
mejor, se fusiona a `main`.

### 1ª prueba (23/10/2026): compila; la 1ª frase bien, después "Hello" → "."

**Síntoma:** tras la primera frase, al decir "Hello" la frase en vivo y la traducción hablada
eran ".".

**Causa probable:** el analizador entrega a veces la puntuación como un trozo **aparte**
(definitivo, solo "."). El motor lo tomaba por una frase nueva y la traducía.

**Arreglo:** un trozo sin letras ni números no es una frase: si hay frase en curso se le pega (es
su punto final), y si no, se descarta; tampoco se traduce nada que no tenga letras, y se quitan
los signos sueltos del principio. **Diagnóstico:** cada resultado del analizador sale en la
consola: `[Traductor] SpeechAnalyzer: DEFINITIVO/provisional [inicio +duración] "texto"`.

**Probarlo:** `git pull` (en la rama `speechanalyzer`) y Run. Repetir lo mismo (frase, luego
"Hello", y más frases). Si algo sale raro, pasar las líneas `[Traductor] SpeechAnalyzer:`.

### 2ª prueba (23/10/2026): mejor, pero a veces se pierde lo dicho tras una pausa o un "okay" al principio

**Causa probable:** tras la pausa se pedía al analizador `finalize(through: nil)` = dar por
definitivo **todo el audio** recibido. Si la persona ya había empezado a decir lo siguiente, esas
décimas aún no tenían texto (el analizador va un poco por detrás) y la palabra quedaba cortada.

**Arreglo:** se guarda dónde acaba en el audio lo último reconocido (`lastResultEnd`, de
`result.range`) y la pausa solo finaliza **hasta ahí**; lo nuevo sigue abierto y va a la frase
siguiente. Al suspender o terminar ("Responder", silencio largo) se sigue finalizando todo.

**Si sigue pasando:** pasar las líneas `[Traductor] SpeechAnalyzer:` de ese momento (se verá si el
"okay" llegó como provisional y desapareció en el definitivo). Siguiente palanca: quitar
`.fastResults` (más preciso con palabras cortas, a cambio de algo de retraso).

### 3ª prueba (23/10/2026): "I went to the store… and bought some milk" → solo traduce la 1ª parte

**Causa (confirmada: era sin auriculares):** no es del motor. Tras la pausa, "I went to the store"
se cierra y empieza a sonar "Fui a la tienda" **por el altavoz**; mientras suena, la protección
contra eco (`AudioEngineManager.isEchoGuardActive`) ignora el micro a propósito, y "and bought
some milk" se tira entero. Con auriculares no pasa (el micro no se ignora nunca).

**Pendiente (decidido aparcarlo, 23/10/2026).** Arreglo propuesto: en modo altavoz, no empezar a
decir la traducción mientras la persona siga hablando — el texto sale igual de rápido, pero la
voz espera ~1 s sin voz (la puerta de voz ya mide el volumen). Con auriculares, sin cambios.

**Hecho el 23/10/2026** — ver "No hablar encima" al final.

---

## Detectar idioma: responder hablando sin pulsar nada (rama `speechanalyzer`, 23/10/2026)

Opción del **menú lateral**, "Detectar idioma" (desactivada por defecto; se aplica al pulsar
Iniciar). Necesita `SpeechAnalyzerEngine` (iOS 26).

### Cómo funciona

- **Dos reconocedores a la vez, inglés y español, sobre el mismo audio** (un `SpeechAnalyzer` con
  dos `SpeechTranscriber`). Con `SFSpeechRecognizer` era imposible: solo un reconocimiento activo.
- **En cada frase gana el más seguro:** cada reconocedor da la confianza de sus palabras
  (`.transcriptionConfidence`); se compara la media (ponderada por letras) de lo que ha oído cada
  uno, y se traduce en ese sentido. Empate o sin datos → inglés.
- Si gana **inglés** (la otra persona): se traduce al español y suena como siempre.
- Si gana **español** (el usuario): se traduce al inglés y suena **por el altavoz** aunque haya
  auriculares, con el **micro en silencio** mientras suena (si no, se volvería a reconocer) — lo
  mismo que "Responder", pero sin botón (`SessionViewModel.playOutgoing/finishOutgoing`).
- En el chat, cada frase sale en su lado (lo dicho en español, como propio).
- "Responder" sigue funcionando igual.

### Cambios

- `SpeechAnalyzerEngine`: de un reconocedor a varios (`directions`, un `Lane` por idioma con su
  texto definitivo, provisional y confianza). Con uno solo funciona igual que antes.
- `TranslationEngineEvent.translatedText` y `.synthesizedAudio` llevan el sentido (`direction`).
- `EngineConfiguration.makeAutoDetectEngine()`, `autoDetectLanguageKey`, `isAutoDetectAvailable`.
- Consola: `[Traductor] SpeechAnalyzer en-US/es-ES: … conf 0.87 "…"` (cada resultado con su
  confianza) y `[Traductor] Detectar idioma: en-US 0.91 "…" | es-ES 0.42 "…" → englishToSpanish`
  (la decisión de cada frase).

### Riesgos

- **Compilación:** `run.transcriptionConfidence` (nombre del atributo de confianza) no se ha
  podido comprobar. Si falla, pasar el error.
- **Si los dos reconocedores no pueden ir en el mismo analizador**, saldrá un error al iniciar.
- **Precisión de la decisión:** con frases muy cortas ("OK", "Sí") puede equivocarse. Las líneas
  `Detectar idioma:` dicen por qué eligió cada frase.
- **Batería:** dos reconocedores = más CPU mientras se habla (en los silencios largos, nada).
- Sin auriculares sigue el problema del eco: lo que se diga mientras suena una traducción se pierde.

### Cómo probarlo

`git pull` en la rama `speechanalyzer` y Run (no hay archivos nuevos).
1. Menú lateral → **Detectar idioma** (sale "ON") → Iniciar.
2. Frase en inglés (o un vídeo) → se traduce al español como siempre.
3. Frase **en español**, sin pulsar nada → suena en inglés por el altavoz y sale a la derecha.
4. Alternar varias veces; probar frases cortas ("Okay", "Vale", "Thank you", "Gracias").
5. Con auriculares: el inglés tiene que sonar por el altavoz y el español por los auriculares.
6. Desactivarlo → Iniciar: funciona como antes.

### 1ª prueba de "Detectar idioma" (23/10/2026)

**Funciona:** al principio le cuesta un poco, luego detecta bien. Ajustes pedidos:
- **Lo dicho en español se quedaba a la izquierda** (como frase en vivo de la otra persona) hasta
  decir otra cosa, aunque la traducción salía bien a la derecha. Causa: la frase en vivo solo se
  escondía si coincidía con la última frase **de la otra persona**, y siempre se pintaba a la
  izquierda. Arreglo: al llegar una traducción, si la frase en vivo es esa misma, se borra
  (`SessionViewModel`); y la frase en vivo se pinta del lado de su idioma (evento nuevo
  `liveLanguage`, que el motor manda al cambiar el idioma ganador).
- **Sin botón "Mantén para responder" con "Detectar idioma" activado** (sobra). En conversación
  manda cómo empezó; sin conversación, el ajuste del menú.
- **Más idiomas en el futuro:** apuntado en `docs/ROADMAP.md` (dónde está hoy el par fijo).

**Pendiente de mirar:** que "al principio le cuesta". Si se quiere afinar, pasar las líneas
`[Traductor] Detectar idioma:` de las primeras frases (con qué confianza elige cada lado).

**Probarlo:** `git pull` (rama `speechanalyzer`) y Run. Con "Detectar idioma" activado: no hay
botón de responder; al hablar en español, la frase en vivo sale a la derecha y desaparece al
traducirse. Desactivado: vuelve el botón.

### 2ª prueba de "Detectar idioma" (23/10/2026): elige mal a veces y parte frases

**Síntomas (captura del usuario):** "Thanks for asking" → "Thanks For Us" a la **derecha** (como
si fuera español); "It's working well" → "It's working" a la derecha + "Well?" a la izquierda.

**Causas:**
1. **Solo la confianza no basta:** el reconocedor de español, al oír inglés, escribe palabras en
   inglés con mucha seguridad, y ganaba.
2. **Frases partidas:** al cerrar una frase con el ganador, el otro reconocedor seguía con su
   versión de ese mismo audio y la soltaba después como frase nueva.

**Arreglos (`SpeechAnalyzerEngine`):**
1. **Puntuación = idioma del texto (60 %) + confianza (40 %).** El idioma lo da el detector del
   iPhone (`NaturalLanguage`, `NLLanguageRecognizer`, sin red ni coste), limitado a los idiomas de
   la conversación: si el reconocedor de español escribe "Thanks for us", ese texto es inglés y
   pierde. Genérico para más idiomas (`TranslationDirection.spokenLanguage`).
2. **Momento de cada palabra en el audio** (`.audioTimeRange`): al cerrar una frase se apunta hasta
   dónde llega (`committedThrough`); lo que cualquier reconocedor entregue después sobre ese audio
   se quita (por palabras: si un resultado mezcla lo viejo y lo nuevo, solo sale lo viejo).
   Consola: `se descartan N trozos de una frase ya cerrada`.
- La línea `Detectar idioma:` ahora da, por idioma: `idioma 0.xx conf 0.xx = puntuación`.

**Probarlo:** `git pull` (rama `speechanalyzer`) y Run. Repetir la conversación de la captura
("Thanks for asking", "It's working well", frases cortas en los dos idiomas). Si elige mal, pasar
las líneas `[Traductor] Detectar idioma:`.

### 3ª prueba de "Detectar idioma" (23/10/2026): "Thanks for ask" → "Thanks For Us" en español, a veces

Sin la consola, dos causas posibles; se cubren las dos:
1. **El reconocedor de inglés llega tarde:** si al cerrar la frase aún no ha dado texto, el de
   español gana sin competir. Ahora, si algún reconocedor no ha dicho nada, se le espera **una
   vez 0,6 s** antes de decidir (`waitedForSilentLanes`).
2. **El texto ganador está en otro idioma:** si el detector de idioma está seguro (> 80 %, con al
   menos 2 palabras) de que lo escrito es de otro idioma de la conversación, se traduce como ese
   (`writtenLanguage`). "Thanks For Us" → inglés → a la izquierda, al español. Consola: `el texto
   está en en → se traduce como englishToSpanish`.

**Si sigue fallando:** pasar las líneas `[Traductor] Detectar idioma:` y `SpeechAnalyzer en-US/es-ES`
de esa frase — sin ellas ya no se puede afinar más a ciegas.

### 4ª prueba de "Detectar idioma" (23/10/2026): bien; "Detalles técnicos" solo medía el inglés

**Confirmado:** "Thanks for ask" ya sale en inglés y va bien.

**"Detalles técnicos" solo con lo de la otra persona:** lo dicho por el usuario (en español, con
"Detectar idioma" o con Responder) suena por otro camino (`playOutgoing`, `handleReply`), que no
medía ni el retraso percibido ni la salida de audio; y las etapas de Responder se ignoraban a
propósito. **Arreglo:** `enqueueMeasured` (un solo sitio que pone a sonar y mide el primer trozo
de cada frase) para los tres caminos, y las etapas de Responder también van al panel. El panel
mezcla los dos sentidos (el retraso medio es de todas las frases).

## No hablar encima: la voz de la traducción espera a que se deje de hablar (rama `speechanalyzer`, 23/10/2026)

**Problema:** sin auriculares, mientras suena una traducción el micro se ignora (protección
contra eco), y lo que se diga en ese rato se pierde ("I went to the store… and bought some milk"
→ solo la 1ª parte). Con "Detectar idioma" es más fácil que pase: el inglés y el español suenan
por el altavoz, y mientras suena el inglés (lo que dice el usuario) el micro está en silencio
**también con auriculares**.

**Arreglo:** el texto sale igual de rápido, pero la voz se retiene mientras alguien siga hablando.
- `VoiceActivityGate` anota cuándo oyó voz por última vez (`heardVoice(within:)`; dos búferes
  seguidos por encima del ruido, como al abrir la puerta). `isSpeaking` no sirve: tarda 4 s.
- `SessionViewModel.playOrHold`: si se ha oído voz hace menos de **1 s** (`holdSilence`), la voz
  se guarda; cada 100 ms se mira y, tras 1 s de silencio, suena todo lo retenido en orden. Tope
  de **8 s** (`maxHold`): si alguien habla sin parar, suena igual.
- Solo retiene si el micro se iba a perder: lo de la otra persona solo **sin auriculares**; lo
  del usuario con "Detectar idioma", siempre. Responder no cambia (ya se suelta el botón al
  acabar). Si ya está sonando algo, no se retiene (el micro ya está ignorado; solo dejaría hueco).
- Pausa/Detener tiran lo retenido.
- "Detalles técnicos": la espera cuenta en el retraso percibido (es lo que se nota), no en
  "Cola + salida de audio".

**Límite:** lo que se diga **una vez empezada** a sonar la traducción se sigue perdiendo sin
auriculares. Solo se evita empezar a hablar encima. Una pausa de más de 1 s a mitad de frase
deja sonar la 1ª parte; si pasa a menudo, subir `holdSilence` (a cambio de más retraso).

**Cómo probarlo:** sin auriculares, "I went to the store…" (pausa corta) "…and bought some milk".
Tiene que salir el texto de la 1ª parte enseguida y sonar las dos al final. Consola:
`[Traductor] Voz retenida: alguien sigue hablando` y `Voz retenida: suena tras X seconds`.

## 8b. Pantalla de bloqueo, Dynamic Island y Centro de Control (rama `speechanalyzer`, 23/10/2026)

**Objetivo:** usar el traductor sin desbloquear el móvil ni abrir la app.

### Qué se ha hecho

- **Extensión de widgets nueva** (`TranslatorApp/Widgets/`, objetivo `TranslatorWidgets` en
  `project.yml`, incrustada en la app). Comparte con la app `Sources/Shared/`.
- **Live Activity** (`Widgets/TranslationLiveActivity.swift`): en la pantalla de bloqueo y en la
  Dynamic Island se ve si escucha o está en pausa, cuánto dura la conversación, la última frase
  traducida (original pequeño + traducción grande; "Tú:" si la dijo el usuario) y los botones:
  - **Pausa** y **Detener**: funcionan **sin abrir la app** (`LiveActivityIntent`, se ejecutan en
    la app en segundo plano). Detener guarda la conversación como el botón de la app.
  - **Reanudar**: abre la app (pide desbloquear). iOS no deja volver a grabar el micrófono desde
    segundo plano, y la pausa lo libera.
- **`LiveActivityController`** (app): la crea al empezar a escuchar (Iniciar, Responder o un
  atajo; tiene que ser con la app delante), la cambia con la pausa y con cada **frase ya
  traducida** (no con cada palabra: cada cambio despierta la pantalla de bloqueo) y la quita al
  Detener o si hay un error. La sigue desde `SessionViewModel.state` (`didSet`). Al abrir la app
  sin sesión se quita cualquiera que hubiera quedado de una sesión cerrada de golpe.
- **Botón del Centro de Control** (`Widgets/TranslationControl.swift`, `ControlWidget`, iOS 18):
  "Traducir", lanza el mismo `ToggleTranslationIntent` que Siri y el botón de Acción (abre la app
  e inicia o detiene). También se puede poner en la pantalla de bloqueo, en lugar de la linterna
  o la cámara. Es un botón, no un interruptor que muestre si está escuchando: para eso el control
  tendría que leer el estado de la app (App Group), que quizá no se pueda con la cuenta gratuita.
- **`AppCommands`** (ahora en `Shared/TranslationIntents.swift`, con todos los intents): antes
  `ContentView` vigilaba un contador con `.onChange`; ahora registra un `handler` y se le llama
  directamente, porque Pausa/Detener llegan con la app en segundo plano (SwiftUI puede no
  redibujar). Si la orden llega antes de que exista la pantalla (app abierta en frío), se guarda
  y se atiende al registrar el handler (como antes).
- `NSSupportsLiveActivities` en el Info.plist de la app (archivo + `INFOPLIST_KEY_*`).

**No cubre el modo de dos iPhones** (tiene su propia sesión, `TwoPhoneSession`).

### Riesgos

- **Firma con la cuenta gratuita:** la extensión es un App ID más
  (`com.example.traductor.widgets`). Hay que elegir el Team también en ese objetivo.
- **Reanudar desde la Live Activity:** un intent con `openAppWhenRun` en un botón de widget debería
  abrir la app y ejecutarse en ella. Si solo abre la app sin reanudar, se pulsa la pausa dentro.
- Sin compilar (el servidor no tiene Xcode): lo más probable son avisos/errores de concurrencia
  de Swift 6 en los tipos compartidos.

### Cómo probarlo

**Hay archivos y un objetivo nuevos: hay que regenerar el proyecto:**

```bash
git pull
cd TranslatorApp && rm -rf TranslatorApp.xcodeproj && xcodegen generate
```

1. En Xcode, objetivo **TranslatorWidgets** → Signing & Capabilities → **Team**: tu Apple ID
   (el mismo que la app). Run sobre el objetivo **TranslatorApp**.
2. **Live Activity:** Iniciar y bloquear el iPhone. Debe salir "Escuchando", el contador y, tras
   la primera frase, la traducción. Pausa → "En pausa"; Detener → desaparece y la conversación
   queda guardada.
3. **Dynamic Island:** con la app en segundo plano, a la izquierda la onda (verde/naranja) y a la
   derecha el contador. Mantener pulsada → frase y botones.
4. **Reanudar:** en pausa, "Reanudar" en la pantalla de bloqueo → pide desbloquear, abre la app y
   vuelve a escuchar.
5. **Centro de Control:** abrirlo → mantener pulsado un hueco → "Añadir un control" → buscar
   "Traductor" → "Traducir". Tocarlo: abre la app y empieza a escuchar; otra vez: se detiene.
6. Si no sale la Live Activity: Ajustes → Traductor → Live Activities activado.

### 1ª prueba de 8b (23/10/2026): desde el Centro de Control traduce (se oye) pero no sale ningún texto

**Causa:** `ContentView.init()` creaba su propio `SessionViewModel` (y los almacenes). Al abrir la
app desde el control, iOS puede crear la pantalla dos veces: la primera recogía "iniciar" y se
quedaba traduciendo por detrás, y la que se ve tenía una sesión vacía. Con los atajos en frío
(botón de Acción, Siri) podía pasar lo mismo.

**Arreglo:** `AppModel.shared` (`App/AppModel.swift`) tiene la sesión, las conversaciones, el
glosario y el repaso, uno solo para toda la app; cualquier pantalla muestra esos. La limpieza de
Live Activities huérfanas pasa a `AppModel` (una vez al arrancar, solo las que ya había): desde
`ContentView`, una segunda pantalla podía cerrar la que acababa de crear la primera.

### 2ª prueba de 8b (23/10/2026): abierta desde el Centro de Control, traducir tarda 8 s o falla

**Causa:** con `AppModel` las dos pantallas ya comparten la sesión, pero cada una seguía teniendo
su vista oculta de traducción (`TranslationSessionHost`), y las dos drenaban el mismo flujo de
`TranslationBridge`: las frases que le tocaban a la pantalla que no se ve no se traducían, y a los
8 s saltaba el tiempo máximo ("no se ha podido traducir").

**Arreglo:** `TranslationBridge.attach()`: solo traduce la última vista que se ha enganchado; la
anterior deja de recibir frases (consola: `deja de traducir: la ha relevado otra`). Lo que llegue
sin ninguna enganchada espera a la siguiente.

**Ojo al probar:** en Xcode el esquema tiene que ser **TranslatorApp**, no TranslatorWidgets (con
ese, la consola es la de la extensión y no salen las líneas `[Traductor]`).

### Iniciar sin abrir la app (23/10/2026)

**Petición:** al tocar el botón del Centro de Control (o el de la pantalla de bloqueo), que empiece
la conversación en segundo plano, sin abrir la app.

**Cómo:**
- `ToggleTranslationIntent` y `ResumeTranslationIntent` pasan a ser **`AudioRecordingIntent`**
  (iOS 18, lo que usa Notas de Voz): iOS deja empezar a grabar el micrófono en segundo plano si
  la app muestra una Live Activity mientras graba (ya la crea `LiveActivityController` al pasar
  a "escuchando", dentro del mismo `perform()`). Sin `openAppWhenRun`. Vale también para Siri,
  Atajos, el botón de Acción y "Reanudar" en la pantalla de bloqueo (ya no pide desbloquear).
- `AppModel` se crea al arrancar la app (`TranslatorApp.init`) y es quien registra el handler de
  `AppCommands`: arrancada en segundo plano puede no haber ninguna pantalla.
- **Traducción sin pantalla:** el framework Translation solo daba sesiones a través de una vista
  SwiftUI (`.translationTask`). En iOS 26 existe `TranslationSession(installedSource:target:)`:
  si no hay ninguna vista enganchada, `TranslationBridge` traduce con una sesión propia
  (consola: `Traducción sin pantalla`). Al abrir la app, la vista toma el relevo. En iOS 18 la
  frase esperaría a abrir la app (el motor de "Detectar idioma" ya exige iOS 26).

**Riesgos:** si iOS no deja crear la Live Activity en segundo plano, cortaría la grabación; y la
sesión de traducción sin pantalla solo funciona con los idiomas ya descargados (lo están).

**Cómo probarlo:** app cerrada del todo. Tocar "Traducir" en el Centro de Control: no se abre la
app, sale la Live Activity y el punto naranja del micro. Hablar en inglés: suena en español y
la frase sale en la Live Activity. Pausa/Reanudar/Detener desde la pantalla de bloqueo. Al abrir
la app después, la conversación está en pantalla.

### "Okay perfect" con "Detectar idioma" → "Okey perfecto" en español (23/10/2026)

Pendiente de la línea de consola `[Traductor] Detectar idioma: en-US idioma … conf … | es-ES …`
de esa frase: el reconocedor de español escribe "okey perfecto" (texto español de verdad), así que
el criterio del idioma del texto le da la razón. Sin los números no se puede afinar.

### 1ª prueba de "iniciar sin abrir la app" (23/10/2026): el botón del Centro de Control no empieza

Sin consola de la app (el esquema seguía en TranslatorWidgets). Causa probable: `perform()`
terminaba al instante y el audio se encendía después, en una tarea aparte; con la app en segundo
plano, iOS la puede dormir en cuanto acaba `perform()`, antes de escuchar. **Arreglo:** el
handler de `AppCommands` es `async` y `SessionViewModel.perform` espera al arranque
(`pipelineStart`) antes de volver. Consola: `Orden toggle recibida en <proceso>` (tiene que ser
`com.example.traductor`; si sale `.widgets`, el intent corre en la extensión y no en la app) y
`Orden toggle hecha → listening`.

**Ver la consola de la app arrancada desde el Centro de Control:** esquema TranslatorApp →
Product → Scheme → Edit Scheme → Run → Info → Launch: **"Wait for the executable to be
launched"**. Run (no abre la app; espera) y tocar el botón: Xcode se engancha al arrancar.

También pendientes de la consola: 1ª frase 2,6 s (media 1,2 s) y "I don't know" → "know" en
español con "Detectar idioma".

### 2ª prueba (23/10/2026): el botón no hace nada y Xcode ni se engancha

La app no llegaba a arrancar: el intent se ejecutaba en la extensión de widgets (allí no hay
handler, la orden se queda pendiente). **Arreglo:** `ToggleTranslationIntent` también es
`LiveActivityIntent`, como Pausa/Detener, que sí llegan a la app. Si siguiera sin arrancar: con el
esquema **TranslatorWidgets**, la consola de la extensión diría `Orden toggle recibida en
com.example.traductor.widgets`.

### 3ª prueba (23/10/2026): el botón no hace nada visible, pero al abrir la app hay un error

**Dato clave:** la orden **sí llega a la app** (arranca en segundo plano, intenta empezar y
falla). Después, al Iniciar a mano solo se reconocía la primera frase, y en la sesión siguiente
iba bien.

- **Solo la 1ª frase tras el error:** si el audio arrancaba pero el reconocedor fallaba
  (`engine.start()`), se marcaba el error y el audio con su micro seguía en marcha; al Iniciar se
  creaba otro encima. **Arreglo:** `tearDownPipeline()` al fallar cualquiera de los dos pasos y
  antes de cada arranque.
- **Por qué falla en segundo plano:** pendiente. El mensaje de error ahora dice el paso ("el
  audio" o "el reconocimiento de voz"), si la app estaba en segundo plano, y el error completo
  entre corchetes.

### 4ª prueba (23/10/2026): "No se pudo arrancar el audio (app en segundo plano): Session activation failed", código 560557684

**Causa:** 560557684 = `'!int'` = `AVAudioSession.ErrorCode.cannotInterruptOthers`. La sesión de
audio no era compartida (corta la música de otras apps), y iOS no deja activar una así con la
app en segundo plano. **Arreglo:** si `setActive(true)` falla con ese código, se reintenta con
`.mixWithOthers` (`AudioSessionConfigurator.mixesWithOthers`, hasta Detener/Pausa). Consola:
`Sesión de audio: en segundo plano no puede cortar otras apps → se comparte`. Efecto: si suena
música en otra app, sigue sonando (el reconocedor la oirá).

**"Thanks for ask" → "Thanks for us":** el reconocedor prefiere frases correctas en inglés
("thanks for asking"). Se puede añadir la expresión al Glosario (menú lateral), que ya se pasa al
reconocedor como pista (`AnalysisContext.contextualStrings`). La primera palabra perdida a veces:
pendiente de la consola de un caso concreto.

## Estado al cierre del 23/10/2026

**La rama `speechanalyzer` pasa a `main`** (avance directo, `main` no tenía nada propio). Copia de
`main` de antes: rama `backup/antes-speechanalyzer-2026-10-23`. Funciona en el iPhone: motor
`SpeechAnalyzer`, Detectar idioma, no hablar encima, Live Activity, Centro de Control sin abrir la
app. Retraso medio 1,2 s, peor 2,8 s (frase propia en español: probablemente la espera de 1 s de
"no hablar encima" + los 0,6 s de Detectar idioma; pendiente de una captura de "Detalles
técnicos" para confirmarlo y, si es eso, bajar la espera a 0,6 s solo para lo propio).

**Siguiente propuesto:** modo subtítulos (solo texto, sin voz); pruebas automáticas; medir la
batería con el motor nuevo. Pendientes de la consola de la app (esquema **TranslatorApp**):
"okay perfect" en Detectar idioma, 1ª frase lenta, voz más lenta con el iPhone bloqueado,
primera palabra perdida a veces.

## Modo "Solo subtítulos" (23/10/2026)

**Para qué:** reuniones, la tele, sitios donde no quieres que el iPhone hable. Solo texto.

**Qué hace:** interruptor "Solo subtítulos" en el menú lateral (`EngineConfiguration.subtitlesOnlyKey`),
que se aplica **al momento**, también a mitad de conversación. Con él:
- No suena nada automáticamente: ni lo de la otra persona ni lo propio con "Detectar idioma".
  **Responder sí suena** (mantenerlo es pedir que se oiga).
- Icono de subtítulos en la cabecera mientras está activado.
- Como no suena nada, el micro nunca se ignora (protección contra eco): no se pierde lo que se
  dice mientras "sonaría" la traducción.
- "Detalles técnicos": el retraso percibido es hasta que sale el texto (pausa hasta cerrar la
  frase + traducción).

**Cómo:** `SessionViewModel.isSubtitlesOnly` lee el ajuste en cada frase y descarta el audio
sintetizado (también el retenido por "no hablar encima"). La voz se sigue generando: el motor fija
`speaksTranslation` al crearse y no podría cambiar a mitad de conversación; sintetizar es lo más
barato del proceso. Si la batería lo pidiera, se haría mutable.

**Cómo probarlo:** activar en el menú → hablar en inglés: sale el texto y no suena nada. Desactivar
a mitad de conversación: la siguiente frase ya suena. Con "Detectar idioma", lo dicho en español
tampoco suena; con Responder, sí.

## Pruebas automáticas (23/10/2026)

**Para qué:** que los fallos de lógica salgan en Xcode (Cmd+U) y no en el iPhone del usuario. No
cubren lo que depende del hardware o de iOS (micrófono, sesión de audio en segundo plano, Live
Activity): eso sigue siendo prueba en el iPhone.

**Qué hay** (objetivo `TranslatorAppTests`, carpeta `TranslatorApp/Tests/`, Swift Testing):
- **Puerta de voz:** silencio no es voz; un golpe suelto no abre; reiniciar olvida la voz (no
  retener la traducción por el propio altavoz); el audio guardado + pre-escucha llega al
  reconocedor al estar listo; Responder deja pasar todo; dos iPhones ignora la voz lejana.
- **Órdenes (`AppCommands`):** la orden pendiente se atiende al registrarse; varias cuentan como
  la última; `send` espera a que la orden termine (el bug del Centro de Control).
- **Puente de traducción:** solo traduce la última vista enganchada (el bug de los 8 s).
- **Frases:** sentido original/traducción, corrección a mano, **lectura de conversaciones
  guardadas con versiones antiguas** (si fallara, se perdería todo el historial), guardar y leer.
- **Detalles técnicos:** media y peor caso.
- **Detectar idioma:** idioma del texto en frases claras; con una palabra no decide.

**Cómo:** durante las pruebas la app arranca sin pantalla ni sesión (`TranslatorApp.isRunningTests`).
`project.yml` define el esquema `TranslatorApp` con las pruebas; Xcode ya no crea solo el de
TranslatorWidgets. `SpeechAnalyzerEngine.writtenLanguage` pasa de `private` a interno para probarlo.

**Sin CI por ahora:** el repo es privado y en GitHub Actions los minutos de macOS cuentan x10
(~200 min/mes gratis). Si se quiere, se puede añadir un flujo que solo se lance a mano.

**Cómo ejecutarlas:** regenerar el proyecto (objetivo nuevo), destino un **simulador de iOS 26**
(p. ej. iPhone 17) y **Cmd+U**. Con el iPhone como destino también funcionan.

## Más idiomas: el de la otra persona a elegir (23/10/2026)

**Decisión del usuario:** él habla siempre **español**; lo que se elige es el idioma de la otra
persona, entre **todos los que soporte el iPhone**. Los dos idiomas libres (p. ej. inglés ↔ chino)
quizá en el futuro: ver "Idiomas libres (futuro)" más abajo, con el prompt preparado.

### Qué se ha hecho

- **`ForeignLanguage`** (`Engines/ForeignLanguage.swift`): el idioma de la otra persona
  (identificador del reconocedor, "en-US", "zh-CN"…), guardado en `UserDefaults`
  (`foreignLanguage`; vacío = inglés). Da el par para Translation (sin región, como el "en"
  probado; el chino con escritura: `zh-Hans`, o `zh-Hant` en Taiwán/Hong Kong/Macao), el idioma
  para el detector de "Detectar idioma", el nombre en español y una frase para precalentar la voz.
  **`available()`**: los idiomas que el iPhone sabe reconocer (`SpeechTranscriber` en iOS 26; si
  no, `SFSpeechRecognizer` sin conexión), traducir al español (`LanguageAvailability`) y decir
  en voz alta (hay alguna voz instalada).
- **`TranslationDirection`**: los casos pasan a `foreignToSpanish` / `spanishToForeign`
  (**mismos valores guardados**: `englishToSpanish` / `spanishToEnglish`, para leer las
  conversaciones y los mensajes de dos iPhones de antes). Todas sus propiedades salen de
  `ForeignLanguage.current`.
- **Voces:** una por idioma en caché (`OnDeviceEngine.voiceCache`), mejor de la misma región
  (para "zh-CN" no vale una voz de Hong Kong, que es cantonés).
- **Frases guardadas:** el campo `english` pasa a `foreign` (en disco sigue llamándose "english")
  y cada frase guarda su `language`; las antiguas, inglés. Pruebas de las dos cosas.
- **Cambiar de idioma solo con la conversación parada** (`reportLanguageChangeNeedsStop`): tocando
  "EN → ES" en la cabecera o "Idioma de la otra persona" en el menú → `LanguagePickerView` (lista
  con buscador). Las vistas ocultas de traducción se recrean con el idioma nuevo (`.id`).
- **`TranslationBridge.translate(_:direction:language:)`**: traducir con un idioma que no es el
  elegido (corregir una frase de una conversación en otro idioma; el Repaso, que es en inglés).
  En iOS 26, con una sesión propia; en iOS 18 avisa de que hay que elegir ese idioma.
- **Chino/japonés:** "Detectar idioma" cuenta palabras con `NLTokenizer` (no hay espacios) y el
  corte de frases reconoce `。？！`.
- Asistente de conversaciones, editar frase, dos iPhones, Responder, cabecera y pie: con el
  nombre del idioma. **Dos iPhones**: los dos con el mismo idioma elegido.

### Qué NO cambia (de momento)

- *(Superado el 24/10/2026: el Repaso ya tiene una sección por idioma, ver "Repaso por idiomas".)*
  **Repaso ("Aprende inglés")** sigue siendo solo inglés: "Guardar para repasar" solo aparece en
  frases en inglés, y el repaso usa siempre reconocedor y voz en inglés. Generalizarlo (practicar
  chino, etc.) necesita su reconocedor, su voz y otras instrucciones para Apple Intelligence.
- La comparación de palabras del repaso hablado y "Guardar una parte" cortan por espacios (solo
  inglés, no afecta).

### Riesgos

- Sin compilar. Los nombres de idioma vienen del sistema; algún idioma puede salir en la lista y
  fallar al usarlo (modelo de voz o traducción que no se descarga): el error lo dirá.
- La primera vez con un idioma: descarga del modelo de reconocimiento (la app lo pide sola) y de
  la traducción (aviso del sistema).

### Cómo probarlo

`git pull` y **regenerar el proyecto** (archivos nuevos). Tocar "EN → ES" → elegir p. ej.
"Chino (China continental)" → Iniciar. Que alguien hable en chino (o un vídeo): texto en chino y
traducción al español; Responder: tu español sale en chino. Volver a inglés: todo como antes, y
las conversaciones guardadas de antes siguen ahí.

## Idiomas libres (futuro)

> **HECHO el 01/11/2026** — ver "Idiomas libres: los dos idiomas a elegir" al final. El prompt de
> abajo queda como historia.

Hoy el usuario habla siempre español y solo se elige el idioma de la otra persona. Si algún día
se quiere cualquier par (inglés ↔ chino, francés ↔ alemán…), este sería el plan:

```text
En la app Traductor Tiempo Real (repo Raulman08/Traductor-Tiempo-Real, rama main), quiero que
los DOS idiomas de la conversación sean libres: el mío ya no es siempre español.

Contexto: hoy el usuario habla siempre español y solo se elige el idioma de la otra persona
(`ForeignLanguage`, guardado en UserDefaults "foreignLanguage"). `TranslationDirection` tiene
dos casos, `foreignToSpanish` y `spanishToForeign` (en disco: "englishToSpanish" y
"spanishToEnglish"), y saca todo de `ForeignLanguage.current` con el español escrito a mano.
`ConversationExchange` guarda `foreign` (en disco "english"), `spanish` y `language` (el
extranjero). Lee docs/MEJORAS.md, "Más idiomas: el de la otra persona a elegir", antes de
empezar, y revisa el código actual: puede haber cambiado desde que se escribió esto.

Qué quiero:
1. Un ajuste "Mi idioma" además del de la otra persona (por defecto español), con el mismo
   selector (`LanguagePickerView`) y la misma lista (`ForeignLanguage.available()`, que hoy
   filtra por "se puede traducir AL ESPAÑOL": tiene que pasar a "entre los dos elegidos").
2. Generalizar `TranslationDirection` (otherToMine / mineToOther) y todo lo que hoy asume
   español: `spokenLanguage`, `translationSource/Target`, `voiceLocaleIdentifier`, las frases de
   precalentamiento, "Detectar idioma", Responder, dos iPhones, el asistente de Apple
   Intelligence (instrucciones en el idioma del usuario) y los textos de la pantalla.
3. `ConversationExchange`: guardar los dos idiomas; las frases antiguas sin ellos son
   inglés ↔ español, y las del 23/10/2026 en adelante "language" ↔ español. NO romper la
   lectura de conversaciones guardadas (hay pruebas en Tests/ModelTests.swift: amplíalas).
4. El Repaso: decidir con el usuario si se generaliza (practicar el idioma de la otra persona).
5. Mantener: cambiar de idioma solo con la conversación parada; pruebas al día (Cmd+U);
   docs/MEJORAS.md con qué se ha hecho, riesgos y cómo probarlo; commit y push a main.
```

## Repaso por idiomas (24/10/2026)

**Petición del usuario:** en Aprender, una sección por cada idioma: lo que se guarda en inglés va
a "Inglés", lo de chino a "Chino", y así con cada idioma; la sección se crea sola.

### Qué se ha hecho

- **`StudyCard`**: el campo `english` pasa a `foreign` (en disco sigue "english") y guarda su
  idioma (`language`; las de antes, inglés). **`StudyStore.sections`**: una por idioma (sin región:
  inglés de EE. UU. y británico juntos), ordenadas por nombre; `addManual` con idioma.
- **Pantalla Repaso**: lista de idiomas (frases y cuántas tocan hoy) → cada uno abre lo que antes
  era toda la pantalla (Repasar N frases, lista, borrar, + para ese idioma). El + de la pantalla
  general deja elegir el idioma (los del Repaso, el de la conversación y el inglés).
- **Cada frase en su idioma**: "Guardar para repasar" y "Guardar una parte…" vuelven a salir en
  cualquier idioma; el repaso hablado escucha con el reconocedor de ese idioma (en el iPhone si se
  puede; si no, con internet antes que no poder practicar), "Escuchar" usa su voz, y la
  traducción automática del significado, ese par.
- **Chino, japonés…** (`ForeignLanguage.usesSpaces`, `words(in:)`): partir en palabras con el
  separador del sistema, unir sin espacios, y comparar lo dicho **carácter a carácter** (el
  reconocedor puede partir las palabras de otra forma). Contracciones y números en palabras, solo
  en inglés.
- **Explicación con IA**: "profesor de <idioma>"; en chino pide pinyin con tonos, en japonés
  rōmaji/kana, y transcripción latina en coreano, ruso, árabe, griego, hindi, tailandés…
- Pruebas (`Tests/StudyTests.swift`): leer las frases de antes (van a Inglés), guardar con
  idioma, contracciones en inglés y comparación en chino.

### Cómo probarlo

Regenerar no hace falta si ya se regeneró con "Más idiomas" (solo hay un archivo de pruebas
nuevo: sí hace falta para que entre en las pruebas). Abrir Repaso: tiene que salir "Inglés" con
las frases de siempre. Elegir chino, guardar una frase del chat → aparece la sección "Chino";
repasarla diciéndola en chino.

## Descargar idiomas desde la app (24/10/2026)

**Problema (japonés):** al elegir un idioma sin descargar salía "Descargando…" sin progreso, y la
traducción no se descargaba nunca: había que ir a Ajustes → Traducir a mano. Causa: la traducción
solo se descarga con el aviso del sistema (`prepareTranslation()`), que necesita una pantalla
visible, y la app solo traducía desde una vista oculta de 0×0 (y nunca lo pedía, para que el
aviso no saliera al abrir la app).

**Arreglo:**
- **Selector de idioma:** marca "Sin descargar" en los que falta algo. Al elegir uno así, abre
  **`LanguageSetupView`** en vez de cerrarse.
- **`LanguageSetupView`** empieza sola las dos descargas:
  - **Reconocimiento de voz** (iOS 26): `AssetInventory.assetInstallationRequest` con **barra de
    progreso** (`request.progress`).
  - **Traducción**: `.translationTask` + `prepareTranslation()` en esa pantalla, visible → sale el
    aviso del sistema. Sin porcentaje (Apple no lo da): "Descargando…" y comprueba cada 2 s
    (`LanguageAvailability`) hasta que está, también si se descarga desde Ajustes.
  - Siempre dice dónde descargarlo a mano: **Ajustes → Apps → Traducir → Idiomas descargados**.
  - "Listo" cuando está todo; si no, "Usar aunque no esté descargado".
- **Al pulsar Iniciar** con el idioma sin descargar del todo: aviso con dónde descargarlo (no
  impide empezar).
- `ForeignLanguage.isTranslationInstalled()`, `isSpeechModelInstalled()`, `isReady()`.

**Cómo probarlo:** elegir un idioma sin descargar (p. ej. japonés) → se abre la pantalla: barra
del reconocimiento y aviso del sistema para la traducción → aceptar → al terminar, las dos en
verde → Listo. Si el aviso no sale, descargarlo en Ajustes y volver: se pone en verde solo.

### 1ª prueba (24/10/2026, chino): "Too many allocated locales, 5 maximum"

iOS deja a cada app **5 idiomas de reconocimiento reservados** (`AssetInventory`); tras probar
varios, el chino no cabía. **Arreglo:** `ForeignLanguage.makeRoomForSpeechModels(keeping:)`
libera, antes de descargar (en `LanguageSetupView` y en el motor), solo los justos de los que no
hacen falta: nunca el español ni el que se va a usar, y el inglés el último. Consola:
`Reconocimiento de voz: liberado <idioma>`. Uno liberado se vuelve a descargar si se elige.

La traducción se quedaba en "Descargando…": si el aviso del sistema falla o se cancela, ahora dice
que no se ha podido y remite a Ajustes (y sigue comprobando: si se descarga allí, se pone en verde).

### 2ª prueba (25/10/2026): al abrir la app sale dos veces un menú con los idiomas y se cierra solo

Con ZH → ES y el chino sin descargar. **Causa:** las dos vistas ocultas de traducción (una por
sentido) montaban `.translationTask` aunque el par no estuviera descargado, y el sistema sacaba su
aviso de descarga, una vez por sentido; al ser invisibles, se cerraba solo. **Arreglo:**
`TranslationSessionHost` solo monta la sesión con el par descargado (`LanguageAvailability`); si
falta, lo comprueba cada 3 s y al volver a la app, y se engancha en cuanto está. La descarga se
hace en `LanguageSetupView` o en Ajustes. En iOS 26, mientras tanto, traduce la sesión propia del
puente si el par llega a estar (`translateDirectly`).

## Después de la app del iPhone: app de Mac (decidido 25/10/2026)

En cuanto se dé por terminada la app del iPhone, el siguiente proyecto es la **app de Mac para
traducir llamadas de Discord en tiempo real** (oír a la otra persona traducida y que te oiga
traducido, con un micrófono virtual). Plan, coste y lo que no se puede (llamadas del iPhone) en
docs/ROADMAP.md, "Traducir llamadas en tiempo real".

## Repaso: seleccionar varias frases y eliminarlas (26/10/2026)

**Confirmado por el usuario:** compila todo lo de idiomas y Repaso por idiomas (Cmd+U).

**Petición:** como en Conversaciones guardadas, seleccionar varias frases del Repaso y borrarlas a
la vez. **Hecho** en la sección de cada idioma (`StudyLanguageView`): botón "Seleccionar" arriba
(el + se esconde mientras), casillas en cada frase, abajo "Seleccionar todo / Deseleccionar todo"
y "Eliminar (N)" con confirmación ("Se pierde también su progreso de repaso"). Mientras se
selecciona no se puede empezar el repaso. `StudyStore.delete(_ ids:)` borra y guarda una sola vez.
Deslizar para borrar una sigue funcionando.

## Batería alta sin traducir, guardando frases en el Repaso (26/10/2026)

**Dato (Xcode, Energy Report):** impacto "High", CPU 63 % y GPU 29 % de media en un minuto
usando el Repaso, sin traducir; en el momento de la captura, CPU 0 %. Consola: "glassEffect() tried
to update multiple times per frame" (Liquid Glass de iOS 26 en barras y botones, no hay
`glassEffect` propio) y "Conversion error!" (geometría durante las transiciones de hojas).

**Qué es normal:** la media es del rato de uso; al guardar una palabra o una parte, se traduce el
significado y se pide la **explicación a Apple Intelligence** en el iPhone (modelo en local: GPU/CPU
unos segundos por frase). Y una compilación Debug con el depurador gasta más que la app normal.

**Qué se ha corregido:**
- **Comprobación cada 3 s** de si el idioma estaba descargado (las dos vistas ocultas de traducción,
  desde el 25/10, sin parar mientras faltaba un idioma) → ahora solo al abrir, al volver a la app y
  cuando `LanguageSetupView` avisa de que terminó (`ForeignLanguage.translationDownloaded`).
- **Cursor parpadeante** que podía quedarse tras Detener a media frase (redibujo 2 veces/s sin fin)
  → solo mientras se escucha.

**Si se quiere ahorrar más:** la explicación con IA podría pedirse solo al tocar "Explicar con IA"
en vez de al guardar (decisión del usuario). Para medir de verdad: compilación Release sin
depurador, o Ajustes → Batería tras la conversación larga.

**Decidido (26/10/2026):** la explicación con IA ya **no se pide al guardar** ("Añadir palabra" y
"Guardar una parte…"); solo al tocar **"Explicar con IA"** en la frase. Al pedirla, se le pasa la
frase completa si es una parte (antes solo se hacía al guardar), para explicar el sentido que tiene
ahí.

**Bug (26/10/2026):** tras añadir "Seleccionar", tocar una frase del Repaso no la abría (no se podía
ver la explicación ni la pronunciación antes de repasar). La lista tiene selección por `UUID` y el
enlace también navegaba con el `UUID` de la frase: iOS lo tomaba como selección. **Arreglo:** se
navega con un tipo propio (`StudyCardLink`), como Conversaciones con la conversación entera.

**Cambio (26/10/2026):** en "Añadir palabra" desde la pantalla general del Repaso, el selector de
idioma ofrece **todos los que soporta el iPhone** (`ForeignLanguage.available()`, uno por idioma,
en su propia pantalla), no solo los que ya tenían frases: se puede añadir la primera en italiano y
se crea su sección. Si la traducción de ese idioma no está descargada, el significado no se
traduce solo (en iOS 26 se usa una sesión propia, que necesita el idioma descargado): hay que
escribirlo, o descargar el idioma.

**Cambio (26/10/2026):** "Explicar con IA" explicaba también la traducción al español. El usuario
solo quiere la frase en el idioma que aprende (el español es su idioma). Instrucciones y prompts
(`ConversationAssistant.explain`): la traducción va "solo como referencia, no la expliques", y se
pide explicar únicamente el texto en ese idioma. Las explicaciones ya guardadas no cambian: "Volver
a explicar" las regenera.

## "Explicar con IA" palabra a palabra y con formato (26/10/2026)

**Petición:** que cada palabra explicada lleve su traducción ("Hello (Hola) — …", "How (cómo) —
…") y un formato más bonito: salía texto con asteriscos de Markdown ("**Hello**: Saludo…").

**Hecho:** generación guiada de Foundation Models (`@Generable`, `StudyExplanation` en
`App/StudyExplanation.swift`): Apple Intelligence devuelve una lista de palabras/expresiones en
orden, cada una con `text`, `translation` (al español en esa frase), `explanation` y, en idiomas
sin alfabeto latino, `romanization` (pinyin, rōmaji…); más `pronunciation` y, si es una palabra
suelta, `example`. Se guarda como JSON en `StudyCard.explanation`. **`StudyExplanationView`** lo
dibuja: palabra en negrita, traducción al lado en color, explicación debajo en gris, y
"Pronunciación"/"Ejemplo" en recuadros. Las explicaciones antiguas (texto) se ven con el Markdown
interpretado (sin asteriscos); "Volver a explicar" las pasa al formato nuevo. Pruebas en
`Tests/StudyTests.swift`.

**Ajustes (26/10/2026), tras verlo en el iPhone:**
- **Pronunciación:** el consejo general era confuso (el modelo pequeño repetía palabras e inventaba
  una "r" final). Ahora, en **cada palabra**, `sounds`: cómo suena con letras del español, sílabas
  con guiones y la fuerte en mayúsculas ("je-LOU"), junto a la transcripción si la hay; y un
  **altavoz por palabra** para oírla de verdad. El campo general `pronunciation` desaparece (las
  explicaciones guardadas con él se siguen leyendo; prueba en `StudyTests`).
- **Añadir palabra dictándola:** botón de micrófono junto al campo (pulsar, decirla, pulsar ⏹): el
  reconocedor del idioma elegido (`SpeechPractice`) la escribe en el campo, en vivo, para
  revisarla antes de guardar.

## Traducción lenta con "Detectar idioma": media 6,4 s, peor 8,9 s (26/10/2026)

Tardaba en las dos lenguas. Muy cerca del **tope de 8 s** de "no hablar encima" (`maxHold`): con
ruido de fondo, la tele o un vídeo, la puerta de voz casi nunca oye 1 s de silencio y la voz
esperaba casi siempre el máximo. **Cambio:** `maxHold` 8 s → **2 s**. **Pendiente de confirmar**
con "Detalles técnicos" (fila "Espera a que se deje de hablar") tras una frase lenta; si no era
eso, mirar la fila que salga alta.

**IA del Repaso:** traducía palabras sin el sentido de la frase ("are" → "son" en "how are you") y
la pronunciación a veces mal ("how" → "OY"). Guías con ejemplos (`are` → "estás" en esa frase;
how → JAU, are → ar, you → iu…) y que use la traducción de la frase entera para elegir. Es un
modelo pequeño en el iPhone: seguirá fallando alguna; el altavoz de cada palabra es lo fiable.

### 2ª prueba (26/10/2026): el texto sale rápido, la voz tarda (peor 3,1 s; antes 0,9 s)

Con `maxHold` a 2 s mejoró (8,9 → 3,1 s), pero seguía esperando sin motivo. **Causa de fondo:** la
señal de "alguien sigue hablando" era el **volumen** del micro (puerta de voz): ruido, tele o eco
contaban como voz. **Cambio:** la señal ahora es **el reconocedor escribiendo palabras nuevas
después de cerrar la frase** (`lastWordsAt`, solo resultados provisionales, más de 0,3 s después
de `phraseEndedAt`). Si la persona se calla al acabar, no se espera nada (como antes de "no hablar
encima"); si continúa, se espera hasta 0,6 s sin palabras nuevas, como mucho 2 s. El ruido no
escribe palabras. `VoiceActivityGate.heardVoice` queda sin uso aquí (sigue en las pruebas).

## La app se cuelga al pulsar Iniciar (26/10/2026)

**Síntoma:** al pulsar Iniciar se queda pillada; al salir, sigue usando el micro; al volver, pantalla
en negro. Es el hilo principal bloqueado (la app no muere, por eso conserva el micro).

**Sospechosos (de los cambios de idiomas, 23-24/10) y arreglo:**
1. **Voces:** con los `static let` de antes, Swift buscaba cada voz una sola vez y de una en una;
   con la caché por idioma, el precalentamiento (segundo plano) y el arranque (hilo principal)
   podían pedir a la vez `AVSpeechSynthesisVoice.speechVoices()`. Ahora `voiceSearch` (un
   `NSLock`): de una en una, y el segundo usa la ya encontrada.
2. **Traducción sin pantalla** (iOS 26): la `TranslationSession` se creaba dentro de un bloqueo y en
   el hilo de quien traducía (el principal). Ahora `translateDirectly` y
   `TranslationBridge.translate(_:direction:language:)` son `@concurrent` (fuera del hilo
   principal) y la sesión se crea fuera del bloqueo.

**Si vuelve a pasar — cómo ver dónde se queda:** con la app lanzada desde Xcode (esquema
TranslatorApp), cuando se cuelgue pulsar **⏸ (Pause)** en la barra de depuración de Xcode. En el
panel izquierdo (Debug navigator, icono de rayas) sale el **Thread 1** con la lista de funciones
donde está parado: captura de esa lista. Eso dice exactamente qué bloquea.

## "Detectar idioma": "very well, thanks for asking" → español (26/10/2026, con consola)

**Causa (confirmada en la consola):** el reconocedor de inglés escribía bien "Very well, thanks for
asking." en provisional, pero su **definitivo llegaba solo con signos** (`",..."`, con el rango
empezando más tarde) y borraba lo provisional: el inglés se quedaba vacío (`en-GB … ""`) y el
español ganaba sin competir ("Me da igual, Thanks for Asking"; otra vez "Very igual, Thanks for
Us."). Pasó en las tres frases tras la primera, todas después de sonar una traducción. Parece del
propio `SpeechTranscriber`.

**Arreglo:** si llega un definitivo sin palabras y había texto provisional, ese texto pasa a
definitivo (con su confianza y su final). Consola: `definitivo sin palabras, se conserva "…"`. Los
signos solo se pegan si el texto no acaba ya en uno.

**Otras cosas vistas en esa consola (sin tocar):**
- Todas las traducciones iban por la sesión propia del puente ("Traducción sin pantalla"): las
  vistas ocultas no se engancharon, aunque el inglés funciona sin conexión. La traducción iba
  rápida (49-437 ms). Ahora la consola dice qué devuelve `LanguageAvailability` para cada sentido
  (`Idiomas … (en → es): …`) para saber por qué.
- `Failed to update EAR context on worker: … "Invalid JIT profile"` al arrancar: el glosario
  (`AnalysisContext.contextualStrings`) parece no aplicarse con el motor nuevo. Pendiente.
- `Connection to translationd was interrupted` al final (probablemente al parar la app).

## Glosario con el motor nuevo + pronunciación de la IA (26/10/2026)

**Glosario:** con `SpeechAnalyzer` salía "Failed to update EAR context on worker: Invalid JIT
profile" (una vez por idioma) y parecía no aplicarse. El contexto se ponía después de
`prepareToAnalyze`; ahora se pone **antes** (en `makeAnalyzer`), sin `try?` (consola: `glosario
aplicado (N términos)` o `el glosario no se pudo aplicar: …`). Además, **red de seguridad** propia:
`GlossaryStore.corrected` al cerrar cada frase cambia palabras con mayúscula, de 4+ letras, a una
letra de diferencia de un término (dos si es largo): "Rahul" → "Raul". Pruebas en `ModelTests`.

**Pronunciación de la IA:** "I" → "EL". Más ejemplos de palabras cortas comunes (I → ai, you → iu,
the → de…) y "si no estás seguro, déjalo vacío: mejor vacío que mal". Sigue siendo el modelo
pequeño del iPhone; el altavoz de cada palabra es lo fiable. Si sigue fallando a menudo, quitar la
pronunciación escrita y dejar solo el altavoz.

## El aviso "Descarga necesaria" al abrir la app (26/10/2026, con captura)

Era el aviso del sistema "Traducir — Descarga necesaria: Español (España), Inglés (EE. UU.)", que
se abría y cerraba solo tres veces al abrir la app, aunque los idiomas estaban descargados (la
consola mostraba que las traducciones funcionaban sin conexión). **Causa:** la traducción de prueba
(precalentamiento) de las vistas ocultas `TranslationSessionHost`, que en cuanto `LanguageAvailability`
decía "installed" se enganchaban y traducían: el sistema sacaba el aviso sobre una vista invisible.

**Arreglo:** en **iOS 26 las vistas ocultas no se montan**: todo va por la sesión propia del puente
(`TranslationSession(installedSource:)`), que nunca saca avisos (si falta un idioma, falla; la
descarga se hace en `LanguageSetupView`). El precalentamiento pasa a esa sesión
(`TranslationBridge.prewarm()`, al iniciar), para que la 1ª frase no cargue el modelo. En iOS 18
sigue la vista oculta (no hay otra forma de traducir allí).

## Batería: pendiente de la conversación de 30 min (decidido 26/10/2026)

Xcode marca "High" de media mientras se usa (CPU ~65 %, GPU ~24 %; 2 % con la app quieta). Es
esperable en esta app (micro continuo + 2 reconocedores con "Detectar idioma" + traducción + voz,
todo en el iPhone), y el medidor de Xcode exagera (Debug, depurador, consola). **Decisión del
usuario:** no optimizar a ciegas; medir primero con una **conversación de ~30 min sin Xcode** y
mirar Ajustes → Batería (referencia razonable: 10-15 % por hora de conversación).

Si gasta de más, candidatos por orden:
1. Logs de consola solo en Debug (`#if DEBUG`): hoy se escribe cada resultado provisional.
2. Redibujar menos: el chat se actualiza con cada palabra provisional; limitar a ~10/s (probable
   origen de buena parte de la GPU).
3. Un solo reconocedor cuando no haga falta "Detectar idioma".

## "El chino no está descargado" al abrir, y al elegirlo sí lo está (27/10/2026)

`LanguageAvailability` no es fiable (ya se vio con el inglés: decía que no y traducía sin
conexión). **Arreglo:** `isTranslationInstalled()` en iOS 26, si dice que no, lo comprueba
traduciendo una palabra con una sesión `installedSource` (nunca saca avisos). Y
`isSpeechModelInstalled()` compara con el idioma tal como lo devuelve
`SpeechTranscriber.supportedLocale(equivalentTo:)` (y por idioma + región), no el texto "zh-CN" a
secas. Afecta al aviso al pulsar Iniciar, a "Sin descargar" del selector y a la pantalla de
descarga.

**Cambio (27/10/2026):** fuera la fila "Idioma de la otra persona" del menú lateral: sobraba, el
idioma se cambia tocando "EN → ES" en la cabecera (petición del usuario).

## Dos iPhones: cualquier idioma, y "no empieza la conversación" (27/10/2026)

**Idiomas:** antes "Yo hablo" era Español o el idioma de la cabecera, y los dos iPhones tenían que
tener el mismo elegido a mano. Ahora: **"Español" u "Otro idioma"** (este, con la lista completa,
`LanguagePickerView`, el mismo ajuste que "EN → ES"). Quien habla el otro idioma lo manda en el
`hello` (`PeerMessage.language`) y lo anuncia al buscar (`discoveryInfo["foreign"]`, la lista dice
"Habla chino"); el iPhone de quien habla español **lo adopta solo** (`adoptPeerLanguage`) y avisa
si no está descargado. Compatible con versiones de antes (campo opcional). Los dos "Otro idioma"
con idiomas distintos no se puede (haría falta "Idiomas libres"): sale el aviso de que los dos han
elegido lo mismo.

**"Al aceptar la conexión no empieza":** pendiente de saber qué pasa exactamente (¿se queda en
"Conectando…" o entra al chat y no reconoce?) y de la consola con el filtro `Dos iPhones` en los
dos iPhones. Los dos tienen que llevar la misma versión de la app. Desde el 22/10, que funcionaba,
lo que más ha cambiado por debajo es el motor de reconocimiento (`SpeechAnalyzer`).

### Dos iPhones (27/10/2026, 2ª): misma conversación al reconectar, y la conexión se corta

- **Continuar o empezar:** al volver a conectar con frases en pantalla, pregunta "Continuar la
  conversación" o "Empezar una nueva" (la anterior se guarda en el historial con el nombre de con
  quién era). Antes se seguía siempre, aunque se hubiera cambiado de idioma.
- **Se corta tras decir una frase y esperar unos segundos:** sin la consola todavía. Sospechoso
  encontrado: el iPhone que recibe una frase la ponía a sonar (`AudioEngineManager.enqueue`) desde
  el hilo del sintetizador, y `enqueue` cambia el `timePitch`, que solo puede tocarse desde el hilo
  principal; si eso cierra la app del otro, la conexión cae. Ahora va al hilo principal con una
  copia del búfer. Más registro: `Dos iPhones: enviando frase` / `recibido …`.
- **Si sigue:** consola de los DOS iPhones con el filtro `Dos iPhones`, y si la app del otro se
  cierra sola (vuelve a la pantalla de inicio) o se queda en "Buscando…".

### Dos iPhones (27/10/2026, 3ª, con consola): la conexión se pierde por debajo

No se cierra la app: "Se ha perdido la conexión". Consola: tras conectar y arrancar el motor,
`Failed to send a DTLS packet … sendmsg error: No route to host (65)` y el estado pasa a 0
(desconectado). Es el enlace directo de MultipeerConnectivity (wifi/Bluetooth entre los dos, sin
router) que se cae: interferencias, cambio de canal wifi, radio compartida con el audio. Desde la
app no se puede evitar del todo.

**Arreglo (que se note mucho menos):**
- **Reconexión automática** (`PeerLink`): tras un corte, los dos vuelven a anunciarse y buscarse;
  al reencontrarse, invita solo uno (el de nombre menor, `shouldReinvite`) y el otro acepta solo la
  invitación del mismo iPhone. La sesión sigue la misma conversación sin preguntar
  (`isReconnection`).
- **Frases pendientes** (`outbox`): lo que se dice durante el corte se envía al reconectar.
- Consola: `reconectando solo con …`, `vuelve a conectar, se acepta solo`, `enviadas N frases
  pendientes`.

**Si los cortes son muy frecuentes:** probar con los dos iPhones conectados a la misma wifi (o con
la wifi desactivada en los dos, solo Bluetooth + wifi encendida sin red), y como último recurso
`encryptionPreference: .optional` (los errores son de DTLS, el cifrado).

### Dos iPhones: si uno no tiene el idioma, traduce el otro (27/10/2026)

**Petición:** B habla alemán y A no lo tiene descargado: lo que dice A no se traducía. **Hecho:** si
la traducción falla en el iPhone que habla (`.failure(.translationFailed)`), manda su frase **sin
traducir** (`phrase` sin `translation`, con el último texto reconocido `lastFinalText`); el otro
iPhone, que tiene los dos idiomas (traduce los de su dueño), la traduce
(`TranslationBridge.translate(_:direction:language:)`), la dice en voz alta y devuelve la
traducción (`PeerMessage.Kind.translated`) para el chat de quien la dijo. Si tampoco puede, "(sin
traducir)" en los dos y aviso de descargar el idioma. Funciona en los dos sentidos; las frases y
las respuestas se guardan en la cola de pendientes si hay un corte. Versiones anteriores de la app
no entienden `translated` (lo ignoran).

## Centro de Control: icono y un idioma por botón (01/11/2026)

- **Icono:** `translate` (el 文A de Apple) en vez de `waveform`, también en el atajo (Siri, botón
  de Acción).
- **Elegir idioma:** iOS no deja abrir un menú al pulsar un control sin abrir la app (y dejaría de
  ser en segundo plano). En su lugar, el control es configurable (`AppIntentControlConfiguration`
  con `TranslationControlConfiguration`, `.promptsForUserConfiguration()`): al añadirlo, iOS
  pregunta el idioma; se pueden poner varios ("Traducir · EN", "Traducir · ZH"). Sin idioma, el
  último usado. Lista fija de idiomas habituales (`LanguageEntity.common`): la extensión no tiene
  `ForeignLanguage.available()`. El idioma se aplica solo si no hay conversación en marcha
  (`AppCommands.Command.toggleWithLanguage`). Si no está descargado, sale el aviso de siempre.
- **Cómo probarlo:** quitar el botón "Traducir" del Centro de Control y volver a añadirlo (el
  antiguo no tenía configuración): pedirá el idioma. Para cambiarlo: mantener pulsado el Centro
  de Control → tocar el botón → idioma.

**Cambio de decisión (01/11/2026):** el botón del Centro de Control **abre la app**
(`OpenTranslatorIntent`, `openAppWhenRun`), donde se eligen los idiomas y se pulsa Iniciar. Un
botón por idioma no era práctico, y con los dos idiomas a elegir (ver "Idiomas libres") empezar sin
abrir la app no deja elegirlos. Se quitan `LanguageEntity` y el control configurable. Siri, Atajos y
el botón de Acción siguen empezando en segundo plano.

## Idiomas libres: los dos idiomas a elegir (01/11/2026)

**Decisión del usuario:** para poder venderla a cualquiera, el idioma del usuario también se elige
(antes siempre español). Es el cambio del prompt "Idiomas libres (futuro)".

### Qué se ha hecho
- **`ConversationLanguage`** (antes `ForeignLanguage`, archivo renombrado): `mine` (el del usuario,
  `UserDefaults` "myLanguage", español por defecto) y `current` (el de la otra persona,
  "foreignLanguage", inglés por defecto); `set(_:mine:)`. `available(pairedWith:)`,
  `isTranslationInstalled(with:)` e `isReady(with:)` trabajan con el par, no con el español.
- **`TranslationDirection`**: `otherToMine` / `mineToOther` (mismos valores en disco de siempre),
  con `sourceLanguage` / `targetLanguage`; ya no hay ningún idioma escrito a mano.
- **Frases guardadas** (`ConversationExchange`): `spanish` → `mine` (en disco sigue "spanish") y
  `myLanguage` nuevo (las de antes: español). **Repaso** (`StudyCard`): `spanish` → `meaning` (en
  disco "spanish") y `meaningLanguage` (las de antes: español). Pruebas de compatibilidad.
- **Pantalla:** "EN → ES" muestra los dos idiomas y abre **Idiomas** (`LanguagesView`): "Tú
  hablas", "La otra persona habla" (cada uno con su lista, `LanguagePickerView(role:)`, y su
  descarga, `LanguageSetupView(language:partner:)`) e "Intercambiar idiomas". Textos con el idioma
  del usuario (Responder, Detectar idioma, pie, "Frase completa en…", significado en el Repaso).
- **IA:** resumen, preguntas y "Explicar con IA" en el idioma del usuario (el de la conversación o
  el del significado de la tarjeta), sin dar por hecho que es hispanohablante.
- **Dos iPhones:** cada uno habla el suyo ("Tu idioma"); el `hello` lleva el idioma de quien lo
  envía y el otro lo adopta como "idioma de la otra persona". Vale cualquier par (chino ↔ francés).
  Se quita "Español / Otro idioma". Los dos iPhones con esta versión.

### Pendiente para venderla fuera de España
- **La interfaz sigue en español** (botones, menús, avisos). Para cualquier persona del mundo hay
  que traducir la app (catálogo `.xcstrings`; al menos inglés). Siguiente paso propuesto.
- Las guías de "Explicar con IA" (`@Guide`) están escritas en español con ejemplos de inglés para
  hispanohablantes: el modelo responde en el idioma del usuario, pero los ejemplos de pronunciación
  convendría adaptarlos.

### Cómo probarlo
Regenerar el proyecto (archivo renombrado). Cmd+U. Tocar "EN → ES" → Idiomas → "Tú hablas":
francés, "La otra persona": alemán → hablar en alemán: sale en francés. Intercambiar. Volver a
español/inglés: todo como antes; conversaciones y Repaso de antes intactos.

## Se pierde la última palabra de la frase (01/11/2026)

"No me está pillando muy bien las últimas… frases" → solo hasta "últimas" (sin auriculares,
cualquier idioma). **Causa probable:** el reconocedor pone punto tras "últimas" en provisional, la
pausa antes de cerrar es corta (250-400 ms tras punto/interrogación) y "frases" aún no tenía texto:
la frase se cerraba sin ella (`forceFinal(throughLastResult:)` solo hasta lo reconocido), y sin
auriculares el micro se ignora mientras suena la traducción.

**Arreglo:** antes de cerrar, el motor pregunta si el micro aún oye voz
(`SpeechAnalyzerEngine.isSpeechOngoing`, que pone `SessionViewModel` con
`VoiceActivityGate.heardVoice(within: 0,4 s)`); si sí, espera en tramos de 150 ms, como mucho
1,5 s. Cada resultado nuevo reinicia la pausa. Si la persona calla, se cierra igual de rápido.
Consola: `aún se oye voz, la frase se cierra … más tarde`. Si con ruido de fondo retrasa frases
sin motivo, bajar el tope o subir el umbral de la puerta.

## Repaso: añadir escribiendo en tu idioma o en el que aprendes (01/11/2026)

**Petición:** al añadir con +, elegir chino y poder escribir "hola, ¿qué tal?" en español para
aprender cómo se dice en chino, o en chino para saber qué significa. **Hecho** en
`AddStudyCardView`: selector **"Escribo en"** (el que aprendes / el tuyo). Lo escrito (o dictado,
en ese idioma) se traduce solo al otro lado medio segundo después de dejar de escribir y se ve
debajo: lo que vas a aprender en grande con su altavoz, y el significado. Campo "Corregir…"
opcional por si la traducción no convence. Al guardar, la tarjeta es siempre "texto en el idioma
que aprendes + significado en el tuyo", sea cual sea el lado en que se escribió. Si escribiendo en
tu idioma no hay traducción (idioma sin descargar), lo dice.

## "Idioma principal" en el menú (01/11/2026)

El usuario veía "Escribo en: Chino / Español" y pensaba que el español estaba fijo. No lo está: es
`ConversationLanguage.mine`, pero solo se cambiaba como "Tú hablas" dentro de Idiomas y parecía
algo de la conversación. **Cambio:** fila **"Idioma principal"** en el menú lateral ("te traduce,
explica y enseña en él") que abre `LanguagePickerView(role: .mine)`; en Idiomas, "Tu idioma
principal". Todo se basa en él: traducción hacia el usuario, Repaso (significados, "Escribo en",
explicaciones con IA), resumen y preguntas de las conversaciones, dos iPhones.

**Pendiente (siguiente paso propuesto):** la **interfaz** (botones, menús, avisos) sigue en
español aunque el idioma principal sea otro: traducir la app (String Catalog), al menos al inglés.

## El Repaso enseña siempre en el idioma principal (01/11/2026)

**Problema:** cada tarjeta guardaba el significado en el idioma principal que había al guardarla;
al cambiar de idioma principal, unas salían en español y otras en inglés. **Decisión del usuario:**
un solo idioma en que se enseña, el principal: "hola, ¿qué tal?" guardada en español tiene que
salir "hello, how are you?" si el principal pasa a inglés.

**Hecho:** `StudyStore.localize(to:)` al abrir el Repaso y al cambiar de idioma principal
(`.task(id:)`): las tarjetas con el significado en otro idioma se traducen desde el texto que se
aprende al principal (o se recupera el que ya tuvieron en ese idioma); `StudyCard.switchMeaning`
guarda el significado y la explicación de antes en `otherMeanings` / `otherExplanations` y
recupera la explicación del nuevo idioma si la había (si no, "Explicar con IA" la genera en él).
Mientras, "Pasando tus frases al …". Prueba en `StudyTests`.

**"Hola" leído con voz china:** "Escribo en" estaba por defecto en el idioma que se aprende, así
que "hola" se tomaba por chino. Ahora por defecto en el idioma principal.

**Pendiente:** que la **interfaz** también siga al idioma principal (traducir la app).

## Interfaz traducible: sigue el idioma del iPhone (01/11/2026)

**Decisión del usuario:** la interfaz va en el idioma del iPhone (o el que se elija para la app en
Ajustes → Apps → Traductor → Idioma), no en el idioma principal: así, quien pone chino de
principal para probar no deja de entender la app. El idioma principal sigue mandando en
traducciones, Repaso e IA.

**Paso 1 (hecho):**
- `project.yml`: `developmentLanguage: es` (los textos del código están en español),
  `SWIFT_EMIT_LOC_STRINGS` y `LOCALIZATION_PREFERS_STRING_CATALOGS`.
- Catálogo `Sources/Shared/Localizable.xcstrings` (vacío; en los dos objetivos, app y widgets) y
  `Resources/InfoPlist.xcstrings` (permisos y nombre, ya con inglés). Los permisos ya no dicen
  "inglés"/"español".
- **Textos que no se traducían solos**, marcados con `String(localized:)` (~130): los que van en
  un "si no" (`cond ? "a" : "b"`), los que se pasan a funciones propias (filas del menú), los de
  error, estados, etiquetas de "Detalles técnicos", Live Activity… Los plurales hechos con
  `"frase\(n == 1 ? "" : "s")"` pasan a dos textos completos. El aviso del Glosario era una
  concatenación (no se traducía): un solo texto. Fechas de conversaciones y nombres de idiomas,
  en el idioma del iPhone (`Locale.current`).
- Fuera a propósito: registros de consola, instrucciones a la IA (en español, piden responder en
  el idioma principal), frases de Siri (`AppShortcuts`, irían en `AppShortcuts.xcstrings`).

**Paso 2 (usuario):** regenerar el proyecto y compilar una vez: Xcode rellena
`Localizable.xcstrings` con todos los textos; subirlo a GitHub.
**Paso 3:** traducir el catálogo al inglés. **Paso 4:** probar con el iPhone (o la app) en inglés.

**Paso 2 y 3 hechos (01/11/2026):** Xcode extrajo 297 textos al catálogo (subido por el usuario) y
se han traducido todos al inglés (con los huecos `%1$@`… en el orden del inglés cuando cambia;
comprobado que cada traducción tiene los mismos huecos que el original). Al añadir textos nuevos
en el código, Xcode los añade al compilar como "New": hay que traducirlos (se traducen en el propio
catálogo).

## Orden de los siguientes proyectos (03/11/2026)

Al terminar la app del iPhone: **1) app de Android**, **2) app de Mac** (llamadas de Discord).
Planes en docs/ROADMAP.md.

## Traducir con la cámara, estilo Google Lens (03/11/2026)

**Petición:** apartado de cámara que traduzca el texto que se ve y ponga la traducción encima.
**Hecho** (carpeta `Sources/Camera/`, menú lateral → "Traducir con la cámara"), todo en el iPhone:
- **En vivo** (`LiveTextScannerView`): `DataScannerViewController` (VisionKit, lo de "Texto en
  vivo") encuentra los bloques de texto y su posición; encima de cada uno, una etiqueta con la
  traducción (`TranslationOverlayLabel`, fondo claro que tapa el original), que se mueve con él.
  Pellizcar para zoom.
- **Foto** (botón de captura → `CapturedPhotoTranslationView`): imagen congelada, texto leído con
  Vision (`VNRecognizeTextRequest`, preciso), traducciones encima; mantener pulsado para ver el
  original.
- **Traducción** (`CameraTextTranslator`): detecta el idioma de cada bloque
  (`NLLanguageRecognizer`), lo traduce al **idioma principal** con una sesión por par de idiomas
  (`installedSource`: nunca saca avisos; sesiones creadas fuera del hilo principal y del bloqueo) y
  guarda lo ya traducido (la cámara repite el mismo texto en cada fotograma). Si ya está en el
  idioma principal, no se tapa. Solo iOS 26 (en iOS 18 no hay sesión sin pantalla).
- Al abrirla se para la conversación (como el Repaso). Permiso de cámara (`NSCameraUsageDescription`,
  en los dos Info.plist y en `InfoPlist.xcstrings` con inglés). Textos nuevos ya traducidos al
  inglés en el catálogo.

**Límites / pendiente:** idiomas del cartel sin descargar no se traducen y aún no se avisa
(`CameraTextTranslator.missingLanguages` lo sabe: falta enseñarlo). Necesita iPhone con A12 o más
nuevo. Textos muy pequeños o inclinados pueden salir mal colocados.

**Cómo probarlo:** regenerar el proyecto (carpeta nueva). Menú → Traducir con la cámara → apuntar a
un texto en otro idioma (un envase, un cartel, la pantalla del ordenador con una web en inglés).

### 1ª prueba de la cámara (03/11/2026): horizontal, zoom en la foto y recuadro

**Problemas del usuario:**
1. En horizontal no se veía bien: el texto llegaba de lado y no se traducía.
2. En la foto no se podía hacer zoom.
3. Quería un recuadro para elegir qué traducir.

**Causas y arreglos:**
1. **La app estaba bloqueada en vertical** (Info.plist solo `Portrait`): con el móvil girado, la
   cámara seguía en vertical y le llegaba el texto girado 90°. Ahora el Info.plist declara vertical
   + horizontal, y **`OrientationLock`** (con `AppDelegate`, `@UIApplicationDelegateAdaptor`)
   deja solo vertical en toda la app salvo en la cámara (`.allButUpsideDown` al aparecer; al salir,
   vuelve a vertical y gira ya con `requestGeometryUpdate`). La foto se lee con su orientación.
2. **Zoom en la foto** (`CapturedPhotoTranslationView`): pellizcar (hasta x6), arrastrar con zoom,
   doble toque para ampliar/volver. Las traducciones se amplían con la foto.
3. **Recuadro:**
   - **Foto → "Seleccionar"**: se dibuja un recuadro con el dedo (se deshace el zoom para
     compararlo con las cajas de texto); abajo, la traducción de todo lo de dentro, en orden de
     lectura y **traducida de una vez** (más contexto que bloque a bloque), con el original y
     "Copiar traducción". "Ver todo" vuelve.
   - **En vivo → "Recuadro"**: recuadro centrado (más ancho en vertical, más alto en horizontal);
     `DataScannerViewController.regionOfInterest` hace que solo se lea lo de dentro. Se recalcula
     al girar.
- Textos nuevos ya en inglés en el catálogo.

**Cómo probarlo:** regenerar el proyecto (archivo nuevo `OrientationLock.swift`). Cámara → girar el
móvil; "Recuadro"; capturar → pellizcar, doble toque, "Seleccionar" y dibujar.

### 2ª prueba de la cámara (04/11/2026): en vivo bien, en la foto la traducción sale rota

**Síntoma (captura):** foto con el texto de lado respecto a la pantalla; encima, tiras altas y
estrechas con letras enormes ("V e r", "M i n s"). El texto sí se leía y traducía.

**Causa:** las etiquetas se colocaban con el rectángulo recto que contiene el texto y sin girar: con
el texto de lado, el rectángulo es alto y estrecho, y la letra salía de su altura.

**Arreglo:**
- **`TextQuad`** (`Sources/Camera/TextQuad.swift`): las cuatro esquinas del texto dan centro, ancho,
  alto y **ángulo**. Foto y vivo pintan la traducción con ese ángulo, en una línea que se encoge.
  Si Vision da esquinas rectas en una línea de lado (más alta que ancha, 4+ letras), se gira +90°.
- **Foto:** si la pantalla está en horizontal y la foto llega en vertical, se endereza al capturar
  (`LiveScannerController.upright`).
- **Recuadro:** orden de lectura según el ángulo del texto (`TextQuad.readingOrder`).
- Pruebas en `Tests/StudyTests.swift` (`TextQuadTests`).

**Sin comprobar en el iPhone:** el sentido del giro al enderezar, y si Vision da esquinas giradas o
rectas. Si las da rectas y el móvil está de lado hacia el otro sentido, la traducción saldría boca
abajo: entonces hay que elegir el sentido según la orientación real al capturar.

**Bloqueo de giro:** con él activado, iOS no gira la pantalla (no depende de la app); el texto se ve
de lado respecto a la interfaz, y las traducciones siguen su ángulo.

### 3ª prueba de la cámara (04/11/2026): "Seleccionar" no funciona y el chino solo se traduce a medias

**Recuadro** (causa deducida del código, no vista): arrastrar compartía vista con doble toque y
mantener pulsado, que podían quedarse el dedo. Ahora, en modo Seleccionar, una capa hija propia solo
atiende al recuadro. Si no se traduce, lo dice en vez de enseñar el original como si fuera la
traducción. Consola: `Cámara: recuadro con N de M textos`.

**Chino** (`CameraTextTranslator`; causas posibles, ninguna confirmada aún):
- El detector de idioma dudaba en líneas cortas y podía elegir una variante sin descargar. Ahora
  primero mira la **escritura** (kana → japonés, hangul → coreano, caracteres chinos → chino) y
  prueba varios idiomas en orden; simplificado y tradicional, los dos.
- Los textos de un solo carácter (水) se descartaban: en estas escrituras ya valen.
- `DataScannerViewController` sin idiomas indicados: ahora se le pasan todos los que sabe leer, con
  los de la conversación primero. Vigilar si leer tantos empeora el reconocimiento.
- Traducciones a la vez sobre la misma sesión: ahora de una en una (`serialized`).
- Consola: `Cámara: no se pudo traducir desde <idioma>: <error> — "<texto>"`.
- Las líneas de un recuadro en chino se unen sin espacios (`joinLines`). Pruebas en `StudyTests`.

### 4ª prueba de la cámara (04/11/2026): para mover la foto había que apretar antes

Mantener pulsado (ver el original) competía con arrastrar. **Arreglo:** zoom y desplazamiento nativos
(`ZoomableScrollView`, `UIScrollView`): pellizcar, arrastrar con uno o dos dedos y doble toque, como
en Fotos; mantener pulsado sin moverse sigue enseñando el original. El zoom se guarda en
`PhotoZoomState` (no redibuja en cada fotograma) y el recuadro lo usa para convertir coordenadas.

## Tagalo: el primer idioma que Apple no tiene (04/11/2026)

**Sin compilar ni probar.** Datos comprobados y motivos en docs/ROADMAP.md, "Tagalo en el iPhone".

### Qué se ha hecho
- **`ConversationLanguage`:** `externalLanguages` (`tl-PH`), `isExternal`, `hasVoice`. La lista de
  idiomas suma los externos a los de Apple, con el aviso "Sin voz".
- **Traducción:** `ExternalTranslation` (Google ML Kit, por CocoaPods). Solo si uno de los dos
  idiomas es externo; lo eligen `TranslationBridge` (los dos `translate`) y `CameraTextTranslator`.
  Nunca descarga por su cuenta.
- **Reconocimiento:** `WhisperEngine` + `WhisperModelStore` (WhisperKit 1.1.1, paquete SPM, modelo
  `openai_whisper-small`) + `PhraseAudioCollector` (16 kHz mono; corta tras 0,8 s de silencio o
  20 s). `EngineConfiguration.makeEngine` lo elige si el idioma hablado es externo. **No da texto
  mientras se habla**: la frase sale entera al callarse.
- **Sin voz:** ningún camino lee un idioma externo con la voz por defecto (motores, dos iPhones,
  altavoces del Repaso). Responder no espera un audio que no va a llegar.
- **`LanguageSetupView`:** descarga Whisper con barra y ML Kit sin avisos.
- **Detectar idioma:** desactivado con un idioma externo elegido.
- **Repaso:** guardar, leer y explicar sí; practicar hablando en tagalo da error (el reconocedor del
  Repaso es el de Apple).

### Cambia cómo se abre el proyecto
- `brew install cocoapods`; `xcodegen generate` ejecuta `pod install` (`postGenCommand`).
- **Se abre `TranslatorApp.xcworkspace`, no el `.xcodeproj`.** Si no, no compila.
- **Cmd+U con el iPhone como destino:** ML Kit parece no incluir simulador para Mac con Apple
  Silicon (fuentes antiguas, sin confirmar).
- `Pods/`, `*.xcworkspace` y `Podfile.lock` no se suben (los genera cada Mac).

### Antes de publicar
- **Privacidad:** ML Kit envía a Google métricas de uso y rendimiento (no el texto) y sus condiciones
  piden informar a los usuarios. La etiqueta de la App Store no puede decir "no se recoge ningún
  dato", como se propuso antes.
- **Uso comercial:** las condiciones de ML Kit remiten a las de las API de Google y no lo aclaran:
  leerlas antes de cobrar.
- **Tamaños:** la descarga de Whisper "small" no está medida.

### Por probar
Calidad y retraso de Whisper en tagalo; batería; que `Translator` de ML Kit responda en el hilo
principal (se da por hecho, y el ejemplo de Google lo usa así); que un corte de Whisper a media
frase (20 s) no parta mal las frases largas; si el detector de idioma reconoce tagalo en la cámara
(si no, solo se traduce con tagalo como idioma de la otra persona).

### 1ª prueba del tagalo (04/11/2026): compila; "este traductor no admite el filipino"

Compila y arranca con ML Kit y Whisper, y el modelo de Whisper se descarga con su barra. iOS convierte
`tl` en `fil`, y ML Kit y Whisper solo conocen `tl`: `modelLanguageCode` hace la conversión (sin ella,
Whisper tampoco habría recibido el idioma). En pantalla, "Tagalo (Filipinas)" y "TL".

### 2ª prueba del tagalo (04/11/2026): al hablar no pasa nada

Causa sin confirmar (`WhisperEngine` no escribía nada en la consola). Lo que se ha visto en el código:

- El modelo se cargaba con la primera frase, sin aviso en pantalla, y la primera carga en el iPhone
  puede ser larga: ahora se carga al pulsar Iniciar, con el aviso "Preparando el modelo de voz…"
  (`WhisperModelStore.prepare`, una sola carga aunque la pidan dos a la vez).
- `PhraseAudioCollector` solo aprendía el ruido de fondo si ya quedaba bajo el umbral: con ruido por
  encima, la frase no se cerraba hasta los 20 s. Ahora también es silencio lo que cae 20 dB por debajo
  de lo más alto de la frase.
- La consola dice ahora lo que oye Whisper y cuánto tarda (`[Traductor] Whisper`). Si sale vacío,
  Whisper está descartando el audio y hay que revisar sus umbrales (`DecodingOptions`).

"Sin voz" al elegir tagalo es lo previsto: lo que se traduce a tagalo solo se lee.
