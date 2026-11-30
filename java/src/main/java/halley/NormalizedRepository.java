package halley;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.fasterxml.jackson.databind.ObjectMapper;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Types;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

public final class NormalizedRepository {

    private NormalizedRepository() {
    }

    public static long save(
            Connection connection,
            JsonNode integration,
            long referenceVersion,
            Map<String, Long> sources
    ) throws SQLException {

        ObjectNode versions = new ObjectMapper().createObjectNode();

        for (JsonNode source : integration.path("sources")) {
            versions.put(
                    ReferenceRepository.text(source, "source_id"),
                    ReferenceRepository.text(source, "normalizer_version")
            );
        }

        long integrationId = insertId(connection, """
                INSERT INTO halley.integracion
                    (version_referencia_id, version_normalizador, estado)
                VALUES (?, ?, 'procesando')
                RETURNING id
                """, referenceVersion, versions.toString());

        for (Long sourceId : sources.values()) {
            ReferenceRepository.execute(connection, """
                    INSERT INTO halley.integracion_fuente
                        (integracion_id, fuente_id)
                    VALUES (?, ?)
                    """, integrationId, sourceId);
        }

        Map<String, Long> records = new HashMap<>();
        Map<String, Long> events = new HashMap<>();
        Map<String, List<Long>> sourceRecords = new HashMap<>();

        for (JsonNode source : integration.path("sources")) {
            String logicalSource =
                    ReferenceRepository.text(source, "source_id");
            Long sourceId = sources.get(logicalSource);
            if (sourceId == null) {
                sourceId = sources.get(filename(logicalSource));
            }

            if (sourceId == null) {
                throw new SQLException("Fuente desconocida: " + logicalSource);
            }

            List<Long> linkedRecords = new ArrayList<>();

            for (JsonNode record : source.path("records")) {
                String key =
                        ReferenceRepository.text(record, "record_id");

                long start = integer(record, "byte_start");
                long end = integer(record, "byte_end");

                long id = saveRecord(
                        connection, sourceId, start, end,
                        optionalText(record, "json_path")
                );

                if (records.putIfAbsent(key, id) != null) {
                    throw new SQLException(
                            "Identificador de registro repetido: " + key
                    );
                }

                linkedRecords.add(id);
            }

            sourceRecords.put(logicalSource, linkedRecords);
        }

        for (JsonNode source : integration.path("sources")) {
            for (JsonNode event : source.path("events")) {
                String key =
                        ReferenceRepository.text(event, "event_id");

                long id = saveEvent(connection, integrationId, event);

                if (events.putIfAbsent(key, id) != null) {
                    throw new SQLException(
                            "Identificador de evento repetido: " + key
                    );
                }

                JsonNode origins = event.path("record_ids");

                if (!origins.isArray() || origins.isEmpty()) {
                    throw new SQLException("Evento sin registros de origen.");
                }

                for (JsonNode origin : origins) {
                    Long recordId = records.get(origin.asText());

                    if (recordId == null) {
                        throw new SQLException(
                                "Registro de origen inexistente: " + origin
                        );
                    }

                    ReferenceRepository.execute(connection, """
                            INSERT INTO halley.evento_origen
                                (evento_id, registro_id)
                            VALUES (?, ?)
                            """, id, recordId);
                }
            }
        }

        // Incluye anomalías de lectores y comparaciones entre fuentes.
        for (JsonNode issue : integration.path("issues")) {
            long id = insertId(connection, """
                    INSERT INTO halley.anomalia
                        (integracion_id, categoria, descripcion, tratamiento)
                    VALUES (?, ?, ?, ?)
                    RETURNING id
                    """, integrationId,
                    category(ReferenceRepository.text(issue, "category")),
                    ReferenceRepository.text(issue, "description"),
                    ReferenceRepository.text(issue, "treatment"));

            linkTarget(connection, id, issue.path("target"),
                    records, events, sourceRecords);

            for (JsonNode target : issue.path("related_targets")) {
                linkTarget(connection, id, target,
                        records, events, sourceRecords);
            }
        }

        ReferenceRepository.execute(connection, """
                UPDATE halley.integracion
                SET estado = 'completada',
                    finalizada_en = clock_timestamp()
                WHERE id = ?
                """, integrationId);

        return integrationId;
    }

    private static long saveRecord(
            Connection connection, long source, long start,
            long end, String jsonPath
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT id FROM halley.registro_original
                WHERE fuente_id = ? AND byte_inicio = ? AND byte_fin = ?
                """)) {

            statement.setLong(1, source);
            statement.setLong(2, start);
            statement.setLong(3, end);

            try (ResultSet result = statement.executeQuery()) {
                if (result.next()) {
                    return result.getLong(1);
                }
            }
        }

        return insertId(connection, """
                INSERT INTO halley.registro_original
                    (fuente_id, byte_inicio, byte_fin, ruta_json)
                VALUES (?, ?, ?, ?)
                RETURNING id
                """, source, start, end, jsonPath);
    }

    private static long saveEvent(
            Connection connection, long integrationId, JsonNode event
    ) throws SQLException {

        JsonNode temporal = event.path("time");
        JsonNode value = temporal.path("value");
        String kind = ReferenceRepository.text(value, "kind");

        OffsetDateTime start = null;
        OffsetDateTime end = null;
        String precision;

        switch (kind) {
            case "exact" -> {
                precision = "exacta";
                start = OffsetDateTime.parse(
                        ReferenceRepository.text(value, "at")
                );
                end = start;
            }
            case "interval" -> {
                precision = switch (
                        ReferenceRepository.text(value, "precision")) {
                    case "day" -> "dia";
                    case "minute" -> "minuto";
                    case "approximate" -> "aproximada";
                    default -> throw new SQLException(
                            "Precisión temporal desconocida."
                    );
                };
                start = OffsetDateTime.parse(
                        ReferenceRepository.text(value, "start")
                );
                end = OffsetDateTime.parse(
                        ReferenceRepository.text(value, "end_exclusive")
                );
            }
            case "unknown" -> precision = "desconocida";
            default -> throw new SQLException("Tipo temporal desconocido.");
        }

        return insertId(connection, """
                INSERT INTO halley.evento (
                    integracion_id, clave_normalizador, tipo,
                    tiempo_inicio, tiempo_fin, precision_temporal,
                    texto_temporal_original, supuestos, datos
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?::jsonb, ?::jsonb)
                RETURNING id
                """, integrationId,
                ReferenceRepository.text(event, "event_id"),
                ReferenceRepository.text(event.path("data"), "type"),
                start, end, precision,
                optionalText(temporal, "original_text"),
                temporal.path("assumptions").toString(),
                event.path("data").toString());
    }

    private static void linkTarget(
            Connection connection, long anomaly, JsonNode target,
            Map<String, Long> records,
            Map<String, Long> events,
            Map<String, List<Long>> sourceRecords
    ) throws SQLException {

        String kind = ReferenceRepository.text(target, "kind");
        String key = ReferenceRepository.text(target, "id");

        switch (kind) {
            case "record" -> linkRecord(
                    connection, anomaly, requiredId(records, key)
            );

            case "event" -> ReferenceRepository.execute(connection, """
                    INSERT INTO halley.anomalia_evento
                        (anomalia_id, evento_id)
                    VALUES (?, ?)
                    ON CONFLICT DO NOTHING
                    """, anomaly, requiredId(events, key));

            case "source" -> {
                List<Long> ids = sourceRecords.get(key);

                if (ids == null || ids.isEmpty()) {
                    throw new SQLException(
                            "Fuente sin registros para vincular: " + key
                    );
                }

                for (long id : ids) {
                    linkRecord(connection, anomaly, id);
                }
            }

            default -> throw new SQLException("Objetivo desconocido: " + kind);
        }
    }

    private static void linkRecord(
            Connection connection, long anomaly, long record
    ) throws SQLException {
        ReferenceRepository.execute(connection, """
                INSERT INTO halley.anomalia_registro
                    (anomalia_id, registro_id)
                VALUES (?, ?)
                ON CONFLICT DO NOTHING
                """, anomaly, record);
    }

    private static long requiredId(Map<String, Long> ids, String key)
            throws SQLException {
        Long id = ids.get(key);
        if (id == null) {
            throw new SQLException("Referencia inexistente: " + key);
        }
        return id;
    }

    private static long integer(JsonNode node, String field)
            throws SQLException {
        JsonNode value = node.path(field);
        if (!value.isIntegralNumber() || !value.canConvertToLong()) {
            throw new SQLException("Entero inválido: " + field);
        }
        return value.longValue();
    }

    private static String optionalText(JsonNode node, String field)
            throws SQLException {
        JsonNode value = node.path(field);
        if (value.isMissingNode() || value.isNull()) {
            return null;
        }
        if (!value.isTextual()) {
            throw new SQLException("Texto opcional inválido: " + field);
        }
        return value.asText();
    }

    private static String filename(String source) throws SQLException {
        return switch (source) {
            case "tarjetas", "presencia", "temperatura" -> source + ".csv";
            case "radio", "bitacora" -> source + ".txt";
            case "energia" -> "energia.json";
            default -> throw new SQLException("Fuente desconocida: " + source);
        };
    }

    private static String category(String category) throws SQLException {
        return switch (category) {
            case "corruption" -> "corrupcion";
            case "duplication" -> "duplicacion";
            case "ambiguity" -> "ambiguedad";
            case "inconsistency" -> "inconsistencia";
            case "contradiction" -> "contradiccion";
            case "format" -> "formato";
            default -> throw new SQLException("Categoría desconocida.");
        };
    }

    private static long insertId(
            Connection connection, String sql, Object... parameters
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement(sql)) {
            for (int index = 0; index < parameters.length; index++) {
                if (parameters[index] == null) {
                    statement.setNull(index + 1, Types.NULL);
                } else {
                    statement.setObject(index + 1, parameters[index]);
                }
            }

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new SQLException("La inserción no devolvió un ID.");
                }
                return result.getLong(1);
            }
        }
    }
}