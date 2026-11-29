# Arquitectura de Halley-7

Estado: diseño inicial pendiente de implementación.
Rama: feature/HAL-002-arquitectura-contratos

## Objetivo

Construir un sistema forense que integre evidencia histórica y en vivo,
responda consultas justificadas y permita reconstruir las respuestas
sin modificar la evidencia original.

## Tecnologías

El sistema utiliza Haskell, Prolog, Java, Elm y PostgreSQL.

## Responsabilidades

### Haskell — C1: integrar la evidencia

Entrada:
- Las seis fuentes de evidencia.
- Las referencias personal.csv y estacion.csv.
- Lecturas nuevas pendientes de normalización.

Procesamiento:
- Interpretar y validar los registros.
- Normalizar fechas a UTC, identidades y módulos.
- Detectar duplicados, registros corruptos y contradicciones.
- Conservar la referencia al contenido original.
- Construir una línea de tiempo sin ocultar incertidumbres.

Salida:
- Eventos normalizados.
- Problemas detectados, con sus motivos y registros de origen.

La lógica de transformación utilizará funciones puras y tipos
algebraicos. La lectura y la comunicación estarán separadas
del núcleo de procesamiento.

### Prolog — C2: responder a los investigadores

Entrada:
- Una pregunta estructurada.
- Un conjunto de evidencia identificado por una versión.
- Las referencias de personas, puertas y módulos.

Procesamiento:
- Evaluar ubicaciones y recorridos posibles.
- Considerar tiempos de desplazamiento y condiciones de las puertas.
- Distinguir al titular de una tarjeta de su posible usuario.
- Distinguir resultados demostrados, incompatibles e indeterminados.
- Controlar ciclos y límites de búsqueda.

Salida:
- Una respuesta estructurada.
- Los identificadores de las evidencias utilizadas.
- Los supuestos y límites de la conclusión.
- Un resultado explícito si faltan datos o se alcanza un límite.

### Java — C3, C4 y C5

Entrada:
- Archivos originales y lecturas del simulador.
- Resultados de normalización de Haskell.
- Consultas, suscripciones y correcciones.

Procesamiento:
- Ejecutar el simulador a velocidad configurable.
- Guardar lecturas de forma durable antes de confirmar su recepción.
- Coordinar reintentos y recuperación ante fallas.
- Atender investigadores y gestionar alertas.
- Asignar versiones de evidencia a las consultas.
- Custodiar originales y registrar correcciones por separado.
- Guardar preguntas, respuestas y sus evidencias.

Salida:
- Confirmaciones de recepción.
- Cronología y respuestas para los investigadores.
- Alertas asociadas a suscripciones.
- Datos versionados para el informe y la auditoría.

El diseño utilizará clases e interfaces con responsabilidades
separadas para recepción, consultas, persistencia y custodia.

### Elm — C6: producir el informe del caso

Entrada:
- La cronología de una versión de evidencia.
- Los problemas encontrados en las fuentes.
- Las preguntas y respuestas con sus evidencias.

Procesamiento:
- Validar que los datos del informe correspondan a la misma versión.
- Organizar la cronología y las anomalías.
- Componer las secciones de preguntas, respuestas y evidencias.
- Gestionar los estados de carga, error y presentación.

Salida:
- Un informe del caso consultable y preparado para impresión.

Elm también proporcionará la interfaz de investigación.
La composición del informe se implementará en Elm para que
su responsabilidad exceda la presentación de resultados.

## Base de datos: PostgreSQL

PostgreSQL almacenará las referencias, originales, eventos,
anomalías, correcciones, versiones, consultas, respuestas
y suscripciones.

Se elige por su soporte de:
- Transacciones para guardar operaciones relacionadas.
- Claves y restricciones para mantener relaciones coherentes.
- Control de concurrencia y lecturas consistentes.
- Roles y permisos para restringir modificaciones.
- Recuperación de datos confirmados mediante su registro transaccional.

Estas características requieren configuración y lógica de aplicación;
no garantizan por sí solas la custodia ni la ausencia de pérdidas.

Java será el único componente con acceso directo a PostgreSQL.

La creación del esquema y su integración se realizarán
en feature/HAL-004-modelo-datos.

## Comunicación entre componentes

### Elm y Java

Elm se comunica con Java mediante HTTP y mensajes JSON.

Java expone operaciones para:
- Consultar la cronología y las anomalías.
- Enviar preguntas y recuperar sus respuestas.
- Registrar suscripciones y consultar alertas.
- Obtener los datos necesarios para componer un informe.
- Registrar correcciones mediante una operación específica.

Elm consultará periódicamente las alertas pendientes.
Cada alerta tendrá un identificador para evitar mostrarla repetida.

### Java, Haskell y Prolog

Java inicia y supervisa los procesos de Haskell y Prolog.

La comunicación utiliza JSON delimitado por líneas:
cada línea contiene un mensaje JSON completo.

- La entrada estándar recibe solicitudes.
- La salida estándar entrega respuestas del protocolo.
- La salida de error contiene los diagnósticos.
- Cada solicitud incluye un identificador.
- Cada respuesta conserva el identificador de su solicitud.
- Java controla los tiempos de espera y detecta procesos caídos.

Haskell y Prolog reciben los datos necesarios desde Java.
No acceden directamente a PostgreSQL.

El formato de los mensajes se definirá en docs/protocolo.md.

## Diagrama de componentes

```mermaid
flowchart TD
    O[Ocho archivos originales] --> J[Java: recepción y custodia]
    S[Simulador Java] --> J
    J <--> DB[(PostgreSQL)]
    J --> H[Haskell: integración]
    H --> J
    J --> P[Prolog: consultas]
    P --> J
    E[Elm: investigación e informe] <-->|HTTP y JSON| J
```

## Flujo de integración histórica

1. Java conserva el contenido original de cada archivo y calcula su hash.
2. Java solicita a Haskell su interpretación y validación.
3. Haskell devuelve eventos normalizados y problemas detectados.
4. Java guarda los resultados vinculados a sus registros originales.
5. Java publica una nueva versión de evidencia cuando la integración
   correspondiente ha terminado correctamente.

Los registros inválidos permanecen disponibles con su contenido
original y el motivo por el que no se incorporaron a la cronología.

## Flujo de lecturas en vivo

1. El simulador asigna un identificador estable a cada lectura.
2. El simulador guarda la lectura en una cola local durable antes de enviarla.
3. Java registra la lectura en PostgreSQL y confirma la transacción.
4. Java confirma la recepción al simulador.
5. El simulador marca la lectura como entregada.
6. Java solicita la normalización a Haskell.
7. El resultado se incorpora a una nueva versión de evidencia.

Si no llega la confirmación, el simulador reintenta con el mismo
identificador. La recepción reconoce ese identificador para evitar
duplicar la lectura por un reintento.

El simulador se ejecutará como proceso independiente del servidor Java,
de modo que pueda conservar lecturas mientras el servidor esté detenido.

Si Haskell falla, las lecturas recibidas permanecen pendientes.
Si el servidor o PostgreSQL no están disponibles, el simulador conserva
las lecturas sin confirmar y reintenta su envío.

Esta recuperación cubre interrupciones de procesos y servicios.
No contempla la destrucción simultánea de todos los medios de almacenamiento.

## Flujo de una consulta

1. Elm envía una pregunta estructurada y el contexto de investigación.
2. Java fija la versión de evidencia y la vista original o corregida.
3. Java entrega a Prolog la pregunta y la evidencia de esa versión.
4. Prolog devuelve el resultado con sus evidencias y límites.
5. Java guarda la pregunta y la respuesta antes de entregarlas a Elm.

Un error o un límite de tiempo produce una respuesta explícita.
No se presenta como una conclusión sobre lo ocurrido en la estación.

## Consistencia entre investigadores

Las consultas se realizan dentro de una revisión de investigación
identificada por una versión de evidencia.

Los investigadores que trabajan sobre la misma revisión consultan
el mismo conjunto de datos, aunque se reciban lecturas nuevas.

La revisión activa permanece fija hasta que se solicite avanzar
a una versión más reciente. Java realiza ese cambio de forma atómica.

Una consulta conserva la revisión asignada al comenzar.
Las respuestas muestran la revisión utilizada.

Dos preguntas equivalentes sobre la misma revisión y vista deben
producir el mismo resultado. El orden de las evidencias y resultados
se normalizará para que la respuesta sea determinista.

La recepción de nuevas lecturas continúa mientras se consulta
una revisión anterior.

## Alertas

Una suscripción vincula un investigador con una pregunta anterior.

Cuando se publica una versión nueva, Java vuelve a evaluar
las preguntas suscritas y compara el resultado y sus evidencias
con la evaluación anterior.

Si existen cambios relevantes, registra una alerta para
el investigador suscrito, indicando las versiones comparadas.

Elm consulta y presenta las alertas de ese investigador.

## Custodia y reconstrucción

Los originales y las correcciones se almacenan por separado.

Cada respuesta conserva:
- La pregunta y sus parámetros.
- La revisión y la vista utilizadas.
- El resultado completo entregado.
- Los identificadores de las evidencias.
- Las correcciones aplicadas.
- Las versiones del normalizador y del motor de inferencia.

Los datos necesarios para recuperar una respuesta histórica
se conservarán en PostgreSQL. La recuperación de la respuesta
almacenada se distinguirá de una nueva ejecución del motor.

Los permisos, restricciones y verificaciones de integridad
se concretarán durante la implementación de la custodia.

## Arranque

Un script documentado iniciará los servicios y componentes
sin requerir que el usuario los conecte manualmente.

La implementación y comprobación del arranque unificado
se realizarán en su rama correspondiente.