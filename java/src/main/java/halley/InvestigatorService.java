package halley;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;

import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.OffsetDateTime;
import java.util.HexFormat;
import java.util.UUID;

public final class InvestigatorService {

    private static final ObjectMapper JSON = new ObjectMapper();
    private static final SecureRandom RANDOM = new SecureRandom();

    private final String password;

    public record Investigator(UUID id, String name) {
    }

    public static final class Unauthorized extends RuntimeException {
        public Unauthorized() {
            super("La sesión no existe o ha vencido.");
        }
    }

    public InvestigatorService(String password) {
        this.password = password;
    }

    private Connection connect() throws SQLException {
        return DriverManager.getConnection(
                "jdbc:postgresql://127.0.0.1:5432/halley7",
                "halley_java",
                password
        );
    }

    public ObjectNode register(String name) throws SQLException {
        if (name == null || name.isBlank()
                || name.strip().length() > 100) {
            throw new IllegalArgumentException(
                    "El nombre debe tener entre 1 y 100 caracteres."
            );
        }

        String normalizedName = name.strip();
        UUID investigatorId = UUID.randomUUID();

        byte[] secret = new byte[32];
        RANDOM.nextBytes(secret);
        String token = HexFormat.of().formatHex(secret);
        String tokenHash = hash(token);

        try (Connection connection = connect()) {
            connection.setAutoCommit(false);

            try {
                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             INSERT INTO halley.investigador (id, nombre)
                             VALUES (?, ?)
                             """)) {

                    statement.setObject(1, investigatorId);
                    statement.setString(2, normalizedName);
                    statement.executeUpdate();
                }

                OffsetDateTime expires;

                try (PreparedStatement statement =
                             connection.prepareStatement("""
                             INSERT INTO halley.sesion_investigador
                                 (token_sha256, investigador_id, vence_en)
                             VALUES (
                                 ?, ?,
                                 CURRENT_TIMESTAMP + interval '8 hours'
                             )
                             RETURNING vence_en
                             """)) {

                    statement.setString(1, tokenHash);
                    statement.setObject(2, investigatorId);

                    try (ResultSet result = statement.executeQuery()) {
                        if (!result.next()) {
                            throw new SQLException(
                                    "No se pudo crear la sesión."
                            );
                        }
                        expires = result.getObject(
                                1, OffsetDateTime.class
                        );
                    }
                }

                connection.commit();

                ObjectNode response = JSON.createObjectNode();
                response.put("investigator_id", investigatorId.toString());
                response.put("name", normalizedName);
                response.put("token", token);
                response.put(
                        "expires_at", expires.toInstant().toString()
                );

                return response;

            } catch (SQLException | RuntimeException exception) {
                connection.rollback();
                throw exception;
            }
        }
    }

    public Investigator authenticate(String authorization)
            throws SQLException {

        if (authorization == null
                || !authorization.regionMatches(
                        true, 0, "Bearer ", 0, 7)) {
            throw new Unauthorized();
        }

        String token = authorization.substring(7).strip();

        if (!token.matches("[0-9a-f]{64}")) {
            throw new Unauthorized();
        }

        try (Connection connection = connect();
             PreparedStatement statement = connection.prepareStatement("""
                     SELECT i.id, i.nombre
                     FROM halley.sesion_investigador s
                     JOIN halley.investigador i
                       ON i.id = s.investigador_id
                     WHERE s.token_sha256 = ?
                       AND s.vence_en > clock_timestamp()
                     """)) {

            statement.setString(1, hash(token));

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new Unauthorized();
                }

                return new Investigator(
                        result.getObject("id", UUID.class),
                        result.getString("nombre")
                );
            }
        }
    }

    private static String hash(String token) {
        try {
            return HexFormat.of().formatHex(
                    MessageDigest.getInstance("SHA-256").digest(
                            token.getBytes(
                                    java.nio.charset.StandardCharsets.UTF_8
                            )
                    )
            );
        } catch (NoSuchAlgorithmException exception) {
            throw new IllegalStateException(
                    "SHA-256 no disponible.", exception
            );
        }
    }
}