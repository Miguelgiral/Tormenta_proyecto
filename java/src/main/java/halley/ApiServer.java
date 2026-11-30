package halley;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ArrayNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.Console;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import java.util.Arrays;
import java.util.concurrent.Executors;

public final class ApiServer {

    private static final ObjectMapper JSON = new ObjectMapper();
    private static final int MAX_BODY_BYTES = 16384;

    private final String password;
    private final QueryService queries;

    private ApiServer(String password) {
        this.password = password;
        this.queries = new QueryService(password);
    }

    public static void main(String[] args) throws Exception {
        Console console = System.console();

        if (console == null) {
            throw new IOException("Ejecuta el servidor desde la terminal.");
        }

        char[] secret = console.readPassword(
                "Contraseña PostgreSQL de halley_java: "
        );

        if (secret == null) {
            throw new IOException("No se recibió una contraseña.");
        }

        ApiServer application;

        try {
            application = new ApiServer(new String(secret));
        } finally {
            Arrays.fill(secret, '\0');
        }

        try (Connection connection = application.connect()) {
            if (!connection.isValid(5)) {
                throw new SQLException("La conexión no es válida.");
            }
        }

        HttpServer server = HttpServer.create(
                new InetSocketAddress("127.0.0.1", 8080), 0
        );

        server.createContext("/api/", application::handle);
        server.setExecutor(Executors.newVirtualThreadPerTaskExecutor());
        server.start();

        System.out.println("API disponible en http://127.0.0.1:8080");
        System.out.println("Detener con Ctrl+C.");
    }

    private Connection connect() throws SQLException {
        Connection connection = DriverManager.getConnection(
                "jdbc:postgresql://127.0.0.1:5432/halley7",
                "halley_java",
                password
        );
        connection.setReadOnly(true);
        return connection;
    }

    private void handle(HttpExchange exchange) throws IOException {
        try {
            String path = exchange.getRequestURI().getPath();

            if (InvestigationEndpoints.handle(exchange, password)) {
                return;
            }

            if ("/api/readings".equals(path)) {
                if (!"POST".equals(exchange.getRequestMethod())) {
                    methodNotAllowed(exchange, "POST");
                    return;
                }

                String contentType =
                        exchange.getRequestHeaders().getFirst("Content-Type");

                if (contentType == null
                        || !contentType.split(";", 2)[0].strip()
                                .equalsIgnoreCase("application/json")) {
                    sendError(exchange, 415,
                            "Utiliza Content-Type: application/json.");
                    return;
                }

                byte[] body = exchange.getRequestBody()
                        .readNBytes(MAX_BODY_BYTES + 1);

                if (body.length > MAX_BODY_BYTES) {
                    sendError(exchange, 413,
                            "La lectura supera el tamaño permitido.");
                    return;
                }

                try {
                    ObjectNode receipt = new LiveReceiver(password).receive(body);
                    send(exchange,
                            receipt.path("duplicate").asBoolean() ? 200 : 201,
                            receipt);
                } catch (LiveReceiver.Conflict conflict) {
                    sendError(exchange, 409, conflict.getMessage());
                }

                return;
            }

            if ("/api/queries".equals(path)) {
                if (!"POST".equals(exchange.getRequestMethod())) {
                    methodNotAllowed(exchange, "POST");
                    return;
                }

                query(exchange);
                return;
            }

            if (!"GET".equals(exchange.getRequestMethod())) {
                methodNotAllowed(exchange, "GET");
                return;
            }

            switch (path) {
                case "/api/health" -> {
                    ObjectNode result = JSON.createObjectNode();
                    result.put("status", "ok");
                    result.put("component", "java-api");
                    send(exchange, 200, result);
                }

                case "/api/integrations" -> integrations(exchange);
                case "/api/timeline" -> timeline(exchange);

                case "/api/report" -> {
                    long integrationId = readIntegrationId(exchange);
                    try (Connection connection = connect()) {
                        send(exchange, 200,
                                CaseReportData.load(connection, integrationId));
                    }
                }

                default ->
                    sendError(exchange, 404, "Ruta inexistente.");
            }

        } catch (InvestigatorService.Unauthorized exception) {
            exchange.getResponseHeaders().set("WWW-Authenticate", "Bearer");
            sendError(exchange, 401, exception.getMessage());

        } catch (JsonProcessingException exception) {
            sendError(exchange, 400, "El JSON recibido no es válido.");

        } catch (IllegalArgumentException exception) {
            sendError(
                    exchange, 400,
                    "Parámetros inválidos: " + exception.getMessage()
            );

        } catch (SQLException exception) {
            System.err.println("Error PostgreSQL: " + exception.getMessage());
            sendError(exchange, 503, "No se pudo consultar o guardar en la base.");

        } catch (IOException exception) {
            System.err.println("Error de comunicación: " + exception.getMessage());

            if (exchange.getResponseCode() == -1) {
                sendError(exchange, 502, "No se pudo completar la comunicación.");
            }

        } catch (Exception exception) {
            System.err.println("Error API: " + exception.getMessage());

            if (exchange.getResponseCode() == -1) {
                sendError(exchange, 500, "No se pudo completar la operación.");
            }

        } finally {
            exchange.close();
        }
    }

    private void query(HttpExchange exchange)
            throws IOException, SQLException {

        InvestigatorService.Investigator investigator =
                new InvestigatorService(password).authenticate(
                        exchange.getRequestHeaders().getFirst("Authorization")
                );

        String contentType =
                exchange.getRequestHeaders().getFirst("Content-Type");

        if (contentType == null
                || !contentType.split(";", 2)[0].strip()
                        .equalsIgnoreCase("application/json")) {
            sendError(exchange, 415, "Utiliza Content-Type: application/json.");
            return;
        }

        byte[] body = exchange.getRequestBody()
                .readNBytes(MAX_BODY_BYTES + 1);

        if (body.length > MAX_BODY_BYTES) {
            sendError(exchange, 413, "La solicitud supera el tamaño permitido.");
            return;
        }

        JsonNode request = JSON.readTree(body);

        if (request == null || !request.isObject()) {
            throw new IllegalArgumentException("Se esperaba un objeto JSON.");
        }

        JsonNode integration = request.path("integration_id");
        JsonNode seconds = request.path("available_seconds");

        if (!integration.isIntegralNumber()
                || !integration.canConvertToLong()
                || !seconds.isIntegralNumber()
                || !seconds.canConvertToInt()
                || !request.path("from").isTextual()
                || !request.path("to").isTextual()) {
            throw new IllegalArgumentException(
                    "Faltan integración, módulos o segundos válidos."
            );
        }

        JsonNode result = queries.route(
                integration.longValue(),
                request.path("from").asText(),
                request.path("to").asText(),
                seconds.intValue(), investigator.id());

        send(exchange, 201, result);
    }

    private void integrations(HttpExchange exchange)
            throws SQLException, IOException {

        ArrayNode items = JSON.createArrayNode();

        try (Connection connection = connect();
             PreparedStatement statement = connection.prepareStatement("""
                     SELECT i.id, i.version_referencia_id, i.finalizada_en
                     FROM halley.integracion i
                     LEFT JOIN halley.estado_investigacion s
                       ON s.id = 1 AND s.integracion_id = i.id
                     WHERE i.estado = 'completada'
                     ORDER BY (s.id IS NOT NULL) DESC, i.id DESC
                     LIMIT 50
                     """);
             ResultSet result = statement.executeQuery()) {

            while (result.next()) {
                ObjectNode item = items.addObject();
                item.put("integration_id", result.getLong("id"));
                item.put(
                        "reference_version",
                        result.getLong("version_referencia_id")
                );
                item.put(
                        "completed_at",
                        result.getObject(
                                "finalizada_en", OffsetDateTime.class
                        ).toInstant().toString()
                );
            }
        }

        ObjectNode response = JSON.createObjectNode();
        response.set("integrations", items);
        response.put("limit", 50);
        send(exchange, 200, response);
    }

    private void timeline(HttpExchange exchange)
            throws SQLException, IOException {

        long integrationId = readIntegrationId(exchange);
        ArrayNode events = JSON.createArrayNode();

        try (Connection connection = connect()) {
            try (PreparedStatement statement = connection.prepareStatement("""
                    SELECT id FROM halley.integracion
                    WHERE id = ? AND estado = 'completada'
                    """)) {

                statement.setLong(1, integrationId);

                try (ResultSet result = statement.executeQuery()) {
                    if (!result.next()) {
                        sendError(exchange, 404,
                                "Integración completada inexistente.");
                        return;
                    }
                }
            }

            try (PreparedStatement statement = connection.prepareStatement("""
                    SELECT id, clave_normalizador, tipo,
                           tiempo_inicio, tiempo_fin, precision_temporal,
                           texto_temporal_original, supuestos, datos
                    FROM halley.evento
                    WHERE integracion_id = ?
                    ORDER BY tiempo_inicio NULLS LAST, clave_normalizador
                    """)) {

                statement.setLong(1, integrationId);

                try (ResultSet result = statement.executeQuery()) {
                    while (result.next()) {
                        ObjectNode event = events.addObject();
                        event.put("database_id", result.getLong("id"));
                        event.put(
                                "event_id", result.getString("clave_normalizador")
                        );
                        event.put("type", result.getString("tipo"));
                        event.put(
                                "precision",
                                result.getString("precision_temporal")
                        );

                        putTime(event, "start", result, "tiempo_inicio");
                        putTime(event, "end", result, "tiempo_fin");

                        event.put(
                                "original_time",
                                result.getString("texto_temporal_original")
                        );
                        event.set(
                                "assumptions",
                                JSON.readTree(result.getString("supuestos"))
                        );
                        event.set(
                                "data",
                                JSON.readTree(result.getString("datos"))
                        );
                    }
                }
            }
        }

        ObjectNode response = JSON.createObjectNode();
        response.put("integration_id", integrationId);
        response.put("count", events.size());
        response.set("events", events);
        send(exchange, 200, response);
    }

    private static long readIntegrationId(HttpExchange exchange) {
        String query = exchange.getRequestURI().getRawQuery();

        if (query == null) {
            throw new IllegalArgumentException("Falta integration_id.");
        }

        String value = null;

        for (String parameter : query.split("&")) {
            String[] parts = parameter.split("=", 2);

            if (URLDecoder.decode(parts[0], StandardCharsets.UTF_8)
                    .equals("integration_id")) {

                if (value != null || parts.length != 2) {
                    throw new IllegalArgumentException(
                            "integration_id repetido o sin valor."
                    );
                }

                value = URLDecoder.decode(
                        parts[1], StandardCharsets.UTF_8
                );
            }
        }

        if (value == null) {
            throw new IllegalArgumentException("Falta integration_id.");
        }

        long id = Long.parseLong(value);

        if (id <= 0) {
            throw new IllegalArgumentException(
                    "integration_id debe ser positivo."
            );
        }

        return id;
    }

    private static void putTime(
            ObjectNode event, String field,
            ResultSet result, String column
    ) throws SQLException {

        OffsetDateTime timestamp =
                result.getObject(column, OffsetDateTime.class);

        if (timestamp == null) {
            event.putNull(field);
        } else {
            event.put(field, timestamp.toInstant().toString());
        }
    }

    private static void methodNotAllowed(
            HttpExchange exchange, String allowed
    ) throws IOException {
        exchange.getResponseHeaders().set("Allow", allowed);
        sendError(exchange, 405, "Método no permitido.");
    }

    private static void sendError(
            HttpExchange exchange, int status, String message
    ) throws IOException {
        ObjectNode response = JSON.createObjectNode();
        response.put("status", "error");
        response.put("message", message);
        send(exchange, status, response);
    }

    private static void send(
            HttpExchange exchange, int status, JsonNode response
    ) throws IOException {
        byte[] bytes = JSON.writeValueAsBytes(response);

        exchange.getResponseHeaders().set(
                "Content-Type", "application/json; charset=utf-8"
        );
        exchange.sendResponseHeaders(status, bytes.length);
        exchange.getResponseBody().write(bytes);
    }
}