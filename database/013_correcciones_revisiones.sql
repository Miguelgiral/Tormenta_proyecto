-- HAL-028: correcciones versionadas y revisiones inmutables.
-- Una corrección se registra aparte y nunca modifica la evidencia
-- original. La vista corregida se obtiene de una integración hija
-- que hereda la evidencia original y aplica las correcciones.
-- Una revisión publicada es un conjunto inmutable: identifica la
-- integración, la vista y las correcciones utilizadas.
BEGIN;

-- Cada corrección enviada por una agencia. El contenido es inmutable:
-- se conserva agencia, motivo, objetivo y los datos de aplicación.
-- objetivo distingue qué clase de evidencia corrige (por ejemplo el
-- desfase de reloj de un lector). datos_aplicacion guarda, en JSON,
-- los parámetros concretos (por ejemplo { "lector": "P7",
-- "desfase_segundos": -90 }).
CREATE TABLE halley.correccion (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    agencia TEXT NOT NULL CHECK (length(trim(agencia)) > 0),
    motivo TEXT NOT NULL CHECK (length(trim(motivo)) > 0),
    objetivo TEXT NOT NULL CHECK (
        objetivo IN (
            'reloj_lector', 'identidad_tarjeta',
            'temperatura_sensor', 'otro'
        )
    ),
    datos_aplicacion JSONB NOT NULL,
    recibida_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (jsonb_typeof(datos_aplicacion) = 'object')
);

-- Relaciona una corrección con la integración corregida que la aplica.
-- La integración corregida es hija de la integración original
-- (halley.integracion_padre) y contiene la evidencia ya corregida.
-- No existe aplicación sin una integración hija que la materialice.
CREATE TABLE halley.aplicacion_correccion (
    correccion_id BIGINT NOT NULL
        REFERENCES halley.correccion(id),
    integracion_corregida_id BIGINT NOT NULL
        REFERENCES halley.integracion(id),
    integracion_original_id BIGINT NOT NULL
        REFERENCES halley.integracion(id),
    aplicada_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (correccion_id, integracion_corregida_id),
    CHECK (integracion_corregida_id <> integracion_original_id)
);

-- Una revisión publicada: conjunto inmutable de evidencia con el que
-- se responde. Identifica la integración, la versión de referencias,
-- la vista (original o corregida) y queda sellada con un hash de su
-- contenido. integration:N deja de ser solo una etiqueta: una revisión
-- es una fila con identidad propia y contenido comprobable.
CREATE TABLE halley.revision (
    id UUID PRIMARY KEY,
    etiqueta TEXT NOT NULL UNIQUE,
    integracion_id BIGINT NOT NULL
        REFERENCES halley.integracion(id),
    version_referencia_id BIGINT NOT NULL,
    vista TEXT NOT NULL CHECK (vista IN ('original', 'corrected')),
    sello_sha256 TEXT NOT NULL
        CHECK (sello_sha256 ~ '^[0-9a-f]{64}$'),
    publicada_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (integracion_id, version_referencia_id)
        REFERENCES halley.integracion(id, version_referencia_id),
    -- Una vista original no incorpora correcciones; una corregida sí.
    CHECK (
        (vista = 'original')
        OR (vista = 'corrected')
    )
);

-- Correcciones incluidas en una revisión corregida. La pertenencia
-- es explícita: una revisión sabe exactamente qué correcciones la
-- componen, de modo que una respuesta puede nombrarlas.
CREATE TABLE halley.revision_correccion (
    revision_id UUID NOT NULL
        REFERENCES halley.revision(id),
    correccion_id BIGINT NOT NULL
        REFERENCES halley.correccion(id),
    PRIMARY KEY (revision_id, correccion_id)
);

-- Enlaza cada consulta ya ejecutada con la revisión bajo la cual se
-- respondió. Permite reconstruir después la misma instantánea y
-- distinguir, en el informe, respuestas de revisiones distintas.
CREATE TABLE halley.consulta_revision (
    consulta_id UUID PRIMARY KEY
        REFERENCES halley.consulta_ejecucion(id),
    revision_id UUID NOT NULL
        REFERENCES halley.revision(id)
);

CREATE INDEX consulta_revision_idx
    ON halley.consulta_revision (revision_id);

-- Inmutabilidad: ninguna de estas tablas admite UPDATE, DELETE ni
-- TRUNCATE desde la aplicación. Se reutiliza la función de custodia
-- definida en 004_custodia.sql.
CREATE TRIGGER correccion_no_modificar
    BEFORE UPDATE OR DELETE ON halley.correccion
    FOR EACH ROW
    EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER correccion_no_truncar
    BEFORE TRUNCATE ON halley.correccion
    FOR EACH STATEMENT
    EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER aplicacion_no_modificar
    BEFORE UPDATE OR DELETE ON halley.aplicacion_correccion
    FOR EACH ROW
    EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER aplicacion_no_truncar
    BEFORE TRUNCATE ON halley.aplicacion_correccion
    FOR EACH STATEMENT
    EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER revision_no_modificar
    BEFORE UPDATE OR DELETE ON halley.revision
    FOR EACH ROW
    EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER revision_no_truncar
    BEFORE TRUNCATE ON halley.revision
    FOR EACH STATEMENT
    EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER revision_correccion_no_modificar
    BEFORE UPDATE OR DELETE ON halley.revision_correccion
    FOR EACH ROW
    EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER revision_correccion_no_truncar
    BEFORE TRUNCATE ON halley.revision_correccion
    FOR EACH STATEMENT
    EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER consulta_revision_no_modificar
    BEFORE UPDATE OR DELETE ON halley.consulta_revision
    FOR EACH ROW
    EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER consulta_revision_no_truncar
    BEFORE TRUNCATE ON halley.consulta_revision
    FOR EACH STATEMENT
    EXECUTE FUNCTION halley.rechazar_modificacion_original();

-- La aplicación inserta y lee, pero no modifica ni elimina.
GRANT SELECT, INSERT ON
    halley.correccion,
    halley.aplicacion_correccion,
    halley.revision,
    halley.revision_correccion,
    halley.consulta_revision
TO halley_app;

COMMIT;
