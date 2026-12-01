# Base de datos de Halley-7

Motor utilizado: PostgreSQL 18.
Base de datos: halley7.
Esquema: halley.

## Crear la base

Conectarse a la base postgres con un usuario autorizado y ejecutar:

```sql
CREATE DATABASE halley7 ENCODING 'UTF8' TEMPLATE template0;
```

## Ejecutar los scripts

Desde la raíz del repositorio, ejecutar los archivos en este orden:

1. 001_esquema.sql
2. 002_evidencia.sql
3. 003_eventos_anomalias.sql
4. 004_custodia.sql
5. 005_permisos.sql
6. 006_usuario_java.sql
7. 007_referencias_integracion.sql
8. 008_consultas_respuestas.sql
9. 009_recepcion_vivo.sql
10. 010_publicacion_vivo.sql
11. 011_suscripciones_alertas.sql
12. 012_sesiones_investigadores.sql
13. 013_correcciones_revisiones.sql

La comprobación del procesamiento está en
verificar_procesamiento_vivo.sql.

La comprobación de las correcciones y revisiones está en
verificar_correcciones.sql. Requiere al menos una integración
completada y termina en ROLLBACK, sin dejar rastro.

Después de crear halley_java, configurar su contraseña con
\password halley_java desde una sesión administrativa de psql.

La comprobación de la importación está en verificar_importacion.sql.

Ejemplo en PowerShell con PostgreSQL instalado en Windows:

```powershell
& "C:\Program Files\PostgreSQL\18\bin\psql.exe" `
  -h 127.0.0.1 -p 5432 -U postgres -d halley7 `
  -W -v ON_ERROR_STOP=1 -f "database/001_esquema.sql"
```

Cambiar el nombre del archivo para ejecutar los scripts siguientes.

La ruta del ejecutable, el puerto y el usuario pueden variar
según la instalación local.

Cada script se ejecuta una sola vez sobre una base nueva.
No volver a ejecutar un script ya aplicado.

Los scripts usan transacciones y ON_ERROR_STOP detiene la ejecución
si ocurre un error. Ante un error, revisar su causa antes de reintentar.

## Alcance actual

Se han definido:
- Referencias versionadas de personas, tarjetas, módulos y puertas.
- Permisos de acceso por tarjeta.
- Fuentes originales y rangos de registros.
- Ejecuciones de integración.
- Eventos normalizados y sus registros de origen.
- Anomalías y sus relaciones.

Todavía no se han cargado los datos del caso ni conectado Java.

La custodia, las consultas, las suscripciones y la recepción en vivo
están implementadas. Las correcciones versionadas y las revisiones
inmutables se añaden en 013_correcciones_revisiones.sql: una corrección
se guarda aparte, la vista corregida es una integración hija y una
revisión publicada es una fila inmutable sellada con un hash.

## Credenciales

Las contraseñas no se guardan en estos scripts ni en Git.
El uso local de postgres es provisional; se crearán roles
con permisos específicos durante la implementación de custodia.

## Custodia inicial

El hash SHA-256 de cada fuente debe coincidir con su contenido.

Los triggers rechazan UPDATE, DELETE y TRUNCATE sobre fuentes
y registros originales.

El rol halley_app permite lectura e inserción, pero no modificación,
eliminación ni vaciado de fuentes. No tiene inicio de sesión.

Estas medidas restringen la aplicación; un administrador de PostgreSQL
conserva la capacidad de alterar la configuración y los datos.

Verificaciones realizadas:
- Rechazo de un hash incorrecto.
- Inserción de una fuente con hash correcto.
- Rechazo de actualización y eliminación de la fuente.
- Comprobación de permisos del rol sobre halley.fuente.

No se han comprobado todavía todos los triggers.