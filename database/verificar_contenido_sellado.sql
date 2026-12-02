BEGIN;

DO $$
DECLARE
    v_revision UUID;
    v_integracion BIGINT;
    v_correccion BIGINT;
    v_filas INTEGER;
BEGIN
    SELECT r.id, r.integracion_id
    INTO STRICT v_revision, v_integracion
    FROM halley.revision r
    WHERE EXISTS (SELECT FROM halley.evento e WHERE e.integracion_id = r.integracion_id)
    ORDER BY (r.vista = 'corrected') DESC, r.integracion_id DESC, r.id
    LIMIT 1;

    -- Prueba 1: añadir un evento a una integración ya sellada.
    BEGIN
        INSERT INTO halley.evento (
            integracion_id, clave_normalizador, tipo,
            tiempo_inicio, tiempo_fin, precision_temporal,
            texto_temporal_original, supuestos, datos
        )
        SELECT
            integracion_id,
            'prueba-sello:' || gen_random_uuid()::text,
            tipo,
            tiempo_inicio, tiempo_fin, precision_temporal,
            texto_temporal_original, supuestos, datos
        FROM halley.evento
        WHERE integracion_id = v_integracion
        LIMIT 1;

        GET DIAGNOSTICS v_filas = ROW_COUNT;

        IF v_filas = 0 THEN
            RAISE EXCEPTION 'La prueba requiere un evento existente';
        END IF;

        RAISE EXCEPTION
            'FALLO: se pudo añadir un evento después de publicar la revisión';
    EXCEPTION
        WHEN insufficient_privilege OR SQLSTATE '55000' THEN
            RAISE NOTICE 'OK: inserción en integración sellada rechazada';
    END;

    -- Prueba 2: añadir una corrección a una revisión ya publicada.
    INSERT INTO halley.correccion (
        agencia, motivo, objetivo, datos_aplicacion
    )
    VALUES (
        'Prueba temporal',
        'Comprobar protección del contenido sellado',
        'reloj_lector',
        '{"lector":"P7","desfase_segundos":-1}'::jsonb
    )
    RETURNING id INTO v_correccion;

    BEGIN
        INSERT INTO halley.revision_correccion (
            revision_id, correccion_id
        )
        VALUES (v_revision, v_correccion);

        RAISE EXCEPTION
            'FALLO: se pudo añadir una corrección a la revisión publicada';
    EXCEPTION
        WHEN insufficient_privilege OR SQLSTATE '55000' THEN
            RAISE NOTICE 'OK: incorporación tardía de corrección rechazada';
    END;
END;
$$;

ROLLBACK;