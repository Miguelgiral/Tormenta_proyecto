package halley;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.sun.net.httpserver.HttpExchange;

import java.io.IOException;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.sql.SQLException;
import java.util.Set;
import java.util.UUID;

public final class InvestigationEndpoints {

    private static final ObjectMapper JSON = new ObjectMapper();
    private static final int MAX_BODY = 16384;

    private static final Set<String> PATHS = Set.of(
            "/api/investigators",
            "/api/session",
            "/api/subscriptions",
            "/api/alerts",
            "/api/alerts/read", "/api/temperature-queries",
            "/api/forensic-queries",
            // HAL-028: correcciones, revisiones y reconstrucción histórica.
            "/api/corrections",
            "/api/revisions",
            "/api/revisions/original",
            "/api/reconstruct"
    );

    private InvestigationEndpoints() {
    }

    private static final class Problem extends RuntimeException {
        private final int status;

        Problem(int status, String message) {
            super(message);
            this.status = status;
        }
    }

    public static boolean handle(
            HttpExchange exchange, String password
    ) throws IOException {

        String path = exchange.getRequestURI().getPath();

        if (!PATHS.contains(path)) {
            return false;
        }

        try {
            InvestigatorService investigators =
                    new InvestigatorService(password);

            if ("/api/investigators".equals(path)) {
                requireMethod(exchange, "POST");

                JsonNode body = readBody(exchange);

                send(
                        exchange, 201,
                        investigators.register(text(body, "name"))
                );
                return true;
            }

            InvestigatorService.Investigator investigator =
                    investigators.authenticate(
                            exchange.getRequestHeaders()
                                    .getFirst("Authorization")
                    );

            SubscriptionService subscriptions =
                    new SubscriptionService(password);

            switch (path) {
                case "/api/session" -> {
                    requireMethod(exchange, "GET");

                    ObjectNode response = JSON.createObjectNode();
                    response.put(
                            "investigator_id",
                            investigator.id().toString()
                    );
                    response.put("name", investigator.name());

                    send(exchange, 200, response);
                }

                case "/api/temperature-queries" -> {
                    requireMethod(exchange, "POST");
                    JsonNode body = readBody(exchange);
                    JsonNode integration = body.path("integration_id");
                    JsonNode instant = body.path("at_epoch");
                    JsonNode threshold = body.path("threshold");

                    if (!integration.isIntegralNumber()
                            || !integration.canConvertToLong()
                            || !instant.isIntegralNumber()
                            || !instant.canConvertToLong()
                            || !threshold.isNumber()
                            || !Double.isFinite(threshold.asDouble())) {
                        throw new IllegalArgumentException(
                                "Integracion, instante o umbral invalidos.");
                    }

                    send(exchange, 201,
                            new TemperatureQueryService(password).below(
                                    integration.longValue(),
                                    text(body, "sensor"),
                                    instant.longValue(),
                                    threshold.asDouble(),
                                    investigator.id()
                            ));
                }
                case "/api/forensic-queries" -> {
                    requireMethod(exchange, "POST");
                    JsonNode body = readBody(exchange);
                    JsonNode integration = body.path("integration_id");

                    if (!integration.isIntegralNumber()
                            || !integration.canConvertToLong()) {
                        throw new IllegalArgumentException(
                                "integration_id debe ser entero.");
                    }

                    send(exchange, 201,
                            new ForensicQueryService(password).evaluate(
                                    integration.longValue(),
                                    text(body, "type"),
                                    body.path("parameters"),
                                    investigator.id()
                            ));
                }                

                case "/api/subscriptions" -> {
                    requireMethod(exchange, "POST");
                    JsonNode body = readBody(exchange);

                    UUID query = UUID.fromString(text(body, "query_id"));

                    send(
                            exchange, 201,
                            subscriptions.subscribe(investigator.id(), query)
                    );
                }

                case "/api/alerts" -> {
                    requireMethod(exchange, "GET");

                    send(
                            exchange, 200,
                            subscriptions.alerts(
                                    investigator.id(), afterId(exchange)
                            )
                    );
                }

                case "/api/alerts/read" -> {
                    requireMethod(exchange, "POST");
                    JsonNode body = readBody(exchange);
                    JsonNode id = body.path("alert_id");

                    if (!id.isIntegralNumber()
                            || !id.canConvertToLong()
                            || id.longValue() <= 0) {
                        throw new IllegalArgumentException(
                                "alert_id debe ser un entero positivo."
                        );
                    }

                    send(
                            exchange, 200,
                            subscriptions.markRead(
                                    investigator.id(), id.longValue()
                            )
                    );
                }

                case "/api/corrections" -> {
                    requireMethod(exchange, "POST");
                    JsonNode body = readBody(exchange);
                    JsonNode integration = body.path("integration_id");

                    if (!integration.isIntegralNumber()
                            || !integration.canConvertToLong()
                            || integration.longValue() <= 0) {
                        throw new IllegalArgumentException(
                                "integration_id debe ser un entero positivo."
                        );
                    }

                    JsonNode application = body.path("application");

                    if (!application.isObject()) {
                        throw new IllegalArgumentException(
                                "Falta el objeto 'application'."
                        );
                    }

                    send(
                            exchange, 201,
                            new CorrectionService(password).apply(
                                    integration.longValue(),
                                    text(body, "agency"),
                                    text(body, "reason"),
                                    text(body, "target"),
                                    application
                            )
                    );
                }

                case "/api/revisions" -> {
                    requireMethod(exchange, "GET");

                    send(
                            exchange, 200,
                            new RevisionQueryService(password)
                                    .listRevisions()
                    );
                }

                case "/api/revisions/original" -> {
                    requireMethod(exchange, "POST");
                    JsonNode body = readBody(exchange);
                    JsonNode integration = body.path("integration_id");

                    if (!integration.isIntegralNumber()
                            || !integration.canConvertToLong()
                            || integration.longValue() <= 0) {
                        throw new IllegalArgumentException(
                                "integration_id debe ser un entero positivo."
                        );
                    }

                    send(
                            exchange, 201,
                            new CorrectionService(password).publishOriginal(
                                    integration.longValue()
                            )
                    );
                }

                case "/api/reconstruct" -> {
                    requireMethod(exchange, "POST");
                    JsonNode body = readBody(exchange);

                    UUID queryId;
                    try {
                        queryId = UUID.fromString(text(body, "query_id"));
                    } catch (IllegalArgumentException invalid) {
                        throw new Problem(
                                400, "query_id no es un UUID válido."
                        );
                    }

                    try {
                        send(
                                exchange, 200,
                                new RevisionQueryService(password)
                                        .reconstruct(queryId)
                        );
                    } catch (IOException communication) {
                        throw new Problem(
                                502,
                                "No se pudo reejecutar la consulta: "
                                        + communication.getMessage()
                        );
                    }
                }

                default -> throw new Problem(404, "Ruta inexistente.");
            }

        } catch (InvestigatorService.Unauthorized exception) {
            exchange.getResponseHeaders().set("WWW-Authenticate", "Bearer");
            error(exchange, 401, exception.getMessage());

        } catch (SubscriptionService.Forbidden exception) {
            error(exchange, 403, exception.getMessage());

        } catch (Problem exception) {
            error(exchange, exception.status, exception.getMessage());

        } catch (JsonProcessingException exception) {
            error(exchange, 400, "El JSON recibido no es válido.");

        } catch (IllegalArgumentException exception) {
            error(exchange, 400, exception.getMessage());

        } catch (SQLException exception) {
            System.err.println(
                    "Error de investigación: " + exception.getMessage()
            );
            error(exchange, 503, "No se pudo acceder a la base de datos.");
        }

        return true;
    }

    private static void requireMethod(
            HttpExchange exchange, String method
    ) {
        if (!method.equals(exchange.getRequestMethod())) {
            exchange.getResponseHeaders().set("Allow", method);
            throw new Problem(405, "Método no permitido.");
        }
    }

    private static JsonNode readBody(HttpExchange exchange)
            throws IOException {

        String contentType =
                exchange.getRequestHeaders().getFirst("Content-Type");

        if (contentType == null
                || !contentType.split(";", 2)[0].strip()
                        .equalsIgnoreCase("application/json")) {
            throw new Problem(
                    415, "Utiliza Content-Type: application/json."
            );
        }

        byte[] bytes = exchange.getRequestBody()
                .readNBytes(MAX_BODY + 1);

        if (bytes.length > MAX_BODY) {
            throw new Problem(413, "Solicitud demasiado grande.");
        }

        JsonNode body = JSON.readTree(bytes);

        if (body == null || !body.isObject()) {
            throw new IllegalArgumentException(
                    "Se esperaba un objeto JSON."
            );
        }

        return body;
    }

    private static String text(JsonNode node, String field) {
        JsonNode value = node.path(field);

        if (!value.isTextual() || value.asText().isBlank()) {
            throw new IllegalArgumentException(
                    "Falta un campo textual válido: " + field
            );
        }

        return value.asText();
    }

    private static long afterId(HttpExchange exchange) {
        String query = exchange.getRequestURI().getRawQuery();

        if (query == null) {
            return 0;
        }

        String found = null;

        for (String parameter : query.split("&")) {
            String[] parts = parameter.split("=", 2);

            if (URLDecoder.decode(parts[0], StandardCharsets.UTF_8)
                    .equals("after_id")) {

                if (found != null || parts.length != 2) {
                    throw new IllegalArgumentException(
                            "Cursor repetido o vacío."
                    );
                }

                found = URLDecoder.decode(
                        parts[1], StandardCharsets.UTF_8
                );
            }
        }

        long result = found == null ? 0 : Long.parseLong(found);

        if (result < 0) {
            throw new IllegalArgumentException("Cursor negativo.");
        }

        return result;
    }

    private static void error(
            HttpExchange exchange, int status, String message
    ) throws IOException {

        ObjectNode response = JSON.createObjectNode();
        response.put("status", "error");
        response.put("message", message);
        send(exchange, status, response);
    }

    private static void send(
            HttpExchange exchange, int status, JsonNode value
    ) throws IOException {

        byte[] bytes = JSON.writeValueAsBytes(value);

        exchange.getResponseHeaders().set(
                "Content-Type", "application/json; charset=utf-8"
        );
        exchange.sendResponseHeaders(status, bytes.length);
        exchange.getResponseBody().write(bytes);
    }
}