BEGIN;

-- Permite comprobar que la versión de referencias pertenece
-- a la integración indicada por la consulta.
ALTER TABLE halley.integracion
ADD CONSTRAINT integracion_id_version_unique
UNIQUE (id, version_referencia_id);

CREATE TABLE halley.consulta_ejecucion (
    id UUID PRIMARY KEY,
    request_id UUID NOT NULL UNIQUE,
    integracion_id BIGINT NOT NULL,
    version_referencia_id BIGINT NOT NULL,
    vista TEXT NOT NULL CHECK (vista IN ('original', 'corrected')),
    solicitud_texto TEXT NOT NULL,
    solicitud JSONB NOT NULL,
    creada_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    FOREIGN KEY (integracion_id, version_referencia_id)
        REFERENCES halley.integracion(id, version_referencia_id),

    CHECK (jsonb_typeof(solicitud) = 'object'),
    CHECK (solicitud_texto::jsonb = solicitud)
);

CREATE TABLE halley.respuesta_ejecucion (
    consulta_id UUID PRIMARY KEY
        REFERENCES halley.consulta_ejecucion(id),
    respuesta_texto TEXT NOT NULL,
    respuesta JSONB NOT NULL,
    creada_en TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CHECK (jsonb_typeof(respuesta) = 'object'),
    CHECK (respuesta_texto::jsonb = respuesta)
);

-- El JSONB permite consultas estructuradas.
-- El texto conserva exactamente el mensaje almacenado.
GRANT SELECT, INSERT ON
    halley.consulta_ejecucion,
    halley.respuesta_ejecucion
TO halley_app;

CREATE TRIGGER consulta_no_modificar
BEFORE UPDATE OR DELETE ON halley.consulta_ejecucion
FOR EACH ROW
EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER consulta_no_truncar
BEFORE TRUNCATE ON halley.consulta_ejecucion
FOR EACH STATEMENT
EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER respuesta_no_modificar
BEFORE UPDATE OR DELETE ON halley.respuesta_ejecucion
FOR EACH ROW
EXECUTE FUNCTION halley.rechazar_modificacion_original();

CREATE TRIGGER respuesta_no_truncar
BEFORE TRUNCATE ON halley.respuesta_ejecucion
FOR EACH STATEMENT
EXECUTE FUNCTION halley.rechazar_modificacion_original();

COMMIT;