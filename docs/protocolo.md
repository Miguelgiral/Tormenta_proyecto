# Protocolo de comunicación de Halley-7

Estado: contrato inicial pendiente de implementación.
Versión del protocolo: 1
Rama: feature/HAL-002-arquitectura-contratos

## Objetivo

Definir cómo intercambian solicitudes, respuestas y errores
los componentes del sistema.

## Formatos y convenciones

- Los mensajes se codifican en UTF-8.
- Los datos estructurados se representan mediante JSON.
- Las fechas normalizadas utilizan ISO 8601 en UTC y terminan en Z.
- Los identificadores se representan como cadenas.
- Los identificadores de ejemplo son ilustrativos.
- Los campos obligatorios no pueden omitirse ni contener null.
- Los campos opcionales se omiten cuando no tienen valor.
- Una cadena vacía no sustituye un dato desconocido.
- El contenido original se conserva separado de su interpretación.

Una hora incompleta, aproximada o inválida no se convierte
silenciosamente en una fecha exacta. Su interpretación debe
conservar la precisión, las suposiciones y las anomalías.

## Identificadores

| Campo | Propósito |
|---|---|
| request_id | Relacionar una solicitud con su respuesta |
| reading_id | Reconocer una lectura y sus reintentos |
| source_id | Identificar una fuente recibida |
| record_id | Identificar un registro original |
| event_id | Identificar un evento normalizado |
| revision_id | Identificar un conjunto publicado de evidencia |
| query_id | Identificar una consulta almacenada |
| investigator_id | Identificar al investigador |
| subscription_id | Identificar una suscripción |
| alert_id | Identificar una alerta |
| correction_id | Identificar una corrección |

Un reintento de una lectura conserva su reading_id.
Una solicitud repetida con el mismo identificador y contenido
no debe crear una segunda operación.

Si se reutiliza un identificador con contenido diferente,
el receptor devuelve un conflicto y conserva el registro del problema.

## Solicitudes internas

Java se comunica con Haskell y Prolog mediante una solicitud JSON
completa por línea. Los saltos de línea dentro de cadenas se escapan.

Todas las solicitudes internas utilizan este sobre:

```json
{
  "protocol_version": 1,
  "request_id": "req-ejemplo-001",
  "operation": "nombre_operacion",
  "payload": {}
}
```

El contenido de payload depende de la operación.

## Respuestas internas satisfactorias

```json
{
  "protocol_version": 1,
  "request_id": "req-ejemplo-001",
  "status": "ok",
  "payload": {}
}
```

status describe la ejecución de la operación.
No expresa si una hipótesis forense es verdadera o falsa.

## Respuestas internas de error

```json
{
  "protocol_version": 1,
  "request_id": "req-ejemplo-001",
  "status": "error",
  "error": {
    "code": "INVALID_REQUEST",
    "message": "Falta el campo operation.",
    "retryable": false
  }
}
```

Si el mensaje no permite recuperar request_id, el campo se omite
en la respuesta de error.

## Códigos comunes de error

| Código | Significado |
|---|---|
| INVALID_JSON | No se pudo interpretar el mensaje JSON |
| INVALID_REQUEST | Faltan campos o tienen un formato incorrecto |
| UNSUPPORTED_VERSION | La versión del protocolo no está soportada |
| UNKNOWN_OPERATION | La operación solicitada no existe |
| NOT_FOUND | El recurso solicitado no existe |
| IDENTIFIER_CONFLICT | Un identificador se reutilizó con otro contenido |
| TIMEOUT | La operación superó el tiempo permitido |
| COMPONENT_UNAVAILABLE | Un componente necesario no está disponible |
| INTERNAL_ERROR | Se produjo un error inesperado |

Los diagnósticos técnicos se registran por separado.
Las respuestas no incluyen credenciales ni trazas internas.

## Diferencia entre anomalías y errores

Un registro de evidencia corrupto es una anomalía de integración.
Su presencia no debe impedir procesar los demás registros válidos.

Una solicitud que incumple el protocolo es un error de comunicación.

Una consulta sin evidencia suficiente es un resultado forense
indeterminado, no un error de comunicación.

## HTTP entre Elm y Java

Las solicitudes y respuestas con cuerpo JSON utilizan:

Content-Type: application/json

Se emplean los siguientes estados HTTP:

| Estado | Uso |
|---|---|
| 200 | Lectura u operación completada |
| 201 | Recurso creado |
| 400 | Solicitud inválida |
| 404 | Recurso inexistente |
| 409 | Conflicto de identificador o revisión |
| 503 | Servicio temporalmente no disponible |
| 504 | Tiempo de espera agotado |

Los cuerpos de error utilizan el objeto error definido en este
documento y un request_id cuando esté disponible.

Las rutas y los payloads específicos se definirán en las
secciones siguientes.

## Integración de fuentes: Java → Haskell

Operación: integrate_source

Java envía el contenido original codificado en Base64 para conservar
sus bytes, junto con el identificador y nombre de la fuente.

Ejemplo de solicitud:

```json
{
  "protocol_version": 1,
  "request_id": "req-integracion-001",
  "operation": "integrate_source",
  "payload": {
    "source_id": "fuente-001",
    "filename": "tarjetas.csv",
    "content_base64": "Y29udGVuaWRv",
    "reference_revision_id": "referencias-001"
  }
}
```

El contenido Base64 del ejemplo es ilustrativo.
No representa el archivo tarjetas.csv del caso.

reference_revision_id identifica las referencias de personas
y estación que Haskell debe tener cargadas antes de integrar.

Si esas referencias no están disponibles, la operación devuelve
NOT_FOUND. El contrato de carga de referencias se definirá
antes de implementar el integrador.

### Resultado

Haskell devuelve:

- source_id: fuente procesada.
- normalizer_version: versión del normalizador.
- records: registros originales identificados por su posición.
- events: eventos normalizados vinculados a esos registros.
- issues: problemas detectados y sus motivos.

La posición de cada registro debe permitir localizarlo en la fuente.
Para texto se utilizarán rangos de bytes; para JSON se podrá añadir
una ruta al elemento correspondiente.

Los identificadores de registros y eventos deben ser estables
al repetir la integración de la misma fuente con la misma
versión del normalizador y las mismas referencias.

### Tratamiento de problemas

- Un registro corrupto se conserva y recibe una anomalía.
- Un duplicado conserva ambos registros y señala la relación.
- Una contradicción conserva los eventos y las fuentes implicadas.
- Una identidad ambigua conserva los candidatos y la incertidumbre.
- Una fecha aproximada conserva su precisión.
- Ningún problema se corrige modificando el contenido original.

La integración de una fuente puede terminar correctamente
aunque contenga registros inválidos.

Los problemas que requieren comparar distintas fuentes se evalúan
durante la construcción de la revisión conjunta de evidencia.

## Consultas forenses: Java → Prolog

Operación: evaluate_query

Java entrega una pregunta estructurada y una instantánea de evidencia.
Prolog evalúa únicamente los datos recibidos en esa solicitud,
sin depender de hechos modificables de consultas anteriores.

Ejemplo de solicitud:

```json
{
  "protocol_version": 1,
  "request_id": "req-consulta-001",
  "operation": "evaluate_query",
  "payload": {
    "query_id": "consulta-001",
    "revision_id": "revision-001",
    "view": "original",
    "question": {
      "type": "route_possible",
      "parameters": {
        "from": "DOR",
        "to": "GEN",
        "available_seconds": 360
      }
    },
    "snapshot": {
      "references": [],
      "events": [],
      "issues": []
    }
  }
}
```

Los datos de snapshot del ejemplo están vacíos para mostrar
la estructura del mensaje. No permiten resolver el caso.

Los formatos de referencias, eventos y anomalías se definirán
en el modelo de datos y en los contratos de cada tipo de registro.

### Preguntas admitidas inicialmente

| Tipo | Pregunta |
|---|---|
| route_possible | ¿Es posible un recorrido en el tiempo disponible? |
| possible_locations | ¿Dónde pudo estar una persona a una hora dada? |
| possible_occupants | ¿Quién pudo estar en un módulo durante un intervalo? |
| possible_card_users | ¿Quién pudo utilizar una tarjeta en un evento? |

Cada tipo tendrá parámetros y reglas de validación propios,
definidos antes de implementar su evaluación.

### Resultado forense

Una respuesta satisfactoria de protocolo contiene:

- query_id.
- revision_id.
- view: original o corrected.
- outcome: resultado forense.
- findings: conclusiones estructuradas.
- evidence_ids: registros y eventos que sostienen las conclusiones.
- assumptions: supuestos utilizados.
- limitations: restricciones o información faltante.
- inference_version: versión del motor de inferencia.

Los resultados posibles son:

| outcome | Significado |
|---|---|
| supported | La evidencia sostiene la proposición consultada |
| contradicted | La evidencia permite descartar la proposición |
| undetermined | La evidencia no permite decidir |
| alternatives | Existen candidatos o posibilidades que deben detallarse |

Estos resultados se aplicarán según el tipo de pregunta.
Una lista de candidatos vacía no implica automáticamente
que una proposición sea falsa.

### Terminación y fallas

Las búsquedas de recorridos controlan los módulos visitados
y aplican los límites temporales de la pregunta.

El motor también establece límites de recursos.
Si se alcanza uno sin completar la evaluación, devuelve un error
explícito y no presenta el resultado parcial como conclusión completa.

Java controla el tiempo de espera del proceso.

### Determinismo

La misma pregunta sobre la misma instantánea, vista y versión
del motor debe producir el mismo resultado forense.

Las listas de candidatos y evidencias utilizan un orden estable.
Los identificadores de solicitud no forman parte de la conclusión.

## Contrato implementado del servidor Prolog — versión 0.2.0

El servidor recibe y responde un JSON por línea.

Operaciones implementadas:
- ping.
- evaluate_query con question.type igual a route_possible.

Para evaluar recorridos, payload.snapshot incluye:

- topology_complete: booleano que declara si el mapa está completo.
- doors: lista de puertas con code, from, to, reader y evidence_id.

Cada ruta devuelta incluye sus puertas y referencias de evidencia.

Una ruta encontrada produce supported.
Sin ruta y con mapa completo, produce contradicted.
Sin ruta y con mapa incompleto, produce undetermined.
Un módulo no representado produce undetermined.

Las conclusiones se refieren a posibilidad física.
No incluyen permisos, energía ni identidad del portador.

El servidor conserva request_id en los errores cuando puede recuperarlo.
Una entrada JSON inválida no detiene las solicitudes siguientes.
El cálculo de recorridos tiene un límite de dos segundos.

Los campos revision_id y view identifican la instantánea recibida.
Prolog no verifica su existencia en PostgreSQL ni aplica correcciones:
esa responsabilidad corresponde al proveedor de la instantánea.

Este contrato concreta la operación de recorridos.
Las demás preguntas aún no están disponibles mediante JSON.

## Preguntas forenses del servidor Prolog — versión 0.4.0 (HAL-027)

Además de route_possible y temperature_below, evaluate_query admite:

| type | Pregunta | parameters |
|---|---|---|
| who_in_module | ¿Quién pudo estar en un módulo durante un intervalo? | module, from_epoch, to_epoch |
| where_person | ¿Dónde pudo estar una persona en un instante? | card, at_epoch |
| who_used_card | ¿Quién pudo usar una tarjeta en un intervalo? | card, from_epoch, to_epoch |
| door_opened | ¿Se abrió una puerta en un intervalo? | door, from_epoch, to_epoch |
| testimony_check | ¿Concuerdan los testimonios con los instrumentos? | from_epoch, to_epoch |

Los instantes son segundos POSIX en UTC. Un intervalo debe cumplir
from_epoch <= to_epoch y durar como máximo tres días.
Un módulo inexistente, un intervalo inválido o un tipo desconocido
producen INVALID_REQUEST. Cada evaluación tiene un límite de 4 segundos.

### Instantánea

payload.snapshot contiene:

- doors: code, from, to, reader, evidence_id.
- personnel: card, name, role, accesses (lista de puertas), evidence_id.
- events: un objeto por evento normalizado con evidence_id, type,
  start, end (segundos o null), precision y los campos de su tipo:
  - card_access: card, door, from, to, result (OK o DENEGADO).
  - power_cut: affected. power_restored: sin campos.
  - presence_reading: module, people. presence_unavailable.
  - temperature_reading: sensor, celsius.
  - radio_message: speaker, message.
  - logbook_entry: message; si la hora es desconocida, original_time
    y context_year.

Un tipo de evento no reconocido se ignora y no se cita como evidencia.

### Respuesta

Además de los campos comunes, la respuesta incluye warnings: avisos
del razonamiento (por ejemplo, conteos de presencia incompatibles
con la hipótesis H). Todas las evidence_ids citadas pertenecen a la
instantánea recibida.

Significado de outcome por tipo:

| type | supported | contradicted | undetermined |
|---|---|---|---|
| who_in_module | Hubo alguien: conteo > 0 o cruce registrado | Nadie pudo estar | No se puede decidir |
| where_person | Un único módulo posible | Ningún módulo posible | Varios módulos posibles |
| who_used_card | Cada uso tiene un único candidato | Algún uso sin candidatos | Varios candidatos o sin usos |
| door_opened | Registro de tarjeta o caída térmica | Puerta bloqueada y sin registro | Sin evidencia suficiente |
| testimony_check | Testimonios compatibles | Alguno contradicho o desfasado | Sin testimonios contrastables |

Cada conclusión distingue tres niveles: evidencia dura (sensores,
energía, registros), hipótesis H (cada tarjeta no reportada perdida la
porta su titular) y testimonios (indicios). Los estados por persona o
módulo son possible o excluded; un excluded indica si se debe a
hard_evidence o a under_hypothesis.

### HTTP: POST /api/forensic-queries (HAL-030)

Requiere Authorization: Bearer con la sesión del investigador.

```json
{
  "integration_id": 1,
  "type": "who_used_card",
  "parameters": { "card": "LP-04", "from_epoch": 2254780800, "to_epoch": 2254791600 }
}
```

Java valida el tipo y los parámetros, reenvía solo los campos conocidos,
construye la instantánea (puertas, personal con accesos y eventos de la
integración) en una transacción REPEATABLE READ y guarda solicitud y
respuesta exactas antes de responder con HTTP 201.
Una pregunta rechazada por Prolog con INVALID_REQUEST responde HTTP 400.

El evaluador de alertas repite la misma pregunta sobre cada
publicación posterior y crea una alerta solo para el investigador
suscrito cuando cambian outcome, findings, evidence_ids,
assumptions o limitations.

## Ejecutable Haskell

Uso:
halley-integrador DIRECTORIO AAAA-MM-DD

Lee los ocho archivos del directorio indicado.
La fecha proporciona contexto a las fuentes sin fecha completa.

En caso satisfactorio devuelve un único documento JSON con:
protocol_version, status, context_date, references, sources,
timeline, undated e issues.

Los campos opcionales de esta salida pueden contener null.
Los intervalos utilizan end_exclusive.
Los rangos de bytes también tienen límite final exclusivo.

Los errores de entrada/salida y referencias inválidas producen
status igual a error y un código de salida distinto de cero.

Este ejecutable procesa un lote por ejecución.
No implementa todavía el contrato integrate_source por línea.