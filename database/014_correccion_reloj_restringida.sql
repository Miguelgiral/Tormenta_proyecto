BEGIN;

GRANT USAGE ON SEQUENCE halley.correccion_id_seq TO halley_app;

-- Una integración completada no puede reabrirse para modificarla.
CREATE FUNCTION halley.impedir_reapertura_integracion()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.estado = 'completada'
       AND NEW.estado <> 'completada' THEN
        RAISE EXCEPTION 'Una integración completada no puede reabrirse';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER integracion_no_reabrir
BEFORE UPDATE OF estado ON halley.integracion
FOR EACH ROW
EXECUTE FUNCTION halley.impedir_reapertura_integracion();

-- Ejecuta exclusivamente el ajuste de reloj en una copia nueva.
CREATE FUNCTION halley.corregir_reloj_copia(
    p_integracion BIGINT,
    p_lector TEXT,
    p_desfase INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, halley
AS $$
DECLARE
    v_estado TEXT;
    v_normalizador TEXT;
    v_version BIGINT;
    v_afectados INTEGER;
BEGIN
    IF p_desfase IS NULL
       OR p_desfase < -86400
       OR p_desfase > 86400 THEN
        RAISE EXCEPTION 'Desfase fuera del intervalo permitido';
    END IF;

    IF p_lector IS NULL OR length(trim(p_lector)) = 0 THEN
        RAISE EXCEPTION 'Debe indicarse un lector';
    END IF;

    SELECT estado, version_normalizador, version_referencia_id
    INTO v_estado, v_normalizador, v_version
    FROM halley.integracion
    WHERE id = p_integracion
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La integración no existe';
    END IF;

    IF v_estado <> 'procesando'
       OR v_normalizador <> 'correccion-hal028' THEN
        RAISE EXCEPTION
            'Solo se permiten correcciones sobre copias en preparación';
    END IF;

    IF EXISTS (
        SELECT 1 FROM halley.revision
        WHERE integracion_id = p_integracion
    ) THEN
        RAISE EXCEPTION 'La integración ya tiene una revisión publicada';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM halley.integracion_padre p
        JOIN halley.integracion original ON original.id = p.padre_id
        WHERE p.integracion_id = p_integracion
          AND original.estado = 'completada'
          AND original.version_referencia_id = v_version
    ) THEN
        RAISE EXCEPTION 'La copia no tiene una integración original válida';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM halley.puerta
        WHERE version_id = v_version
          AND codigo = p_lector
          AND lector_tarjeta
    ) THEN
        RAISE EXCEPTION 'El lector no existe en las referencias';
    END IF;

    UPDATE halley.evento
    SET tiempo_inicio =
            tiempo_inicio + make_interval(secs => p_desfase),
        tiempo_fin =
            tiempo_fin + make_interval(secs => p_desfase),
        supuestos = supuestos || jsonb_build_array(
            format(
                'Corrección de reloj del lector %s con desfase de %s segundos.',
                p_lector, p_desfase
            )
        )
    WHERE integracion_id = p_integracion
      AND tipo = 'card_access'
      AND datos->>'door' = p_lector
      AND tiempo_inicio IS NOT NULL;

    GET DIAGNOSTICS v_afectados = ROW_COUNT;

    IF v_afectados = 0 THEN
        RAISE EXCEPTION 'No hay eventos del lector para corregir';
    END IF;

    RETURN v_afectados;
END;
$$;

REVOKE ALL ON FUNCTION
    halley.corregir_reloj_copia(BIGINT, TEXT, INTEGER)
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION
    halley.corregir_reloj_copia(BIGINT, TEXT, INTEGER)
TO halley_app;

COMMIT;