-- HAL-005: integridad y protección de fuentes originales.
BEGIN;

-- sha256(bytea) es una función incorporada en PostgreSQL 18.
ALTER TABLE halley.fuente
ADD CONSTRAINT fuente_hash_contenido_correcto
CHECK (
    sha256 = encode(pg_catalog.sha256(contenido), 'hex')
);

CREATE FUNCTION halley.rechazar_modificacion_original()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION
        'Operacion % no permitida sobre %.%: evidencia original protegida',
        TG_OP, TG_TABLE_SCHEMA, TG_TABLE_NAME;
END;
$$;

CREATE TRIGGER fuente_no_modificar
BEFORE UPDATE OR DELETE ON halley.fuente
FOR EACH ROW
EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER fuente_no_truncar
BEFORE TRUNCATE ON halley.fuente
FOR EACH STATEMENT
EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER registro_original_no_modificar
BEFORE UPDATE OR DELETE ON halley.registro_original
FOR EACH ROW
EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER registro_original_no_truncar
BEFORE TRUNCATE ON halley.registro_original
FOR EACH STATEMENT
EXECUTE FUNCTION halley.rechazar_modificacion_original();

COMMIT;