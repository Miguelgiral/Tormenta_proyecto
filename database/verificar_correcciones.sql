-- HAL-028: comprobaciones reversibles de correcciones y revisiones.
-- Se ejecuta sobre una base con al menos una integración completada.
-- Termina en ROLLBACK: no deja rastro.
BEGIN;

DO $$
DECLARE
    integracion_prueba BIGINT;
    version_prueba BIGINT;
    correccion_prueba BIGINT;
    revision_prueba UUID := gen_random_uuid();
    sello_prueba TEXT :=
        encode(pg_catalog.sha256('contenido'::bytea), 'hex');
BEGIN
    -- Tomar una integración completada existente como base.
    SELECT id, version_referencia_id
    INTO integracion_prueba, version_prueba
    FROM halley.integracion
    WHERE estado = 'completada'
    ORDER BY id
    LIMIT 1;

    IF integracion_prueba IS NULL THEN
        RAISE EXCEPTION
            'FALLO: se requiere una integración completada para la prueba';
    END IF;

    -- 1) Registrar una corrección válida.
    INSERT INTO halley.correccion
        (agencia, motivo, objetivo, datos_aplicacion)
    VALUES (
        'AARI', 'Reloj del lector P7 desfasado', 'reloj_lector',
        '{"lector":"P7","desfase_segundos":-90}'::jsonb
    )
    RETURNING id INTO correccion_prueba;

    RAISE NOTICE 'OK: corrección registrada';

    -- 2) Rechazar un objetivo inválido.
    BEGIN
        INSERT INTO halley.correccion
            (agencia, motivo, objetivo, datos_aplicacion)
        VALUES ('X', 'y', 'objetivo_malo', '{}'::jsonb);

        RAISE EXCEPTION 'FALLO: se aceptó un objetivo inválido';
    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE 'OK: objetivo inválido rechazado';
    END;

    -- 3) La corrección es inmutable: no admite UPDATE.
    BEGIN
        UPDATE halley.correccion
        SET motivo = 'alterado'
        WHERE id = correccion_prueba;
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM LIKE 'Operacion UPDATE no permitida%' THEN
            RAISE NOTICE 'OK: corrección protegida ante UPDATE';
        ELSE
            RAISE;
        END IF;
    END;

    IF EXISTS (
        SELECT 1 FROM halley.correccion
        WHERE id = correccion_prueba AND motivo = 'alterado'
    ) THEN
        RAISE EXCEPTION 'FALLO: la corrección fue modificada';
    END IF;

    -- 4) Publicar una revisión y rechazar una vista inválida.
    INSERT INTO halley.revision
        (id, etiqueta, integracion_id,
         version_referencia_id, vista, sello_sha256)
    VALUES (
        revision_prueba, 'revision-prueba', integracion_prueba,
        version_prueba, 'original', sello_prueba
    );

    RAISE NOTICE 'OK: revisión publicada';

    BEGIN
        INSERT INTO halley.revision
            (id, etiqueta, integracion_id,
             version_referencia_id, vista, sello_sha256)
        VALUES (
            gen_random_uuid(), 'revision-mala', integracion_prueba,
            version_prueba, 'vista_rara', sello_prueba
        );

        RAISE EXCEPTION 'FALLO: se aceptó una vista inválida';
    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE 'OK: vista inválida rechazada';
    END;

    -- 5) La revisión es inmutable: no admite DELETE.
    BEGIN
        DELETE FROM halley.revision WHERE id = revision_prueba;
    EXCEPTION WHEN raise_exception THEN
        IF SQLERRM LIKE 'Operacion DELETE no permitida%' THEN
            RAISE NOTICE 'OK: revisión protegida ante DELETE';
        ELSE
            RAISE;
        END IF;
    END;

    IF NOT EXISTS (
        SELECT 1 FROM halley.revision WHERE id = revision_prueba
    ) THEN
        RAISE EXCEPTION 'FALLO: la revisión fue eliminada';
    END IF;

    -- 6) El sello de la revisión conserva su formato de hash.
    IF NOT EXISTS (
        SELECT 1 FROM halley.revision
        WHERE id = revision_prueba
          AND sello_sha256 ~ '^[0-9a-f]{64}$'
    ) THEN
        RAISE EXCEPTION 'FALLO: el sello no es un hash válido';
    END IF;

    RAISE NOTICE 'OK: sello de revisión con formato válido';

    RAISE NOTICE 'Todas las comprobaciones de correcciones pasaron';
END;
$$;

ROLLBACK;
