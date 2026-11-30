# Modelo de datos de Halley-7

Estado: modelo conceptual pendiente de implementación.
Base de datos seleccionada: PostgreSQL.
Rama: feature/HAL-002-arquitectura-contratos

## Referencias de la estación

### Persona
Identificador, nombre y cargo.

### Tarjeta
Identificador de tarjeta y persona titular.

La titularidad no demuestra quién utilizó la tarjeta en un evento.

### Módulo
Código y nombre del módulo.
EXT representa el exterior.

### Puerta
Código, módulos que conecta y existencia de lector.

### Autorización
Relación entre una tarjeta y una puerta autorizada.

Las referencias se conservan por versión para reconstruir
las interpretaciones y consultas que las utilizaron.

## Evidencia original

### Fuente
Identificador, nombre, tipo, contenido original en bytes,
hash SHA-256 y fecha de recepción.

Incluye los seis archivos de evidencia y los dos de referencia.
El contenido original no se sobrescribe.

### Registro original
Identificador, fuente y rango de bytes dentro de ella.
Puede incluir una ruta JSON para localizar un elemento.

Un registro corrupto también se conserva.
Los duplicados mantienen identificadores separados.

## Interpretación

### Ejecución de integración
Identificador, fuentes utilizadas, versión de referencias,
versión del normalizador, estado y fechas de ejecución.

### Evento normalizado
Identificador, tipo, datos interpretados y ejecución de integración.

La representación temporal conserva:
- Valor o intervalo temporal, cuando sea interpretable.
- Precisión: exacta, minuto, aproximada o desconocida.
- Texto temporal original.
- Supuestos utilizados para completar fecha o zona horaria.

### Origen de evento
Relaciona un evento con uno o varios registros originales.

### Anomalía
Identificador, categoría, descripción y decisión de tratamiento.

Se relaciona con los registros o eventos afectados.
Puede representar corrupción, duplicación, ambigüedad,
inconsistencia o contradicción.

Una anomalía no implica necesariamente excluir el evento.

## Correcciones y versiones

### Corrección
Identificador, agencia, motivo, fecha, objetivo y cambio propuesto.

Las correcciones se añaden sin modificar la evidencia original.
Su aplicación se registra de forma explícita.

### Revisión de evidencia
Identificador de un conjunto publicado e inmutable de evidencia.

Identifica:
- Eventos y anomalías incluidos.
- Versión de referencias.
- Ejecuciones de integración utilizadas.
- Correcciones disponibles para la vista corregida.

La pertenencia de eventos a una revisión se guarda explícitamente.

Una consulta selecciona la vista original o corregida.
La selección y las correcciones aplicadas quedan registradas.

## Recepción en vivo

### Lectura recibida
Identificador estable, tipo, contenido original, hash
y momento de recepción.

El identificador tiene una restricción de unicidad.

Repetir el mismo identificador y contenido confirma la recepción
existente. Reutilizarlo con otro contenido produce un conflicto.

### Trabajo de procesamiento
Lectura, estado, número de intentos y último error.

El estado de procesamiento se mantiene separado del contenido
original para permitir reintentos sin modificar la lectura.

La cola durable del simulador se conserva fuera del proceso
del servidor y se detallará al implementar la recepción.

## Investigación

### Investigador
Identificador y nombre visible.

La identificación de un investigador no sustituye
un mecanismo de autenticación.

### Revisión activa
Referencia a la revisión compartida por la investigación.

Su actualización es atómica.
Las consultas iniciadas conservan la revisión que recibieron.

### Consulta
Identificador, investigador, tipo de pregunta, parámetros,
revisión, vista y fecha de solicitud.

### Respuesta
Identificador, consulta, resultado completo, versión del motor,
estado de ejecución y fecha.

El resultado completo se conserva para recuperar exactamente
la respuesta histórica entregada.

### Evidencia de respuesta
Relaciona cada respuesta con sus registros y eventos de soporte.

### Suscripción
Investigador, consulta seguida y estado de la suscripción.

### Alerta
Suscripción, revisiones comparadas, cambio detectado y fecha.

La lectura o confirmación de una alerta se registra por separado
de su contenido.

## Informe del caso

Elm compone el informe con:
- Una revisión y una vista identificadas.
- La cronología.
- Las anomalías.
- Las consultas seleccionadas y sus respuestas.

Las respuestas históricas conservan su revisión propia.
Si difiere de la revisión del informe, se muestra explícitamente;
no se presentan como si se hubieran calculado con evidencia nueva.

## Reglas de integridad

- Cada relación utiliza claves foráneas.
- Los identificadores de lecturas son únicos.
- Los originales no admiten actualizaciones ni borrados
  desde el rol utilizado por la aplicación.
- Las correcciones no sobrescriben originales.
- Las revisiones publicadas no cambian de contenido.
- Cada respuesta identifica la evidencia utilizada.
- Los cambios de estado operativo se separan de la evidencia.
- Las operaciones relacionadas se guardan mediante transacciones.

Los permisos, restricciones, índices y mecanismos de verificación
se implementarán y comprobarán en las ramas correspondientes.
