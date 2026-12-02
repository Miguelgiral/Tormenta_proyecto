# Base de datos de Halley-7

Motor utilizado: PostgreSQL 18.
Base de datos: halley7.
Esquema: halley.

## Crear la base

Conectarse a la base postgres con un usuario autorizado y ejecutar:

```sql
CREATE DATABASE halley7 ENCODING 'UTF8' TEMPLATE template0;
```

## Inicialización con el script de arranque

El [arranque del proyecto](../README.md#arranque-local-en-windows) crea la
base si hace falta y aplica las migraciones. PostgreSQL debe estar en ejecución.
Los roles `halley_app` y `halley_java` se crean en la instancia, por lo que
para ensayar una instalación nueva usa una instancia de prueba aislada.

## Orden de inicialización manual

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
   - Antes de continuar, configurar la contraseña de `halley_java` con
     `\password halley_java` desde una sesión administrativa. Compilar Haskell
     y Java, y ejecutar `halley.EvidenceImporter` con la ruta al integrador.
     La migración 010 usa la integración histórica que crea este paso.
10. 010_publicacion_vivo.sql
11. 011_suscripciones_alertas.sql
12. 012_sesiones_investigadores.sql
13. 013_correcciones_revisiones.sql
14. 014_correccion_reloj_restringida.sql
15. 015_proteger_contenido_revisiones.sql

La comprobación del procesamiento está en
verificar_procesamiento_vivo.sql.

La comprobación de las correcciones y revisiones está en
`verificar_correcciones.sql`. Requiere al menos una integración completada
y revierte sus datos de prueba al terminar.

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

Los scripts usan transacciones por migración. Si una falla, revisar su causa
y retomar el orden manual a partir de la primera migración sin confirmar.

## Alcance actual

Se han definido:
- Referencias versionadas de personas, tarjetas, módulos y puertas.
- Permisos de acceso por tarjeta.
- Fuentes originales y rangos de registros.
- Ejecuciones de integración.
- Eventos normalizados y sus registros de origen.
- Anomalías y sus relaciones.

La base guarda importaciones, consultas, suscripciones y publicaciones
en vivo. La migración 013 añade las correcciones versionadas y las
revisiones inmutables de HAL-028. Cada corrección se guarda por separado,
la vista corregida se registra como una integración hija y cada revisión
publicada se sella con un hash.

## Credenciales

Las contraseñas no se guardan en estos scripts ni en Git.
La inicialización usa una cuenta administradora. Java se conecta con
`halley_java`, que hereda los permisos de `halley_app`.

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
