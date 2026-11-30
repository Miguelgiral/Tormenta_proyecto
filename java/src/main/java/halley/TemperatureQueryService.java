package halley;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.io.IOException;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Instant;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.HashSet;
import java.util.Set;
import java.util.UUID;

public final class TemperatureQueryService {

    private static final ObjectMapper JSON = new ObjectMapper();

    private final String password;

    public TemperatureQueryService(String password) {
        this.password = password;
    }

    public JsonNode below(
            long integrationId,
            String sensor,
            long atEpoch,
            double threshold,
            UUID investigator
    ) throws SQLException, IOException {

        if (integrationId <= 0 || investigator == null
                || sensor == null
                || !Set.of("T-ALM", "T-EXT").contains(sensor)
                || atEpoch < 0 || atEpoch > 253402300799L
                || !Double.isFinite(threshold)) {
            throw new IllegalArgumentException(
                    "Parámetros de temperatura inválidos."
            );
        }

        try (Connection connection = DriverManager.getConnection(
                "jdbc:postgresql://127.0.0.1:5432/halley7",
                "halley_java",
                password)) {

            connection.setTransactionIsolation(
                    Connection.TRANSACTION_REPEATABLE_READ
            );
            connection.setReadOnly(true);
            connection.setAutoCommit(false);

            try {
                long referenceVersion = referenceVersion(
                        connection, integrationId
                );

                ArrayNode readings = loadReadings(
                        connection, integrationId, sensor, atEpoch
                );

                UUID queryId = UUID.randomUUID();
                UUID requestId = UUID.randomUUID();

                ObjectNode request = JSON.createObjectNode();
                request.put("protocol_version", 1);
                request.put("request_id", requestId.toString());
                request.put("operation", "evaluate_query");

                ObjectNode payload = request.putObject("payload");
                payload.put("query_id", queryId.toString());
                payload.put("revision_id", "integration:" + integrationId);
                payload.put("view", "original");

                ObjectNode question = payload.putObject("question");
                question.put("type", "temperature_below");

                ObjectNode parameters = question.putObject("parameters");
                parameters.put("sensor", sensor);
                parameters.put("at_epoch", atEpoch);
                parameters.put("threshold", threshold);

                payload.putObject("snapshot").set("readings", readings);

                connection.commit();

                String requestText = JSON.writeValueAsString(request);
                String responseText;

                try (PrologClient client = new PrologClient(
                        Path.of("C:/Program Files/swipl/bin/swipl.exe"),
                        Path.of("prolog/src/servidor.pl"))) {

                    responseText = client.request(requestText, 5);
                }

                JsonNode response = validate(
                        request, responseText, readings
                );

                connection.setReadOnly(false);

                ReferenceRepository.execute(connection, """
                        INSERT INTO halley.consulta_ejecucion (
                            id, request_id, integracion_id,
                            version_referencia_id, vista,
                            solicitud_texto, solicitud
                        )
                        VALUES (?, ?, ?, ?, 'original', ?, ?::jsonb)
                        """, queryId, requestId, integrationId,
                        referenceVersion, requestText, requestText);

                ReferenceRepository.execute(connection, """
                        INSERT INTO halley.respuesta_ejecucion
                            (consulta_id, respuesta_texto, respuesta)
                        VALUES (?, ?, ?::jsonb)
                        """, queryId, responseText, responseText);

                ReferenceRepository.execute(connection, """
                        INSERT INTO halley.consulta_investigador
                            (consulta_id, investigador_id)
                        VALUES (?, ?)
                        """, queryId, investigator);

                connection.commit();
                return response;

            } catch (SQLException | IOException | RuntimeException exception) {
                try {
                    connection.rollback();
                } catch (SQLException rollbackError) {
                    exception.addSuppressed(rollbackError);
                }
                throw exception;
            }
        }
    }

    private static long referenceVersion(
            Connection connection, long integrationId
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT version_referencia_id
                FROM halley.integracion
                WHERE id = ? AND estado = 'completada'
                """)) {

            statement.setLong(1, integrationId);

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new IllegalArgumentException(
                            "Integración completada inexistente."
                    );
                }
                return result.getLong(1);
            }
        }
    }

    private static ArrayNode loadReadings(
            Connection connection,
            long integrationId,
            String sensor,
            long atEpoch
    ) throws SQLException, IOException {

        ArrayNode readings = JSON.createArrayNode();

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT clave_normalizador, tiempo_inicio, datos
                FROM halley.evento
                WHERE integracion_id = ?
                  AND tipo = 'temperature_reading'
                  AND precision_temporal = 'exacta'
                  AND datos->>'sensor' = ?
                  AND tiempo_inicio <= ?
                ORDER BY tiempo_inicio, clave_normalizador
                """)) {

            statement.setLong(1, integrationId);
            statement.setString(2, sensor);
            statement.setObject(
                    3,
                    OffsetDateTime.ofInstant(
                            Instant.ofEpochSecond(atEpoch), ZoneOffset.UTC
                    )
            );

            try (ResultSet result = statement.executeQuery()) {
                while (result.next()) {
                    JsonNode data = JSON.readTree(
                            result.getString("datos")
                    );

                    JsonNode temperature = data.path("celsius");

                    if (!temperature.isNumber()
                            || !Double.isFinite(temperature.asDouble())) {
                        throw new IOException(
                                "Temperatura almacenada inválida."
                        );
                    }

                    OffsetDateTime timestamp = result.getObject(
                            "tiempo_inicio", OffsetDateTime.class
                    );

                    if (timestamp.getNano() != 0) {
                        throw new IOException(
                                "Esta consulta requiere segundos enteros."
                        );
                    }

                    ObjectNode reading = readings.addObject();

                    // Estable al copiar el evento a otra integración.
                    reading.put(
                            "evidence_id",
                            "event:" + result.getString("clave_normalizador")
                    );
                    reading.put("sensor", sensor);
                    reading.put("epoch", timestamp.toEpochSecond());
                    reading.set("celsius", temperature);
                }
            }
        }

        return readings;
    }

    private static JsonNode validate(
            ObjectNode request,
            String responseText,
            ArrayNode readings
    ) throws IOException {

        JsonNode response = JSON.readTree(responseText);

        if (response == null
                || !response.isObject()
                || response.path("protocol_version").asInt(-1) != 1
                || !"ok".equals(response.path("status").asText())
                || !request.path("request_id")
                        .equals(response.path("request_id"))) {
            throw new IOException("Respuesta Prolog inválida.");
        }

        JsonNode sent = request.path("payload");
        JsonNode received = response.path("payload");

        for (String field : new String[]{
                "query_id", "revision_id", "view"
        }) {
            if (!sent.path(field).equals(received.path(field))) {
                throw new IOException("Contexto de respuesta incorrecto.");
            }
        }

        if (!Set.of("supported", "contradicted", "undetermined")
                        .contains(received.path("outcome").asText())
                || !received.path("findings").isArray()
                || !received.path("evidence_ids").isArray()
                || !received.path("assumptions").isArray()
                || !received.path("limitations").isArray()
                || !received.path("inference_version").isTextual()) {
            throw new IOException("Resultado forense mal formado.");
        }

        Set<String> knownEvidence = new HashSet<>();

        for (JsonNode reading : readings) {
            knownEvidence.add(reading.path("evidence_id").asText());
        }

        for (JsonNode evidence : received.path("evidence_ids")) {
            if (!evidence.isTextual()
                    || !knownEvidence.contains(evidence.asText())) {
                throw new IOException(
                        "La respuesta cita evidencia no enviada."
                );
            }
        }

        return response;
    }
}