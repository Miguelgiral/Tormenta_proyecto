# Halley-7 · Informe académico

Proyecto final de Paradigmas del Lenguaje · 2026-03

## Problema y arquitectura

Se reconstruye la noche del 14 de junio de 2041 a partir de seis fuentes de evidencia y dos archivos de referencia. El sistema conserva la procedencia de cada registro y permite que varios investigadores formulen preguntas sobre una integración publicada, mientras llegan nuevas lecturas.

```mermaid
flowchart LR
    A[Ocho archivos del anexo] --> H[Haskell]
    H -->|JSON normalizado| J[Java]
    E[Elm] <-->|HTTP y JSON| J
    J <-->|JSON por línea| P[Prolog]
    J <-->|JDBC y transacciones| D[(PostgreSQL)]
    S[Simulador con cola en disco] -->|HTTP JSON| J
    J <-->|Normalización de lecturas| H
```

## Responsabilidades por paradigma

| Tecnología | Capacidad | Justificación |
| --- | --- | --- |
| Haskell | C1, integración | Los tipos algebraicos modelan fuentes, eventos y problemas de validación. Las funciones de análisis y normalización se componen sobre valores, y la lectura de archivos y la salida JSON se concentran en los ejecutables. |
| Prolog | C2, consultas | Hechos y reglas expresan conexiones y relaciones entre módulos. La unificación y el retroceso permiten explorar caminos y la lista de visitados limita los ciclos. La consulta térmica usa reglas sobre las lecturas de la instantánea recibida. |
| Java | C3, C4 y C5, recepción, concurrencia y custodia | El servidor, los clientes de motores, los repositorios y los trabajadores encapsulan responsabilidades diferentes. Java coordina solicitudes concurrentes y confirma operaciones mediante transacciones de PostgreSQL. |
| Elm | C6, informe | El informe se compone mediante el modelo, los mensajes de actualización y la vista. La decodificación JSON construye los datos tipados a partir de los cuales Elm presenta cronología, problemas y respuestas con su evidencia. |
| PostgreSQL | Persistencia y restricciones | Las claves foráneas vinculan fuentes, registros, eventos y respuestas. Los roles, restricciones, hashes y disparadores protegen la evidencia original frente a cambios desde la aplicación. |

## Protocolo, datos y concurrencia

Elm envía peticiones HTTP a la API de Java. Las consultas autenticadas incluyen el token de sesión, el identificador de integración y los parámetros. Java lee los hechos de esa integración en una transacción con aislamiento `REPEATABLE READ`, construye una instantánea, consulta Prolog y persiste la solicitud y la respuesta antes de devolver el resultado. Haskell entrega JSON al importador y al trabajador de lecturas. Los mensajes de Java a Prolog están delimitados por saltos de línea y llevan versión de protocolo, operación e identificadores de correlación.

El modelo conserva las referencias de personas, tarjetas, módulos y puertas por versión. Cada fuente conserva su contenido y hash. Los registros originales identifican tramos de una fuente y se vinculan con eventos y anomalías. Las consultas almacenan la integración usada, y las sesiones controlan la propiedad de las consultas y suscripciones. Cada lectura en vivo posee un UUID estable y un estado operativo separado de su contenido original. La publicación acumula los eventos de la integración precedente y actualiza la referencia a la integración activa dentro de la misma transacción.

Para comparar respuestas concurrentes se fija el mismo `integration_id`. Una lectura posterior se incorpora a otra integración. Los identificadores de solicitud y consulta identifican ejecuciones individuales. La comparación forense incluye la conclusión, los hallazgos, la evidencia, los supuestos y las limitaciones.

Detalles en [protocolo](protocolo.md), [modelo de datos](modelo-datos.md) y [arquitectura](arquitectura.md).

## Problemas de las fuentes

| Caso | Tratamiento |
| --- | --- |
| Registro de `IV-07` repetido a las 01:20:33 | Se conserva el original y se registra el duplicado. La cronología usa una sola ocurrencia. |
| Línea de tarjetas con hora y tarjeta dañadas | Se conserva el tramo original. El sistema registra la anomalía sin fabricar una hora ni atribuir el paso a una persona. |
| Nombres como «jefe» y «Luka» y módulo `LAB_B` | Se resuelven las equivalencias conocidas durante la normalización y se conserva la procedencia. |
| Marcas temporales distintas entre radio, energía y bitácora | Las fuentes conservan sus horarios y grado de precisión. Las discrepancias se registran para que el investigador pueda valorar cada afirmación. |
| Pérdida de la tarjeta de Petrov y acceso denegado a Vidal | La bitácora, la tarjeta y el resultado del lector se conservan por separado. Una tarjeta identifica la credencial observada y un acceso denegado registra un intento. |

## Decisiones, demostración y alcance

La [bitácora técnica](bitacora-decisiones.md) recoge las decisiones fechadas, sus alternativas y las comprobaciones del equipo. El [guion de demostración](demostracion.md) reúne los pasos del arranque, las consultas y la prueba de fallas.

La importación de verificación produjo 56 eventos y 9 anomalías a partir de ocho archivos. En la prueba de recuperación, tres lecturas permanecieron en la cola local durante la caída de la API y se publicaron una sola vez tras el reinicio. Dos trabajadores recuperaron una reserva vencida y dos investigadores obtuvieron la misma conclusión con la misma evidencia en el contexto fijado.

Esta versión reúne el arranque de HAL-029 y las consultas forenses incorporadas en HAL-027, HAL-030 y HAL-031. Los investigadores pueden consultar ocupantes, ubicaciones, uso de tarjetas, aperturas de puertas y testimonios desde Elm. HAL-028 permite publicar una copia corregida conservando el original. En la prueba del reloj de P7, el ajuste de −60 segundos cambió el acceso de 01:39:47 UTC a 01:38:47 UTC en la copia.

**Uso de IA.** Se usó Codex para revisar el enunciado, preparar el arranque, elaborar las pruebas de robustez y redactar este borrador. El equipo valida las decisiones y explica sus resultados en la sustentación.
