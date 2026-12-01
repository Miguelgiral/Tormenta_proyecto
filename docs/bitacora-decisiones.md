# Bitácora de decisiones técnicas

Cada entrada registra el problema, las alternativas consideradas,
la decisión y la evidencia que la respalda.

## HAL-001 — Estructura inicial del proyecto

Fecha de registro: 2026-11-28
Rama: feature/HAL-001-estructura-proyecto
Estado: en preparación

### Problema

Organizar un sistema que integra Haskell, Prolog, Java y Elm,
junto con fuentes de evidencia y documentación.

### Alternativas consideradas

1. Colocar todos los archivos en la raíz del repositorio.
2. Separar el código por lenguaje y mantener carpetas compartidas
   para datos, documentación y scripts.

### Decisión

Elegir la segunda alternativa:

- haskell/src
- prolog/src
- java/src/main/java/halley
- elm/src
- datos/originales
- docs
- scripts

Mantener main para versiones estables, develop para integración
y ramas feature/HAL-XXX-descripcion para cada tarea.

### Justificación

La separación permite identificar la responsabilidad de cada componente
y facilita revisar cambios sin mezclar archivos de distintos lenguajes.

Se descarta colocar todo en la raíz porque dificulta localizar
el código y distinguirlo de los datos y la documentación.

### Evidencia disponible

Se crearon las carpetas iniciales y se consultó git status para
identificar los archivos nuevos y la eliminación del archivo provisional.

La integración y el arranque del sistema todavía no se han comprobado.

### Pendientes

- Definir la arquitectura y los contratos entre componentes en HAL-002.
- Seleccionar y justificar la base de datos.
- Incorporar los archivos originales en HAL-003.

## HAL-002 — Arquitectura, contratos y modelo conceptual

Fecha de registro: 2026-11-29
Rama: feature/HAL-002-arquitectura-contratos
Estado: diseño documentado, pendiente de implementación

### Problema

Distribuir las capacidades entre Haskell, Prolog, Java y Elm,
definir su comunicación y elegir una base de datos.

### Alternativas consideradas

Distribución de capacidades:
1. Elm gestiona la concurrencia y Java la persistencia.
2. Java gestiona concurrencia y custodia; Elm compone el informe.

Base de datos:
1. SQLite.
2. PostgreSQL.

Comunicación:
1. Intercambiar archivos manualmente.
2. Usar HTTP entre Elm y Java, y JSON por entrada y salida estándar
   entre Java, Haskell y Prolog.

### Decisiones

- Haskell asume C1: integración de evidencia.
- Prolog asume C2: consultas e inferencias.
- Java asume C3, C4 y C5: recepción, concurrencia y custodia.
- Elm asume C6: composición del informe y ofrece la interfaz.
- Se selecciona PostgreSQL.
- Java será el único componente que acceda directamente a la base.
- Los componentes se comunicarán automáticamente.
- La implementación de PostgreSQL se realizará en HAL-004.

### Justificación

Java centraliza la coordinación de investigadores y las operaciones
transaccionales compartidas.

Elm tendrá lógica propia para organizar y componer el informe,
de manera que sea responsable de una capacidad completa.

Se elige PostgreSQL por sus transacciones, restricciones,
control de concurrencia y administración de permisos.

SQLite se descarta para este diseño porque se prefiere un servidor
de base de datos con roles y acceso concurrente centralizado.
Esto no significa que SQLite sea incapaz de implementar el proyecto.

Se descarta el intercambio manual de archivos porque el enunciado
exige comunicación sin intervención manual entre componentes.

### Evidencia disponible

Se revisó el enunciado completo y su rúbrica.

Se documentaron:
- Responsabilidades y flujos en arquitectura.md.
- Convenciones y contratos iniciales en protocolo.md.
- Entidades y reglas en modelo-datos.md.

Estos documentos describen el diseño.
Todavía no demuestran el funcionamiento de los componentes.

### Comprobaciones pendientes

- Comunicación JSON con Haskell y Prolog.
- Conexión de Java con PostgreSQL.
- Recuperación de lecturas después de una falla.
- Consistencia de consultas concurrentes.
- Reconstrucción de respuestas históricas.
- Generación del informe mediante Elm.

## HAL-003 — Incorporación de los datos del anexo

Fecha de registro: 2026-11-29
Rama: feature/HAL-003-datos-originales
Estado: datos incorporados, integración pendiente

### Problema

Preparar los ocho archivos de entrada cuando el material recibido
es un documento con el contenido de los archivos en su anexo A.

### Alternativas consideradas

1. Limpiar y reorganizar los datos antes de guardarlos.
2. Conservar la transcripción y realizar la interpretación
   durante la integración.

### Decisión

Conservar en datos/originales los ocho archivos transcritos
desde el anexo, sin corregir valores ni eliminar duplicados.

Documentar su procedencia en datos/README.md.

El documento Word se conserva fuera del repositorio.

### Justificación

La limpieza previa podría ocultar problemas relevantes
y dificultar explicar cómo se interpretó cada registro.

Las líneas unidas de la transcripción podrían proceder del formato
del documento. No se consideran automáticamente fallas
de los equipos de la estación.

### Comprobaciones realizadas

- Revisión del contenido transcrito durante la preparación.
- Se identificaron duplicados, registros corruptos, alias
  y líneas unidas que requieren tratamiento posterior.
- energia.json se interpretó con ConvertFrom-Json y se confirmó
  que contiene cuatro registros.

### Pendientes

- Implementar la validación y normalización en Haskell.
- Registrar las anomalías sin sobrescribir la transcripción.
- Verificar hashes y persistencia durante la implementación
  de la custodia.

## HAL-004 — Esquema inicial de PostgreSQL

Fecha de registro: 2026-11-29
Rama: feature/HAL-004-modelo-datos
Estado: esquema inicial ejecutado y comprobado parcialmente

### Problema

Implementar las referencias y la estructura de almacenamiento
para originales, integración, eventos y anomalías.

### Alternativas consideradas

1. Instalar una instancia mediante Docker.
2. Utilizar PostgreSQL 18 ya instalado en el equipo.

### Decisión

Utilizar la instalación local existente y mantener scripts SQL
numerados en el repositorio para reproducir el esquema.

Separar:
- Referencias versionadas.
- Contenido original y registros.
- Ejecuciones de integración.
- Eventos y anomalías.

### Justificación

La instalación existente permite avanzar sin preparar otra instancia.
Los scripts conservan la definición del esquema en Git.

Las claves foráneas relacionan los datos y las restricciones
rechazan algunas combinaciones inválidas.

### Comprobaciones realizadas

- Ejecución satisfactoria de los tres scripts de creación.
- Consulta de las seis tablas iniciales de referencia.
- Rechazo de una puerta que conecta un módulo consigo mismo.
- Rechazo de una tarjeta vinculada a una persona inexistente.
- Las inserciones de prueba se revirtieron mediante ROLLBACK.

### Pendientes

- Cargar los datos mediante los componentes del sistema.
- Conectar Java con PostgreSQL.
- Implementar roles y protección de originales.
- Añadir revisiones, correcciones, consultas y recepción en vivo.
- Ampliar las comprobaciones al implementar esas capacidades.

## HAL-005 — Custodia inicial y permisos

Fecha de registro: 2026-11-29
Rama: feature/HAL-005-custodia-evidencia
Estado: protección inicial implementada

### Decisión

Combinar comprobación de SHA-256, triggers contra modificaciones
y un rol de aplicación con permisos limitados.

Se descarta usar únicamente hashes porque no restringen
las operaciones de escritura.

### Comprobaciones

- Hash incorrecto rechazado.
- Fuente con hash correcto insertada.
- Actualización y eliminación rechazadas.
- Datos de prueba revertidos con ROLLBACK.
- halley_app tiene SELECT e INSERT sobre fuente,
  pero no UPDATE, DELETE ni TRUNCATE.

### Límites y pendientes

Un administrador puede modificar la base.
Faltan verificaciones de los demás triggers, la cuenta de conexión,
las correcciones y la reconstrucción de respuestas históricas.

## HAL-006 — Tipos y validaciones de Haskell

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-006-tipos-haskell
Estado: implementado y compilado

### Decisión

Representar fuentes, registros, eventos, tiempos y anomalías
mediante tipos algebraicos e identificadores diferenciados.

Usar funciones puras que devuelven Either para validar rangos
de bytes, intervalos temporales y cantidades de personas.

Se descarta representar todos los eventos como cadenas sin estructura,
porque dificultaría distinguir sus datos y detectar errores.

### Comprobaciones

- Halley.Types y Halley.Validation compilan con cabal build.
- Un rango de bytes válido devuelve Right.
- Un rango invertido devuelve Left.
- Una presencia de dos personas devuelve Right.
- Una presencia negativa devuelve Left.

### Pendientes

- Comprobar la validación de intervalos temporales.
- Implementar lectores de archivos.
- Los constructores son públicos; las validaciones todavía
  deben aplicarse explícitamente al construir los valores.
## HAL-007 — Lectura de referencias en Haskell

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-007-lectura-referencias
Estado: implementado y comprobado

### Decisión

Implementar lectores puros para personal.csv y estacion.csv.
Devolver entradas válidas y problemas con número de línea,
contenido original y motivo.

El lector admite el formato sin comillas del anexo.
Rechaza explícitamente campos con comillas para evitar
interpretarlos incorrectamente.

### Comprobaciones

- Compilación satisfactoria con Cabal.
- Lectura de seis personas y ocho puertas sin filas rechazadas.
- Rechazo de una puerta conectada al mismo módulo.
- Rechazo de un módulo desconocido.
- Conservación de los números de línea de las filas rechazadas.
- Detección de un permiso para una puerta inexistente.

### Pendientes

Vincular los diagnósticos de permisos con los registros originales
e incorporar estas referencias al flujo de integración.

## HAL-008 — Lectores iniciales de evidencia

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-008-lectura-fuentes
Estado: lectores iniciales implementados y comprobados

### Decisión

Implementar lectores puros para las seis fuentes.
Conservar los bytes originales mediante referencias a sus rangos
y registrar problemas sin modificar los archivos.

Las líneas unidas no se reconstruyen silenciosamente.
Su recuperación trazable se implementará en HAL-009.

### Comprobaciones

- Los diez módulos compilan con Cabal.
- Tarjetas: 12 registros físicos, 8 eventos y 4 anomalías.
- Presencia: 14 registros físicos, 11 eventos y 3 anomalías.
- Temperatura: 8 registros físicos, 1 evento y 7 anomalías.
- Energía: 4 eventos sin anomalías en el archivo proporcionado.
- Radio: 9 registros físicos y 8 eventos.
- Bitácora: 6 registros físicos y 4 eventos.
- Energía procesa un elemento válido aunque otro sea inválido.

### Pendientes

- Recuperar lecturas de las líneas unidas con trazabilidad.
- Normalizar identidades y comprobar referencias.
- Comparar fuentes y construir la cronología conjunta.
- Incorporar precisión diaria al esquema de persistencia.
- Representar mejor la incertidumbre de horas aproximadas.
- Conectar los lectores con el protocolo y PostgreSQL.

## HAL-009 — Recuperación y resolución de identidades

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-009-normalizacion
Estado: recuperación y resolución inicial comprobadas

### Decisión

Recuperar registros unidos mediante sus marcas de inicio,
conservando los rangos de bytes originales y registrando
la reconstrucción como anomalía.

Resolver etiquetas de emisores contra personal.csv,
conservando el texto original y el motivo de la interpretación.

Se descarta corregir los archivos originales.
Luka se mantiene como posible alias de Lucas Petrov,
sin afirmar una equivalencia confirmada.

### Comprobaciones

- Compilación satisfactoria de los trece módulos.
- Tarjetas: 11 eventos y 3 anomalías.
- Presencia: 15 eventos y 2 anomalías.
- Temperatura: 14 eventos y 1 anomalía.
- Rangos de registros válidos dentro de las tres fuentes.
- Los epochs corresponden al 14 de junio de 2041.
- Resolución de las ocho etiquetas de radio.
- Luka produce un candidato y conserva la incertidumbre.

### Pendientes

- Persistir las resoluciones de identidad vinculadas a los eventos.
- Validar tarjetas, puertas, conexiones y permisos conjuntamente.
- Construir la cronología y detectar contradicciones entre fuentes.
- Ampliar las pruebas de recuperación con entradas dañadas.

## HAL-010 — Cronología conjunta y comparación entre fuentes

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-010-cronologia-anomalias
Estado: cronología inicial y una comprobación entre fuentes implementadas

### Decisiones

Ordenar los eventos por inicio temporal e identificador.
Separar los eventos cuyo tiempo no se puede determinar.

El orden de presentación no demuestra precedencia entre
eventos con intervalos superpuestos.

Comparar anuncios reconocibles de restablecimiento por radio
con un único restablecimiento eléctrico cercano.

Conservar ambas horas y señalar una discrepancia, sin afirmar
que una fuente es falsa ni corregir relojes automáticamente.

### Comprobaciones

- Compilación satisfactoria de los quince módulos.
- Las seis fuentes producen 55 eventos fechados y uno sin hora definida.
- La cronología inicial conserva ocho anomalías de los lectores.
- Energía y radio producen doce eventos.
- Se detecta una diferencia de 480 segundos entre el registro
  eléctrico de 02:15 y el anuncio de radio de 02:23.
- La anomalía vincula los dos eventos comparados.

### Límites y pendientes

La comparación reconoce expresiones explícitas de restablecimiento
y utiliza una ventana de asociación de treinta minutos.

No interpreta todas las declaraciones ni detecta todas
las contradicciones posibles.

Faltan la validación conjunta de accesos, la persistencia
de los resultados y la comunicación automática entre componentes.

## HAL-011 — Referencias y permisos en Prolog

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-011-base-prolog
Estado: carga de referencias y consulta básica implementadas

### Decisión

Cargar estacion.csv y personal.csv mediante predicados.
Pasar las referencias como argumentos, sin assert ni retract.

Representar las conexiones físicas en ambos sentidos.
Distinguir tarjeta autorizada, sin permiso y desconocida.

La titularidad de una tarjeta no identifica a quien la usó.

### Comprobaciones

- Carga satisfactoria de las ocho puertas.
- IV-07 tiene permiso registrado para P4.
- DV-02 no tiene permiso registrado para P4.
- Una tarjeta inexistente devuelve desconocido.

### Límites y pendientes

El lector Prolog requiere referencias con estructura válida.
La integración y los registros problemáticos corresponden a Haskell.

La consulta de permisos no valida todavía la existencia de la puerta.
No evalúa apagones, palanca de emergencia ni recorridos.

La carga directa desde CSV es provisional:
la comunicación automática recibirá referencias versionadas desde Java.

## HAL-012 — Recorridos físicos con búsqueda finita

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-012-consultas-recorridos
Estado: consultas de posibilidad física implementadas

### Decisión

Buscar rutas sin repetir módulos, con un coste de 120 segundos
por conexión, según el enunciado.

Para decidir existencia dentro de un tiempo máximo, se descarta
enumerar recorridos con ciclos innecesarios.

Las respuestas incluyen módulos, puertas y duración.
Un módulo desconocido produce un resultado indeterminado.

### Comprobaciones

- COM a GEN en 240 segundos: posible por RAD.
- COM a GEN en 120 segundos: imposible físicamente.
- Destino desconocido: indeterminado.
- COM a COM en cero segundos: posible sin desplazamiento.
- Con un millón de segundos disponibles, la búsqueda termina
  dentro del límite de prueba y devuelve dos rutas simples:
  una de 240 segundos y otra de 480.

### Límites y pendientes

La posibilidad física no demuestra acceso autorizado ni presencia.
Faltan permisos, condiciones de energía, palanca exterior,
referencias de evidencia versionadas y protocolo automático.

## HAL-013 — Consultas iniciales sobre tarjetas y ubicación

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-013-consultas-personas
Estado: consultas conservadoras iniciales implementadas

### Decisión

Separar titularidad de tarjeta, posible portador y ubicación personal.

Las observaciones de acceso conservan su identificador de evidencia.
No se atribuyen automaticamente al titular ni se extrapolan
como ubicacion posterior.

### Comprobaciones

- LP-04 identifica a Lucas Petrov como titular nominal.
- Sin evidencia adicional, se conservan los seis integrantes
  como candidatos dentro del personal conocido.
- Una consulta temporal con datos sinteticos incluye el acceso
  anterior y excluye el posterior al instante consultado.

### Pendientes

- Incorporar evidencia real mediante el protocolo.
- Incorporar el reporte de tarjeta perdida.
- Calcular ubicaciones y ocupantes posibles mediante restricciones.
- Evaluar testimonios, presencia, permisos y condiciones de energia.
- Vincular las referencias de personal a evidencia versionada.

Estas consultas iniciales no completan C2.

## HAL-014 — Protocolo JSON y respuestas de recorridos

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-014-respuestas-justificadas
Estado: servidor JSON de recorridos implementado

### Decisión

Usar mensajes JSON delimitados por líneas para conectar Prolog
con el futuro coordinador Java.

Exigir referencias de evidencia por puerta y una declaración
explícita de integridad del mapa.

No afirmar imposibilidad cuando el mapa está incompleto.

### Comprobaciones

- Ping satisfactorio.
- Consulta de recorrido con ruta, duración y evidencias.
- JSON inválido seguido de ping satisfactorio.
- Mapa incompleto sin ruta: resultado indeterminado.
- Solicitud incompleta: INVALID_REQUEST con request_id conservado.

### Pendientes

Conectar Java y referencias reales de PostgreSQL.
Exponer las otras consultas y completar el razonamiento forense.
Las pruebas de recorridos JSON utilizaron datos sintéticos.

## HAL-015 — Integración inicial Java–Prolog

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-015-integracion-java-prolog
Estado: comunicación automática comprobada

### Decisión

Java inicia Prolog mediante ProcessBuilder e intercambia
mensajes JSON por tuberías UTF-8.

Los diagnósticos utilizan stderr.
El cliente limita la espera y cierra el proceso al terminar.

Se adelanta esta integración respecto del simulador
para comprobar la comunicación entre componentes.

### Comprobaciones

- Compilación de las clases Java.
- Ping automático satisfactorio.
- Lectura de ocho puertas desde estacion.csv.
- Consulta automática COM a GEN en 240 segundos.
- Respuesta con ruta y referencias por hash de archivo y línea.

### Límites y pendientes

La demostración lee el CSV directamente en Java de forma provisional.
Haskell mantiene la responsabilidad de integración definitiva.

Java todavía no interpreta ni valida el JSON de respuesta.
La revisión usada es una etiqueta de demostración.
Faltan conexión con Haskell, PostgreSQL y persistencia de consultas.
No se ha comprobado todavía la recuperación del cliente ante fallas.

## HAL-016 — Ejecutable JSON de Haskell

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-016-ejecutable-haskell
Estado: ejecutable compilado y salida comprobada

### Decisión

Publicar un ejecutable que recibe el directorio de fuentes
y la fecha de contexto, y devuelve un documento JSON.

Separar la lectura de archivos del procesamiento puro.
Representar eventos y anomalías mediante campos JSON estructurados.

Los campos opcionales ausentes pueden representarse con null.

### Comprobaciones

- Compilación y enlace satisfactorios.
- PowerShell interpreta la salida con ConvertFrom-Json.
- Seis personas, ocho puertas y seis fuentes de evidencia.
- Cincuenta y cinco eventos fechados y uno sin hora definida.
- Nueve anomalías, incluida la discrepancia entre energía y radio.

### Pendientes

Integración con Java y persistencia en PostgreSQL.
Incorporar las resoluciones de identidad a la salida.
Completar el tratamiento de referencias inválidas:
actualmente detienen la ejecución con un error explícito.

## HAL-017 — Integración Haskell, Java y PostgreSQL

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-017-integracion-postgresql
Estado: importación transaccional comprobada

### Decisiones

Java ejecuta Haskell sobre una copia temporal de los mismos bytes
que almacena como originales.

Usar Jackson para interpretar JSON y JDBC para PostgreSQL.
La cuenta halley_java hereda los permisos limitados de halley_app.

Guardar originales, referencias versionadas, registros, eventos
y anomalías mediante una transacción.

### Comprobaciones

- Java ejecuta Haskell e interpreta su salida.
- Importación confirmada mediante COMMIT.
- PostgreSQL confirma ocho fuentes, seis personas, ocho puertas,
  cincuenta y seis eventos y nueve anomalías.
- Cero eventos sin registros de origen.
- Cero fuentes con hash incorrecto.

### Límites y pendientes

Cada ejecución crea una nueva integración y versión de referencias.
La deduplicación no está garantizada ante importaciones simultáneas.

Faltan consultas desde PostgreSQL hacia Prolog, persistencia
de respuestas y pruebas de rollback ante fallas provocadas.

La versión de integración no sustituye todavía una revisión
publicada e inmutable de investigación.

## HAL-018 — Consulta integrada y respuesta histórica

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-018-consulta-integrada
Estado: consulta integrada y recuperación exacta comprobadas

### Decisiones

Leer referencias desde PostgreSQL mediante una transacción
REPEATABLE READ y enviar la instantánea a Prolog desde Java.

Guardar la solicitud completa y la respuesta en una transacción.
Conservar JSONB para consultas estructuradas y texto para
recuperar exactamente el mensaje recibido.

### Comprobaciones

- Lectura de ocho puertas de la integración completada.
- Consulta automática COM a GEN en 240 segundos.
- Respuesta con referencias a las puertas guardadas.
- Persistencia de solicitud, instantánea y respuesta.
- Igualdad exacta entre respuesta recibida y texto recuperado.

### Límites y pendientes

La demostración utiliza una pregunta fija y vista original.
La etiqueta integration no constituye una revisión publicada inmutable.

La recuperación del texto no equivale a reproducir el cálculo.
Faltan pruebas de protección de las nuevas tablas, concurrencia,
otras consultas y acceso desde la interfaz.

## HAL-019 — API inicial de investigación

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-019-api-investigacion
Estado: API local de lectura comprobada

### Decisión

Usar el servidor HTTP incorporado en Java para exponer:
- GET /api/health
- GET /api/integrations
- GET /api/timeline?integration_id=ID

Exigir una integración explícita al consultar la cronología.
Escuchar únicamente en 127.0.0.1.

### Comprobaciones

- API iniciada con la cuenta halley_java.
- Cronología de 56 eventos, uno sin hora.
- Falta de integration_id: HTTP 400.
- Identificador no numérico: HTTP 400.
- Integración inexistente: HTTP 404.
- Ruta inexistente: HTTP 404.

### Pendientes

Interfaz Elm, consultas Prolog mediante HTTP, autenticación,
sesiones, alertas y pruebas de concurrencia.
Las integraciones todavía no son revisiones publicadas inmutables.

## HAL-020 — Interfaz inicial Elm

Fecha de registro: AAAA-MM-DD
Rama: feature/HAL-020-interfaz-elm
Estado: interfaz de cronología conectada

### Decisiones

Usar Elm para gestionar carga, selección de integración,
filtrado y presentación de eventos.

Servir la interfaz mediante un servidor local Node que redirige
las solicitudes /api/ a Java.

### Comprobaciones

- Compilación satisfactoria de Elm.
- Carga de la cronología desde PostgreSQL mediante la API Java.
- Visualización de 56 eventos.
- Filtro temperature_reading: 14 eventos.

### Pendientes

Consultas desde la interfaz, anomalías y evidencias detalladas.
Composición del informe en Elm para completar C6.
Sesiones, alertas y manejo de revisiones compartidas.

## HAL-021 — Consultas desde Elm

Fecha de registro: 2026-11-30
Rama: feature/HAL-021-consultas-interfaz
Estado: consulta de recorridos conectada de extremo a extremo

### Decisiones

Exponer POST /api/queries y reutilizar QueryService para:
leer referencias, consultar Prolog y guardar solicitud y respuesta.

Elm permite elegir origen, destino y tiempo.
Muestra resultado, evidencias, supuestos y límites.
Descarta respuestas que ya no corresponden al contexto de pantalla.

### Comprobaciones

- Compilación Java y Elm satisfactoria.
- Consulta HTTP COM a GEN en 240 segundos: supported.
- Consulta desde Elm en 240 segundos: ruta por RAD y evidencias.
- Consulta desde Elm en 120 segundos: undetermined,
  porque el mapa se declara incompleto.
- Las respuestas muestran el identificador de consulta guardada.
- La cronología mantiene sus 56 eventos.

### Pendientes

Otras preguntas forenses, validación de topología completa,
permisos y energía, investigadores, alertas e informe.
No se ha comprobado todavía concurrencia ni recuperación ante fallas.

## HAL-022 — Informe del caso compuesto en Elm

Fecha de registro: 2026-11-30
Rama: feature/HAL-022-informe-caso
Estado: primera versión funcional

### Decisiones

Java entrega los datos del informe mediante una transacción
REPEATABLE READ.

Elm interpreta esos datos y compone las secciones:
alcance, fuentes, cronología, anomalías, consultas y límites.

La página permite imprimir o guardar mediante el navegador.
El enlace conserva la integración seleccionada.

### Comprobaciones

- Compilación Java y de los módulos Main y Report de Elm.
- API del informe: ocho fuentes, 56 eventos y nueve anomalías.
- Inclusión de consultas y respuestas almacenadas.
- Carga del informe desde la interfaz.
- Revisión visual inicial de la vista previa de impresión.

### Pendientes

Verificar un PDF exportado y su paginación.
Mejorar la presentación de datos técnicos.
Incorporar nuevas capacidades y vistas corregidas cuando existan.

## HAL-023 — Recepción durable de lecturas

Fecha de registro: 2026-11-30
Rama: feature/HAL-023-recepcion-vivo
Estado: recepción y reconocimiento de reintentos comprobados

### Decisiones

Guardar el contenido original y un trabajo pendiente
en una transacción antes de confirmar la recepción.

Usar un UUID estable por lectura.
Un reintento con los mismos bytes devuelve la recepción existente.
El mismo UUID con contenido distinto produce HTTP 409.

Separar evidencia original y estado de procesamiento.

### Comprobaciones

- Primera lectura: stored y duplicate igual a false.
- Reintento idéntico: mismo source_id y duplicate igual a true.
- Contenido distinto con el mismo UUID: HTTP 409.
- PostgreSQL conserva una lectura pendiente con temperatura -7.2.

### Pendientes

Simulador con cola durable y velocidad configurable.
Procesamiento e incorporación de lecturas a la cronología.
Pruebas de caídas, recuperación y recepciones concurrentes.

## HAL-024 — Simulador con cola durable

Fecha de registro: 2026-11-30
Rama: feature/HAL-024-simulador-durable
Estado: entrega tras caída de la API comprobada

### Decisiones

Ejecutar el simulador como proceso independiente.
Guardar cada lectura en disco antes de enviarla.
Conservar el mismo UUID y los mismos bytes en los reintentos.
Retirar el archivo únicamente tras una confirmación válida.

La cantidad y el intervalo entre generaciones son configurables.
Los datos generados son sintéticos para demostración.

### Comprobaciones

- Compilación satisfactoria.
- Generación de tres lecturas con la API detenida.
- Conservación de las lecturas durante la interrupción.
- Entrega automática al reiniciar la API.
- PostgreSQL contiene una lectura de cada tipo con hash correcto.
- La cola termina con cero archivos pendientes.

### Límites y pendientes

Falta probar la interrupción y reinicio del propio simulador.
La comprobación realizada cubre caída del servicio,
no destrucción del disco ni pérdida de energía.

Las lecturas recibidas aún están pendientes de normalización
e incorporación a la cronología.

## HAL-025 — Procesamiento y publicación de lecturas en vivo

Fecha de registro: 2026-11-30
Rama: feature/HAL-025-procesamiento-vivo
Estado: procesamiento acumulado comprobado

### Decisiones

Normalizar las lecturas JSON mediante Haskell.
Reservar trabajos con un token y vencimiento.
Publicar cada resultado en una transacción, conservando
la cronología anterior y sus vínculos de evidencia.

Mantener un punto de publicación compartido.
El informe incluye consultas de las integraciones antecesoras,
conservando su contexto original.

### Comprobaciones

- Normalización de temperatura, presencia y tarjetas.
- Procesamiento de cuatro lecturas pendientes.
- Crecimiento acumulado de 56 a 60 eventos.
- Cuatro trabajos completados.
- Integración histórica conservada con 56 eventos.
- Cero eventos publicados sin registros de origen.
- Interfaz e informe actualizados a la publicación activa.
- Consultas históricas conservadas en el informe.

### Límites y pendientes

La copia de instantáneas está diseñada para el volumen
pequeño de esta demostración.

Faltan pruebas de caída del trabajador, recuperación de reservas
vencidas y múltiples trabajadores concurrentes.

La interfaz todavía requiere actualización manual.
Faltan suscripciones, alertas y correcciones versionadas.

## HAL-026 — Investigadores, suscripciones y alertas

Fecha de registro: 2026-11-30
Rama: feature/HAL-026-suscripciones-alertas
Estado: flujo de suscripción y alerta comprobado desde Elm

### Decisiones

Separar investigadores mediante sesiones con tokens.
Guardar la propiedad de cada consulta en su transacción.

Reevaluar suscripciones ante publicaciones posteriores.
Comparar resultado, evidencias, supuestos y límites,
sin considerar identificadores nuevos de solicitud.

Añadir consultas de última temperatura bajo un umbral.
Elm consulta las alertas periódicamente y permite marcarlas leídas.

### Comprobaciones

- Suscripción propia aceptada y ajena rechazada con HTTP 403.
- Alertas aisladas por investigador.
- Repetir el evaluador sin publicaciones nuevas no duplica alertas.
- Una temperatura nueva no cambia la consulta de recorridos.
- Lecturas sintéticas más frías generan alertas térmicas.
- Alerta recibida y marcada como leída desde Elm.
- Publicación acumulada de 63 eventos.

### Límites y pendientes

Las sesiones locales no verifican la identidad real.
La consulta térmica describe la última lectura disponible.
Faltan pruebas de consultas simultáneas y fallas de trabajadores.

Siguen pendientes correcciones versionadas, razonamiento
forense completo y arranque unificado.

## HAL-027 — Consultas forenses completas en Prolog

Fecha de registro: 2026-11-30
Rama: feature/HAL-027-consultas-forenses-completas
Estado: reglas y protocolo comprobados con pruebas plunit

### Decisiones

Responder cinco preguntas nuevas desde Prolog: ocupantes de un módulo,
ubicación de una persona, usuarios de una tarjeta, apertura de puertas
y contraste de testimonios.

Separar tres niveles de conclusión: evidencia dura, hipótesis H
(cada tarjeta no reportada perdida la porta su titular) y testimonios.
Un uso de tarjeta nunca se presenta como presencia demostrada.

Modelar la movilidad dependiente del tiempo con una búsqueda de llegada
más temprana. Cada módulo se cierra una vez, por lo que la búsqueda
termina aunque el anillo tenga ciclos. Sin energía las puertas internas
con lector se desbloquean; P8 siempre admite la palanca sin registro.

Usar los conteos de presencia como restricciones resueltas por
backtracking: en cada instante con lecturas completas se buscan las
asignaciones persona → módulo compatibles con los conteos exactos.

Interpretar testimonios con reglas DCG pequeñas y documentadas
(autoubicación, ubicación de terceros, clítico con antecedente,
energía, puerta exterior y tarjeta perdida). Los alias Luka, doc y
doctora se resuelven con grado posible.

### Alternativas descartadas

- Ampliar consultas_personas.pl y ubicaciones.pl: solo usaban la
  titularidad de la tarjeta y no podían combinar energía ni conteos.
  Se conservan como antecedente; el servidor no los carga.
- Guardar el estado de cada persona con assert/retract: impedía
  responder dos preguntas sobre instantáneas distintas sin
  contaminarse. El caso viaja como argumento.
- Comprender el texto libre de radio con heurísticas amplias: se
  prefirió un léxico explícito; lo no reconocido no genera afirmaciones.

### Comprobaciones

- swipl -g run_tests -t halt prolog/pruebas/pruebas_forense.pl:
  21 pruebas superadas sobre una instantánea con los datos del anexo.
- Tarjeta perdida: LP-04 (P7, 01:39:47) solo pudo usarla IV-07 bajo H;
  Petrov queda excluido de GEN en ese instante.
- Acceso denegado sin cruce: a las 02:40:30 Vidal solo pudo estar en LAB-B.
- Apagón: Kimura pudo estar en los ocho módulos a las 02:00; P4 queda
  desbloqueada durante el corte y bloqueada con energía.
- Salida sin tarjeta: P8 sostenida por la caída térmica del almacén
  entre 01:50 y 02:00, sin registro de tarjeta y con modo palanca.
- Testimonios: el anuncio de corte de las 01:47 queda como discrepancia
  temporal frente al corte de las 01:40; testimonios sintéticos
  contradichos por el sensor y por la hipótesis H.
- Terminación: búsqueda sobre el anillo con límite de tiempo, módulos
  inválidos, intervalos invertidos o excesivos y tipos desconocidos.
- Servidor por líneas: ping, who_used_card, módulo inválido,
  JSON inválido y route_possible responden sin detener el proceso.
- estacion.pl declara codificación UTF-8: SWI-Prolog advertía
  "Illegal multibyte Sequence" al cargarlo.
- where_person cita los registros cercanos de la tarjeta; un DENEGADO
  aparece como intento sin cruce y se incluye en evidence_ids.

### Límites y pendientes

La hipótesis H se declara en cada respuesta; sin ella casi ninguna
ubicación queda determinada. Los conteos se aplican solo en instantes
con lecturas de todos los módulos con sensor.
El léxico de testimonios cubre las frases del anexo y variantes simples.
Falta conectar estas preguntas a Java, a la interfaz y a las alertas.

## HAL-029 · Arranque y robustez

Fecha de registro: 2026-11-30

Rama: feature/HAL-029-arranque-y-robustez

### Decisiones y pruebas

- **Arranque.** Se eligió un script de PowerShell que compila e inicia los
  componentes y puede preparar una base dedicada en una instancia PostgreSQL
  en ejecución. Se descartó aplicar las doce migraciones en una sola pasada.
  La migración 010 exige que Java y Haskell hayan importado la evidencia
  entre las migraciones 009 y 010. La importación desde cero registró ocho
  fuentes, 56 eventos y nueve anomalías.
- **Configuración.** Los puertos, la conexión JDBC y la ruta de SWI-Prolog
  se obtienen de la configuración del proceso. La prueba con una base de
  nombre distinto reveló que el permiso de conexión en SQL 005 apuntaba a
  `halley7`. Se ajustó esa sentencia para conceder el mismo permiso en la
  base de la sesión. Las instalaciones existentes conservan el permiso
  que ya recibieron.
- **Contexto compartido.** Se fijó `integration_id` para comparar las
  consultas, pues resolver la integración activa en cada solicitud
  permitiría que dos peticiones cercanas consulten publicaciones distintas.
  Dos investigadores ejecutaron la misma consulta térmica mientras avanzaba
  la publicación y obtuvieron los mismos hallazgos, evidencia y límites.
- **Recuperación.** Se terminó el simulador con tres lecturas en disco y se
  reinició con cero lecturas nuevas. El reenvío de los mismos bytes se
  reconoció como duplicado. Se bloqueó la publicación para interrumpir un
  trabajador con una reserva activa y se adelantó el vencimiento en la base
  de prueba. Dos trabajadores recuperaron la reserva y publicaron tres
  eventos, uno por UUID, con sus registros originales vinculados.
- **Exportación.** El control de impresión se habilita cuando el informe
  está cargado. Se exportó un informe de 33 páginas con Chromium y se
  comprobó que incluyera cronología, anomalías, respuestas y su evidencia.

## HAL-030 — Servicio Java para preguntas forenses

Fecha de registro: 2026-11-30
Rama: feature/HAL-030-servicio-forense-java
Estado: consultas y alertas forenses comprobadas contra PostgreSQL

### Decisiones

Crear ForensicQueryService para los cinco tipos de HAL-027.
Java no interpreta la evidencia: arma la instantánea, delega en Prolog,
valida el contrato y guarda solicitud, respuesta y propietario en la
misma transacción.

La instantánea incluye puertas, personal con sus accesos y los eventos
de tipos conocidos. Los eventos sin hora conservan su texto temporal y
el año de contexto, tomado de la primera hora exacta de la integración.

Exponer POST /api/forensic-queries y reevaluar estas preguntas en
AlertWorker con el mismo servicio.

### Alternativas descartadas

- Un endpoint por tipo de pregunta: duplicaba validación y guardado;
  se eligió un único endpoint con type y parameters validados.
- Reenviar el JSON de parámetros tal como llega: permitía campos
  extra en la solicitud guardada. Se reconstruye solo con los campos
  conocidos.

### Comprobaciones

- Compilación de todas las clases con javac y Jackson.
- Base de prueba con las migraciones 001 a 012 y los datos del anexo
  cargados como eventos de una integración completada.
- who_used_card, where_person, door_opened, testimony_check y
  who_in_module responden y quedan guardadas en consulta_ejecucion.
- Módulo inválido rechazado por Prolog e intervalo invertido rechazado
  por Java, ambos como IllegalArgumentException (HTTP 400).
- Suscripción a who_in_module EXT; al publicar una integración hija con
  un cruce sintético por P8, AlertWorker creó una única alerta 1 → 2.

### Límites y pendientes

La ruta de swipl sigue fija como en los demás servicios; el arranque
unificado (colaborador 3) debe externalizarla.
Las preguntas usan la vista original; las correcciones (colaborador 2)
deberán llegar a la instantánea antes de enviarla a Prolog.


## HAL-031 — Preguntas forenses en la interfaz Elm

Fecha de registro: 2026-11-30
Rama: feature/HAL-031-consultas-forenses-elm
Estado: interfaz compilada; resúmenes comprobados con respuestas reales

### Decisiones

Añadir a Investigation.elm los cinco tipos de pregunta forense con
campos propios: módulo, tarjeta, puerta, instante o intervalo.

Escribir las horas como AAAA-MM-DD HH:MM[:SS] en UTC y convertirlas a
segundos POSIX con funciones puras (días civiles de Hinnant), sin
depender de la zona horaria del navegador.

Mostrar un resumen por tipo de respuesta con decodificadores propios,
los avisos del razonamiento y, debajo, el detalle completo en JSON.
Si un decodificador falla, el resumen lo indica y el detalle se
conserva.

### Alternativas descartadas

- Pedir los instantes como epoch, igual que la consulta térmica: era
  propenso a errores durante la demostración.
- Usar Time.Posix con la zona local: el caso está en UTC y la zona del
  equipo cambiaría la pregunta enviada.

### Comprobaciones

- elm make de Main.elm, Report.elm e Investigation.elm sin errores.
- En elm repl: 2041-06-14 01:39:47 → 2254786787 y de vuelta; también
  1970-01-01 y el 29 de febrero de 2024. Un formato incompleto
  devuelve Err.
- forensicSummary sobre las respuestas de Prolog de los cinco tipos:
  tarjeta perdida con candidato IV-07, DENEGADO como intento sin cruce,
  caída térmica de P8 y discrepancia temporal del corte.

### Límites y pendientes

Las listas de tarjetas y puertas del formulario son fijas, como la de
módulos ya existente. La suscripción a alertas reutiliza el botón
existente, que también sirve para las preguntas forenses.

## HAL-028 — Correcciones versionadas y custodia

Fecha de registro: 2026-11-30
Rama: feature/HAL-028-correcciones-versionadas
Estado: base de datos comprobada con psql; servicios Java compilados

### Decisiones

Registrar cada corrección como una fila inmutable aparte (agencia,
motivo, objetivo y datos de aplicación en JSON). La evidencia original
nunca se modifica: los triggers de custodia de HAL-005 se reutilizan
sobre las tablas nuevas.

Materializar la vista corregida como una integración hija de la
original. Se hereda la evidencia con SnapshotRepository.inherit y la
corrección se aplica solo sobre la copia. La integración original y sus
eventos quedan intactos, de modo que las vistas original y corregida
coexisten y se pueden comparar.

Formalizar la revisión como una fila con identidad propia, no como la
etiqueta integration:N. Cada revisión identifica la integración, la
versión de referencias y la vista, y se sella con el hash SHA-256 de su
contenido observable (vista, integración y la secuencia ordenada de sus
eventos). El sello hace la revisión comprobable además de protegerla
con los triggers de inmutabilidad.

Reconstruir una respuesta histórica reejecutando su solicitud exacta
contra el motor sobre la misma integración, y comparar el desenlace, los
hallazgos y la evidencia con los guardados. Recuperar el texto no
demuestra el cálculo; reejecutarlo sí. Si el motor no reproduce la
conclusión, la discrepancia se declara y se conserva la respuesta
original entregada.

Aplicar la corrección de reloj solo a los eventos de tarjeta del lector
indicado, desplazando su tiempo y anotando el supuesto. Los demás
objetivos se registran, pero no desplazan tiempos hasta acordar su
interpretación con el colaborador 1.

### Alternativas descartadas

- Modificar los eventos de la integración original para aplicar la
  corrección: viola la custodia. La corrección vive aparte y la vista
  corregida es una integración nueva.
- Guardar la revisión como una cadena integration:N calculada al vuelo:
  no es inmutable ni comprobable. Se guarda una fila sellada con hash.
- Considerar reconstruida una respuesta por recuperar su texto: no
  prueba el cálculo. Se reejecuta la solicitud y se comparan resultados.

### Comprobaciones

- Migración 013 aplicada en orden tras 001-012 sobre una base con una
  integración completada: sin errores.
- verificar_correcciones.sql: ocho comprobaciones superadas —
  corrección registrada, objetivo inválido rechazado, corrección
  protegida ante UPDATE, revisión publicada, vista inválida rechazada,
  revisión protegida ante DELETE y sello con formato de hash válido.
- Triggers de inmutabilidad: UPDATE y DELETE rechazados sobre
  halley.correccion y halley.revision con el mensaje de custodia.
- CHECK de objetivo y de vista: valores fuera del conjunto permitido
  rechazados.
- Java: CorrectionService, RevisionQueryService e InvestigationEndpoints
  compilan con javac 21 contra las clases del proyecto.

### Límites y pendientes

La compilación de Corrections.elm no se ejecutó en este entorno porque
el registro de paquetes de Elm no era accesible; el módulo usa un
subconjunto de las API ya empleadas por Investigation.elm y debe
compilarse con elm make en el entorno del equipo antes de fusionar.

El ajuste de los objetivos identidad_tarjeta y temperatura_sensor se
registra pero todavía no desplaza evidencia; su efecto sobre las
inferencias se acordará con el colaborador 1. Falta coordinar cómo la
vista corregida llega al evaluador de alertas.
