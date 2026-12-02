BEGIN;

-- Protege tanto el contenido de una integración sellada
-- como las referencias utilizadas por cualquier revisión.
CREATE FUNCTION halley.proteger_contenido_revision()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, halley
AS $$
DECLARE
    v_fila JSONB;
    v_filas JSONB[];
    v_id BIGINT;
    v_integracion BIGINT;
BEGIN
    IF TG_OP = 'INSERT' THEN
        v_filas := ARRAY[to_jsonb(NEW)];
    ELSIF TG_OP = 'DELETE' THEN
        v_filas := ARRAY[to_jsonb(OLD)];
    ELSE
        v_filas := ARRAY[to_jsonb(OLD), to_jsonb(NEW)];
    END IF;

    FOREACH v_fila IN ARRAY v_filas LOOP
        v_id := (v_fila->>TG_ARGV[1])::BIGINT;

        IF TG_ARGV[0] = 'referencia' THEN
            PERFORM id
            FROM halley.version_referencia
            WHERE id = v_id
            FOR UPDATE;

            IF EXISTS (
                SELECT 1 FROM halley.revision
                WHERE version_referencia_id = v_id
            ) THEN
                RAISE EXCEPTION USING
                    ERRCODE = '55000',
                    MESSAGE = 'Las referencias pertenecen a una revision publicada';
            END IF;

        ELSE
            IF TG_ARGV[0] = 'integracion' THEN
                v_integracion := v_id;

            ELSIF TG_ARGV[0] = 'evento' THEN
                SELECT integracion_id INTO v_integracion
                FROM halley.evento WHERE id = v_id;

            ELSIF TG_ARGV[0] = 'anomalia' THEN
                SELECT integracion_id INTO v_integracion
                FROM halley.anomalia WHERE id = v_id;

            ELSE
                RAISE EXCEPTION 'Modo de proteccion desconocido';
            END IF;

            PERFORM id
            FROM halley.integracion
            WHERE id = v_integracion
            FOR UPDATE;

            IF EXISTS (
                SELECT 1 FROM halley.revision
                WHERE integracion_id = v_integracion
            ) THEN
                RAISE EXCEPTION USING
                    ERRCODE = '55000',
                    MESSAGE = 'El contenido pertenece a una revision publicada';
            END IF;
        END IF;
    END LOOP;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    RETURN NEW;
END;
$$;

-- Instalar la protección sobre las tablas que componen la revisión.
DO $$
DECLARE
    v_tabla TEXT;
    v_modo TEXT;
    v_columna TEXT;
BEGIN
    FOR v_tabla, v_modo, v_columna IN
        SELECT *
        FROM (VALUES
            ('integracion', 'integracion', 'id'),
            ('integracion_fuente', 'integracion', 'integracion_id'),
            ('integracion_padre', 'integracion', 'integracion_id'),
            ('aplicacion_correccion', 'integracion', 'integracion_corregida_id'),
            ('evento', 'integracion', 'integracion_id'),
            ('evento_origen', 'evento', 'evento_id'),
            ('anomalia', 'integracion', 'integracion_id'),
            ('anomalia_registro', 'anomalia', 'anomalia_id'),
            ('anomalia_evento', 'anomalia', 'anomalia_id'),
            ('version_referencia', 'referencia', 'id'),
            ('version_referencia_fuente', 'referencia', 'version_id'),
            ('persona', 'referencia', 'version_id'),
            ('tarjeta', 'referencia', 'version_id'),
            ('modulo', 'referencia', 'version_id'),
            ('puerta', 'referencia', 'version_id'),
            ('autorizacion', 'referencia', 'version_id')
        ) AS protecciones(tabla, modo, columna)
    LOOP
        EXECUTE format(
            'CREATE TRIGGER proteger_sello
             BEFORE INSERT OR UPDATE OR DELETE ON halley.%I
             FOR EACH ROW
             EXECUTE FUNCTION halley.proteger_contenido_revision(%L, %L)',
            v_tabla, v_modo, v_columna
        );
    END LOOP;
END;
$$;

-- Un vínculo de anomalía tampoco puede alterar indirectamente
-- un evento de otra integración sellada.
CREATE TRIGGER proteger_evento_sello
BEFORE INSERT OR UPDATE OR DELETE ON halley.anomalia_evento
FOR EACH ROW
EXECUTE FUNCTION halley.proteger_contenido_revision(
    'evento', 'evento_id'
);

-- Coordina la publicación con los escritores de contenido.
CREATE FUNCTION halley.reservar_contenido_revision()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, halley
AS $$
DECLARE
    v_estado TEXT;
    v_version BIGINT;
BEGIN
    PERFORM id
    FROM halley.version_referencia
    WHERE id = NEW.version_referencia_id
    FOR UPDATE;

    SELECT estado, version_referencia_id
    INTO v_estado, v_version
    FROM halley.integracion
    WHERE id = NEW.integracion_id
    FOR UPDATE;

    IF NOT FOUND
       OR v_estado <> 'completada'
       OR v_version <> NEW.version_referencia_id THEN
        RAISE EXCEPTION 'La revision requiere una integracion completada valida';
    END IF;

    -- La primera publicación deja una nueva versión física de las filas.
    -- Un escritor con una instantánea anterior deberá serializar o fallar.
    IF NOT EXISTS (
        SELECT 1 FROM halley.revision
        WHERE version_referencia_id = NEW.version_referencia_id
    ) THEN
        UPDATE halley.version_referencia
        SET descripcion = descripcion
        WHERE id = NEW.version_referencia_id;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM halley.revision
        WHERE integracion_id = NEW.integracion_id
    ) THEN
        UPDATE halley.integracion
        SET error_detalle = error_detalle
        WHERE id = NEW.integracion_id;
    END IF;

    IF NEW.vista = 'original' AND EXISTS (
        SELECT 1 FROM halley.aplicacion_correccion
        WHERE integracion_corregida_id = NEW.integracion_id
    ) THEN
        RAISE EXCEPTION 'Una integracion corregida no puede publicarse como original';
    END IF;

    IF NEW.vista = 'corrected' AND NOT EXISTS (
        SELECT 1 FROM halley.aplicacion_correccion
        WHERE integracion_corregida_id = NEW.integracion_id
    ) THEN
        RAISE EXCEPTION 'La vista corregida requiere una correccion aplicada';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER reservar_revision
BEFORE INSERT ON halley.revision
FOR EACH ROW
EXECUTE FUNCTION halley.reservar_contenido_revision();

-- Las correcciones se vinculan al publicar, no después.
CREATE FUNCTION halley.validar_correccion_revision()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, halley
AS $$
DECLARE
    v_xmin BIGINT;
    v_actual BIGINT;
    v_integracion BIGINT;
    v_vista TEXT;
BEGIN
    SELECT xmin::text::BIGINT, integracion_id, vista
    INTO v_xmin, v_integracion, v_vista
    FROM halley.revision
    WHERE id = NEW.revision_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La revision no existe';
    END IF;

    v_actual :=
        mod(pg_current_xact_id()::text::NUMERIC, 4294967296)::BIGINT;

    IF v_xmin <> v_actual THEN
        RAISE EXCEPTION USING
            ERRCODE = '55000',
            MESSAGE = 'No se pueden agregar correcciones a una revision ya publicada';
    END IF;

    IF v_vista <> 'corrected' OR NOT EXISTS (
        SELECT 1 FROM halley.aplicacion_correccion
        WHERE correccion_id = NEW.correccion_id
          AND integracion_corregida_id = v_integracion
    ) THEN
        RAISE EXCEPTION 'La correccion no corresponde a esta revision';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER validar_correccion_al_publicar
BEFORE INSERT ON halley.revision_correccion
FOR EACH ROW
EXECUTE FUNCTION halley.validar_correccion_revision();

COMMIT;