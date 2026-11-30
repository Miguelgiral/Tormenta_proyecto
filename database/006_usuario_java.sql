-- HAL-017: cuenta de conexión de Java.
-- La contraseña se configura aparte y no se guarda en Git.

BEGIN;

CREATE ROLE halley_java
    LOGIN
    INHERIT
    NOSUPERUSER
    NOCREATEDB
    NOCREATEROLE
    NOREPLICATION
    NOBYPASSRLS
    IN ROLE halley_app;

COMMIT;