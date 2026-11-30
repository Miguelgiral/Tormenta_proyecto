package halley;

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

    private final String password;

    private ApiServer(String password) {
        this.password = password;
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

        // Comprobar conexión antes de anunciar el servidor.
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
            if (!"GET".equals(exchange.getRequestMethod())) {
                exchange.getResponseHeaders().set("Allow", "GET");
                sendError(exchange, 405, "Método no permitido.");
                return;
            }

            switch (exchange.getRequestURI().getPath()) {
                case "/api/health" -> {
                    ObjectNode result = JSON.createObjectNode();
                    result.put("status", "ok");
                    result.put("component", "java-api");
                    send(exchange, 200, result);
                }

                case "/api/integrations" ->
                    integrations(exchange);

                case "/api/timeline" ->
                    timeline(exchange);

                default ->
                    sendError(exchange, 404, "Ruta inexistente.");
            }

        } catch (IllegalArgumentException exception) {
            sendError(exchange, 400, "integration_id debe ser un entero positivo.");

        } catch (SQLException exception) {
            System.err.println("Error PostgreSQL: " + exception.getMessage());
            sendError(exchange, 503, "No se pudo consultar la base de datos.");

        } catch (Exception exception) {
            System.err.println("Error API: " + exception.getMessage());
            sendError(exchange, 500, "No se pudo completar la operación.");

        } finally {
            exchange.close();
        }
    }

    private void integrations(HttpExchange exchange)
            throws SQLException, IOException {

        ArrayNode items = JSON.createArrayNode();

        try (Connection connection = connect();
             PreparedStatement statement = connection.prepareStatement("""
                     SELECT id, version_referencia_id, finalizada_en
                     FROM halley.integracion
                     WHERE estado = 'completada'
                     ORDER BY id DESC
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
                        sendError(
                                exchange, 404,
                                "Integración completada inexistente."
                        );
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
            throw new IllegalArgumentException();
        }

        String value = null;

        for (String parameter : query.split("&")) {
            String[] parts = parameter.split("=", 2);

            if (URLDecoder.decode(parts[0], StandardCharsets.UTF_8)
                    .equals("integration_id")) {

                if (value != null || parts.length != 2) {
                    throw new IllegalArgumentException();
                }

                value = URLDecoder.decode(
                        parts[1], StandardCharsets.UTF_8
                );
            }
        }

        if (value == null) {
            throw new IllegalArgumentException();
        }

        long id = Long.parseLong(value);

        if (id <= 0) {
            throw new IllegalArgumentException();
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

    private static void sendError(
            HttpExchange exchange, int status, String message
    ) throws IOException {
        ObjectNode response = JSON.createObjectNode();
        response.put("status", "error");
        response.put("message", message);
        send(exchange, status, response);
    }

    private static void send(
            HttpExchange exchange, int status, ObjectNode response
    ) throws IOException {
        byte[] bytes = JSON.writeValueAsBytes(response);

        exchange.getResponseHeaders().set(
                "Content-Type", "application/json; charset=utf-8"
        );
        exchange.sendResponseHeaders(status, bytes.length);
        exchange.getResponseBody().write(bytes);
    }
}