-- HAL-005: permisos del rol de aplicación.
-- Ejecutar como administrador.
BEGIN;

CREATE ROLE halley_app
    NOLOGIN
    NOSUPERUSER
    NOCREATEDB
    NOCREATEROLE
    NOREPLICATION
    NOBYPASSRLS;

DO $$
BEGIN
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO halley_app', current_database());
END;
$$;
GRANT USAGE ON SCHEMA halley TO halley_app;

-- Lectura e inserción de evidencia; no modificación ni eliminación.
GRANT SELECT, INSERT ON
    halley.fuente,
    halley.registro_original,
    halley.version_referencia,
    halley.persona,
    halley.tarjeta,
    halley.modulo,
    halley.puerta,
    halley.autorizacion,
    halley.integracion_fuente,
    halley.evento,
    halley.evento_origen,
    halley.anomalia,
    halley.anomalia_registro,
    halley.anomalia_evento
TO halley_app;

-- La integración tiene estado operativo actualizable.
GRANT SELECT, INSERT ON halley.integracion TO halley_app;

GRANT UPDATE (estado, finalizada_en, error_detalle)
ON halley.integracion TO halley_app;

GRANT USAGE ON ALL SEQUENCES IN SCHEMA halley TO halley_app;

COMMIT;
