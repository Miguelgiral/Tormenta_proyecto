package halley;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.io.IOException;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;

public final class CaseReportData {

    private static final ObjectMapper JSON = new ObjectMapper();

    private CaseReportData() {
    }

    public static ObjectNode load(
            Connection connection, long integrationId
    ) throws SQLException, IOException {

        connection.setTransactionIsolation(
                Connection.TRANSACTION_REPEATABLE_READ
        );
        connection.setAutoCommit(false);

        try {
            ObjectNode report = JSON.createObjectNode();

            try (PreparedStatement statement =
                         connection.prepareStatement("""
                         SELECT id, version_referencia_id,
                                version_normalizador,
                                CURRENT_TIMESTAMP AS report_time
                         FROM halley.integracion
                         WHERE id = ? AND estado = 'completada'
                         """)) {

                statement.setLong(1, integrationId);

                try (ResultSet result = statement.executeQuery()) {
                    if (!result.next()) {
                        throw new IllegalArgumentException(
                                "La integración completada no existe."
                        );
                    }

                    report.put("integration_id", result.getLong("id"));
                    report.put(
                            "reference_version",
                            result.getLong("version_referencia_id")
                    );
                    report.put(
                            "normalizer_versions",
                            result.getString("version_normalizador")
                    );
                    report.put(
                            "generated_at",
                            result.getObject(
                                    "report_time",
                                    java.time.OffsetDateTime.class
                            ).toInstant().toString()
                    );
                    report.put("view", RevisionContext.viewOf(connection, integrationId));
                }
            }

            report.set("sources", rows(connection, """
                    SELECT jsonb_build_object(
                        'id', f.id,
                        'name', f.nombre,
                        'kind', f.tipo,
                        'sha256', f.sha256,
                        'hash_valid',
                            f.sha256 = encode(
                                pg_catalog.sha256(f.contenido), 'hex'
                            )
                    ) AS item
                    FROM halley.integracion_fuente x
                    JOIN halley.fuente f ON f.id = x.fuente_id
                    WHERE x.integracion_id = ?
                    ORDER BY f.nombre, f.id
                    """, integrationId));

            report.set("events", rows(connection, """
                    SELECT jsonb_build_object(
                        'id', e.id,
                        'event_id', e.clave_normalizador,
                        'type', e.tipo,
                        'start', to_char(
                            e.tiempo_inicio AT TIME ZONE 'UTC',
                            'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
                        ),
                        'end', to_char(
                            e.tiempo_fin AT TIME ZONE 'UTC',
                            'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'
                        ),
                        'precision', e.precision_temporal,
                        'original_time', e.texto_temporal_original,
                        'assumptions', e.supuestos,
                        'data', e.datos,
                        'origins', (
                            SELECT COALESCE(jsonb_agg(
                                jsonb_build_object(
                                    'record_id', r.id,
                                    'source_id', f.id,
                                    'filename', f.nombre,
                                    'sha256', f.sha256,
                                    'byte_start', r.byte_inicio,
                                    'byte_end', r.byte_fin
                                ) ORDER BY r.id
                            ), '[]'::jsonb)
                            FROM halley.evento_origen o
                            JOIN halley.registro_original r
                                ON r.id = o.registro_id
                            JOIN halley.fuente f ON f.id = r.fuente_id
                            WHERE o.evento_id = e.id
                        )
                    ) AS item
                    FROM halley.evento e
                    WHERE e.integracion_id = ?
                    ORDER BY e.tiempo_inicio NULLS LAST, e.clave_normalizador
                    """, integrationId));

            report.set("issues", rows(connection, """
                    SELECT jsonb_build_object(
                        'id', a.id,
                        'category', a.categoria,
                        'description', a.descripcion,
                        'treatment', a.tratamiento,
                        'record_ids', (
                            SELECT COALESCE(
                                jsonb_agg(x.registro_id ORDER BY x.registro_id),
                                '[]'::jsonb
                            )
                            FROM halley.anomalia_registro x
                            WHERE x.anomalia_id = a.id
                        ),
                        'event_ids', (
                            SELECT COALESCE(
                                jsonb_agg(x.evento_id ORDER BY x.evento_id),
                                '[]'::jsonb
                            )
                            FROM halley.anomalia_evento x
                            WHERE x.anomalia_id = a.id
                        )
                    ) AS item
                    FROM halley.anomalia a
                    WHERE a.integracion_id = ?
                    ORDER BY a.id
                    """, integrationId));

            report.set("queries", rows(connection, """
                    SELECT jsonb_build_object(
                        'id', q.id,
                        'integration_id', q.integracion_id,
                        'view', q.vista,
                        'request', q.solicitud,
                        'response', r.respuesta
                    ) AS item
                    FROM halley.consulta_ejecucion q
                    JOIN halley.respuesta_ejecucion r
                        ON r.consulta_id = q.id
                    WHERE q.integracion_id IN (
                        WITH RECURSIVE linaje(id) AS (
                            SELECT CAST(? AS BIGINT)
                            UNION
                            SELECT p.padre_id
                            FROM halley.integracion_padre p
                            JOIN linaje l ON l.id = p.integracion_id
                        )
                        SELECT id FROM linaje
                    )
                    ORDER BY q.creada_en, q.id
                    """, integrationId));

            connection.commit();
            return report;

        } catch (SQLException | IOException | RuntimeException exception) {
            try {
                connection.rollback();
            } catch (SQLException rollbackError) {
                exception.addSuppressed(rollbackError);
            }
            throw exception;
        }
    }

    private static ArrayNode rows(
            Connection connection, String sql, long integrationId
    ) throws SQLException, IOException {

        ArrayNode items = JSON.createArrayNode();

        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            statement.setLong(1, integrationId);

            try (ResultSet result = statement.executeQuery()) {
                while (result.next()) {
                    items.add(JSON.readTree(result.getString("item")));
                }
            }
        }

        return items;
    }
}