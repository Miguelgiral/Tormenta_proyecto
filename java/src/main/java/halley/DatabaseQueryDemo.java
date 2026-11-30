package halley;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.io.Console;
import java.io.IOException;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.Arrays;
import java.util.UUID;

public final class DatabaseQueryDemo {

    private static final ObjectMapper JSON = new ObjectMapper();

    private record QueryContext(
            long integrationId,
            long referenceVersion,
            ObjectNode request
    ) {
    }

    private DatabaseQueryDemo() {
    }

    public static void main(String[] args) throws Exception {
        Console console = System.console();

        if (console == null) {
            throw new IOException(
                    "Ejecuta Java directamente en la terminal."
            );
        }

        char[] password = console.readPassword(
                "Contraseña PostgreSQL de halley_java: "
        );

        if (password == null) {
            throw new IOException("No se recibió una contraseña.");
        }

        try (Connection connection = DriverManager.getConnection(
                "jdbc:postgresql://127.0.0.1:5432/halley7",
                "halley_java",
                new String(password))) {

            connection.setTransactionIsolation(
                    Connection.TRANSACTION_REPEATABLE_READ
            );
            connection.setReadOnly(true);
            connection.setAutoCommit(false);

            QueryContext context;

            try {
                context = buildRequest(connection);
                connection.commit();
            } catch (Exception exception) {
                connection.rollback();
                throw exception;
            }

            String requestText = JSON.writeValueAsString(context.request());
            String responseText;

            try (PrologClient client = new PrologClient(
                    Path.of("C:/Program Files/swipl/bin/swipl.exe"),
                    Path.of("prolog/src/servidor.pl"))) {

                responseText = client.request(requestText, 5);
            }

            JsonNode response = validateResponse(
                    context.request(), responseText
            );

            connection.setReadOnly(false);

            try {
                saveExecution(
                        connection, context, requestText, responseText
                );
                connection.commit();
            } catch (Exception exception) {
                connection.rollback();
                throw exception;
            }

            UUID queryId = UUID.fromString(
                    context.request().path("payload")
                            .path("query_id").asText()
            );

            String recovered = recoverResponse(connection, queryId);
            connection.commit();

            if (!responseText.equals(recovered)) {
                throw new IOException(
                        "La respuesta recuperada difiere de la original."
                );
            }

            System.out.println("Consulta guardada: " + queryId);
            System.out.println(
                    "Respuesta recuperada exactamente: true"
            );
            System.out.println(
                    JSON.writerWithDefaultPrettyPrinter()
                            .writeValueAsString(response)
            );

        } finally {
            Arrays.fill(password, '\0');
        }
    }

    private static JsonNode validateResponse(
            ObjectNode request, String raw
    ) throws IOException {

        JsonNode response = JSON.readTree(raw);

        if (response == null
                || !response.isObject()
                || response.path("protocol_version").asInt(-1) != 1
                || !request.path("request_id")
                        .equals(response.path("request_id"))) {
            throw new IOException(
                    "Respuesta Prolog inválida o sin correspondencia."
            );
        }

        if (!"ok".equals(response.path("status").asText())) {
            throw new IOException("Error de Prolog: " + response);
        }

        JsonNode payload = response.path("payload");
        JsonNode sent = request.path("payload");

        if (!sent.path("query_id").equals(payload.path("query_id"))
                || !sent.path("revision_id")
                        .equals(payload.path("revision_id"))
                || !sent.path("view").equals(payload.path("view"))) {
            throw new IOException(
                    "La respuesta no corresponde al contexto enviado."
            );
        }

        if (!payload.path("findings").isArray()
                || !payload.path("evidence_ids").isArray()
                || !payload.path("outcome").isTextual()) {
            throw new IOException(
                    "La respuesta no contiene los resultados requeridos."
            );
        }

        return response;
    }

    private static QueryContext buildRequest(Connection connection)
            throws SQLException {

        long integrationId;
        long referenceVersion;

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT id, version_referencia_id
                FROM halley.integracion
                WHERE estado = 'completada'
                ORDER BY id DESC
                LIMIT 1
                """);
             ResultSet result = statement.executeQuery()) {

            if (!result.next()) {
                throw new SQLException(
                        "No existe una integración completada."
                );
            }

            integrationId = result.getLong("id");
            referenceVersion = result.getLong("version_referencia_id");
        }

        ArrayNode doors = JSON.createArrayNode();

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT codigo, modulo_1, modulo_2, lector_tarjeta
                FROM halley.puerta
                WHERE version_id = ?
                ORDER BY codigo
                """)) {

            statement.setLong(1, referenceVersion);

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
                            "db:halley.puerta:"
                                    + referenceVersion + ":" + code
                    );
                }
            }
        }

        if (doors.isEmpty()) {
            throw new SQLException(
                    "La versión seleccionada no contiene puertas."
            );
        }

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
        parameters.put("from", "COM");
        parameters.put("to", "GEN");
        parameters.put("available_seconds", 240);

        ObjectNode snapshot = payload.putObject("snapshot");
        snapshot.put("topology_complete", false);
        snapshot.set("doors", doors);

        System.out.println("Integración utilizada: " + integrationId);
        System.out.println("Versión de referencias: " + referenceVersion);
        System.out.println("Puertas desde PostgreSQL: " + doors.size());

        return new QueryContext(
                integrationId, referenceVersion, request
        );
    }

    private static void saveExecution(
            Connection connection,
            QueryContext context,
            String requestText,
            String responseText
    ) throws SQLException {

        JsonNode request = context.request();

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
                VALUES (?, ?, ?, ?, ?, ?, ?::jsonb)
                """)) {

            statement.setObject(1, queryId);
            statement.setObject(2, requestId);
            statement.setLong(3, context.integrationId());
            statement.setLong(4, context.referenceVersion());
            statement.setString(
                    5, request.path("payload").path("view").asText()
            );
            statement.setString(6, requestText);
            statement.setString(7, requestText);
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

    private static String recoverResponse(
            Connection connection, UUID queryId
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT respuesta_texto
                FROM halley.respuesta_ejecucion
                WHERE consulta_id = ?
                """)) {

            statement.setObject(1, queryId);

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new SQLException(
                            "No se encontró la respuesta guardada."
                    );
                }

                return result.getString(1);
            }
        }
    }
}