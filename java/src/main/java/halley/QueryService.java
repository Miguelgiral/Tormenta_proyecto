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
import java.util.HashSet;
import java.util.Set;
import java.util.UUID;

public final class QueryService {

    private static final ObjectMapper JSON = new ObjectMapper();

    private final String password;

    public QueryService(String password) {
        this.password = password;
    }

    public JsonNode route(
            long integrationId,
            String from,
            String to,
            int seconds,
            UUID investigatorId
    ) throws IOException, SQLException {

        if (investigatorId == null) {
            throw new IllegalArgumentException("Falta el investigador.");
        }

        if (integrationId <= 0 || seconds < 0 || seconds > 86400
                || from == null || to == null
                || from.isBlank() || to.isBlank()
                || from.length() > 32 || to.length() > 32) {
            throw new IllegalArgumentException(
                    "Integración, módulos o tiempo inválidos."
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

                ArrayNode doors = loadDoors(
                        connection, referenceVersion
                );

                ObjectNode request = buildRequest(
                        integrationId, from, to, seconds, doors
                );

                // La instantánea ya está en memoria.
                connection.commit();

                String requestText = JSON.writeValueAsString(request);
                String responseText;

                try (PrologClient client = new PrologClient(
                        Path.of("C:/Program Files/swipl/bin/swipl.exe"),
                        Path.of("prolog/src/servidor.pl"))) {

                    responseText = client.request(requestText, 5);
                }

                JsonNode response = validateResponse(
                        request, responseText
                );

                connection.setReadOnly(false);

                save(
                        connection, integrationId, referenceVersion,
                        request, requestText, responseText
                );

                try (PreparedStatement ownerStatement =
                             connection.prepareStatement("""
                             INSERT INTO halley.consulta_investigador
                                 (consulta_id, investigador_id)
                             VALUES (?, ?)
                             """)) {
                    ownerStatement.setObject(
                            1,
                            UUID.fromString(
                                    request.path("payload")
                                            .path("query_id").asText()
                            )
                    );
                    ownerStatement.setObject(2, investigatorId);
                    ownerStatement.executeUpdate();
                }

                connection.commit();

                // Se entrega únicamente después de confirmar el guardado.
                return response;

            } catch (IOException | SQLException | RuntimeException exception) {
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
                            "La integración completada no existe."
                    );
                }

                return result.getLong(1);
            }
        }
    }

    private static ArrayNode loadDoors(
            Connection connection, long version
    ) throws SQLException {

        ArrayNode doors = JSON.createArrayNode();

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT codigo, modulo_1, modulo_2, lector_tarjeta
                FROM halley.puerta
                WHERE version_id = ?
                ORDER BY codigo
                """)) {

            statement.setLong(1, version);

            try (ResultSet result = statement.executeQuery()) {
                while (result.next()) {
                    String code = result.getString("codigo");

                    ObjectNode door = doors.addObject();
                    door.put("code", code);
                    door.put("from", result.getString("modulo_1"));
                    door.put("to", result.getString("modulo_2"));
                    door.put("reader", result.getBoolean("lector_tarjeta"));
                    door.put(
                            "evidence_id",
                            "db:halley.puerta:" + version + ":" + code
                    );
                }
            }
        }

        if (doors.isEmpty()) {
            throw new SQLException("La integración no contiene puertas.");
        }

        return doors;
    }

    private static ObjectNode buildRequest(
            long integrationId, String from, String to,
            int seconds, ArrayNode doors
    ) {
        ObjectNode request = JSON.createObjectNode();
        request.put("protocol_version", 1);
        request.put("request_id", UUID.randomUUID().toString());
        request.put("operation", "evaluate_query");

        ObjectNode payload = request.putObject("payload");
        payload.put("query_id", UUID.randomUUID().toString());
        payload.put("revision_id", "integration:" + integrationId);
        payload.put("view", "original");

        ObjectNode question = payload.putObject("question");
        question.put("type", "route_possible");

        ObjectNode parameters = question.putObject("parameters");
        parameters.put("from", from);
        parameters.put("to", to);
        parameters.put("available_seconds", seconds);

        ObjectNode snapshot = payload.putObject("snapshot");
        snapshot.put("topology_complete", false);
        snapshot.set("doors", doors);

        return request;
    }

    private static JsonNode validateResponse(
            ObjectNode request, String text
    ) throws IOException {

        JsonNode response = JSON.readTree(text);

        if (response == null
                || !response.isObject()
                || response.path("protocol_version").asInt(-1) != 1
                || !request.path("request_id")
                        .equals(response.path("request_id"))
                || !"ok".equals(response.path("status").asText())) {
            throw new IOException("Respuesta Prolog inválida: " + text);
        }

        JsonNode sent = request.path("payload");
        JsonNode received = response.path("payload");

        for (String field : new String[]{
                "query_id", "revision_id", "view"
        }) {
            if (!sent.path(field).equals(received.path(field))) {
                throw new IOException(
                        "Prolog respondió con otro contexto: " + field
                );
            }
        }

        if (!received.path("findings").isArray()
                || !received.path("evidence_ids").isArray()
                || !received.path("assumptions").isArray()
                || !received.path("limitations").isArray()
                || !received.path("inference_version").isTextual()
                || !Set.of("supported", "contradicted", "undetermined")
                        .contains(received.path("outcome").asText())) {
            throw new IOException("Resultado forense mal formado.");
        }

        Set<String> knownEvidence = new HashSet<>();

        for (JsonNode door : sent.path("snapshot").path("doors")) {
            knownEvidence.add(door.path("evidence_id").asText());
        }

        for (JsonNode evidence : received.path("evidence_ids")) {
            if (!evidence.isTextual()
                    || !knownEvidence.contains(evidence.asText())) {
                throw new IOException(
                        "Prolog citó evidencia ajena a la instantánea."
                );
            }
        }

        return response;
    }

    private static void save(
            Connection connection,
            long integrationId,
            long referenceVersion,
            ObjectNode request,
            String requestText,
            String responseText
    ) throws SQLException {

        UUID queryId = UUID.fromString(
                request.path("payload").path("query_id").asText()
        );

        UUID requestId = UUID.fromString(
                request.path("request_id").asText()
        );

        try (PreparedStatement statement = connection.prepareStatement("""
                INSERT INTO halley.consulta_ejecucion (
                    id, request_id, integracion_id,
                    version_referencia_id, vista,
                    solicitud_texto, solicitud
                )
                VALUES (?, ?, ?, ?, 'original', ?, ?::jsonb)
                """)) {

            statement.setObject(1, queryId);
            statement.setObject(2, requestId);
            statement.setLong(3, integrationId);
            statement.setLong(4, referenceVersion);
            statement.setString(5, requestText);
            statement.setString(6, requestText);
            statement.executeUpdate();
        }

        try (PreparedStatement statement = connection.prepareStatement("""
                INSERT INTO halley.respuesta_ejecucion
                    (consulta_id, respuesta_texto, respuesta)
                VALUES (?, ?, ?::jsonb)
                """)) {

            statement.setObject(1, queryId);
            statement.setString(2, responseText);
            statement.setString(3, responseText);
            statement.executeUpdate();
        }
    }
}