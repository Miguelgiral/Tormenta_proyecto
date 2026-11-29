-- HAL-005: comprobaciones reversibles de custodia.
BEGIN;

DO $$
DECLARE
    fuente_prueba BIGINT;
    contenido_prueba BYTEA := convert_to('evidencia de prueba', 'UTF8');
BEGIN
    -- Rechazar un hash que no corresponde al contenido.
    BEGIN
        INSERT INTO halley.fuente (nombre, tipo, contenido, sha256)
        VALUES (
            'prueba-invalida.txt',
            'evidencia',
            contenido_prueba,
            repeat('0', 64)
        );

        RAISE EXCEPTION 'FALLO: se acepto un hash incorrecto';
    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE 'OK: hash incorrecto rechazado';
    END;

    -- Una fuente con hash correcto sí debe poder insertarse.
    INSERT INTO halley.fuente (nombre, tipo, contenido, sha256)
    VALUES (
        'prueba-valida.txt',
        'evidencia',
        contenido_prueba,
        encode(pg_catalog.sha256(contenido_prueba), 'hex')
    )
    RETURNING id INTO fuente_prueba;

    RAISE NOTICE 'OK: fuente con hash correcto insertada';

    BEGIN
        UPDATE halley.fuente
        SET nombre = 'nombre-alterado.txt'
        WHERE id = fuente_prueba;
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM LIKE 'Operacion UPDATE no permitida%' THEN
            RAISE NOTICE 'OK: modificacion rechazada';
        ELSE
            RAISE;
        END IF;
    END;

    -- Verificar el estado además de capturar la excepción.
    IF EXISTS (
        SELECT 1 FROM halley.fuente
        WHERE id = fuente_prueba AND nombre = 'nombre-alterado.txt'
    ) THEN
        RAISE EXCEPTION 'FALLO: la fuente fue modificada';
    END IF;

    BEGIN
        DELETE FROM halley.fuente WHERE id = fuente_prueba;
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM LIKE 'Operacion DELETE no permitida%' THEN
            RAISE NOTICE 'OK: eliminacion rechazada';
        ELSE
            RAISE;
        END IF;
    END;

    IF NOT EXISTS (
        SELECT 1 FROM halley.fuente WHERE id = fuente_prueba
    ) THEN
        RAISE EXCEPTION 'FALLO: la fuente fue eliminada';
    END IF;
END;
$$;

ROLLBACK;