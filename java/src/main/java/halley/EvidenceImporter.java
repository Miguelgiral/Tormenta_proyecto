package halley;

import com.fasterxml.jackson.databind.JsonNode;

import java.io.Console;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.util.Arrays;
import java.util.Comparator;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.stream.Stream;

public final class EvidenceImporter {

    private static final String[] FILES = {
            "personal.csv", "estacion.csv", "tarjetas.csv",
            "radio.txt", "energia.json", "presencia.csv",
            "temperatura.csv", "bitacora.txt"
    };

    private EvidenceImporter() {
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 1) {
            throw new IllegalArgumentException(
                    "Indica la ruta del ejecutable Haskell."
            );
        }

        Map<String, byte[]> originals = new LinkedHashMap<>();

        for (String name : FILES) {
            originals.put(
                    name,
                    Files.readAllBytes(Path.of("datos/originales", name))
            );
        }

        JsonNode integration = integrateSnapshot(
                Path.of(args[0]), originals
        );

        Console console = System.console();

        if (console == null) {
            throw new IOException(
                    "Ejecuta Java directamente en la terminal de VS Code."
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

            connection.setAutoCommit(false);

            try {
                Map<String, Long> sourceIds = new LinkedHashMap<>();

                for (Map.Entry<String, byte[]> entry
                        : originals.entrySet()) {

                    long sourceId = saveSource(
                            connection,
                            entry.getKey(),
                            entry.getValue()
                    );

                    sourceIds.put(entry.getKey(), sourceId);
                }

                long referenceVersion = ReferenceRepository.save(
                        connection,
                        integration.path("references"),
                        sourceIds
                );

                long integrationId = NormalizedRepository.save(
                        connection,
                        integration,
                        referenceVersion,
                        sourceIds
                );

                connection.commit();

                System.out.println("COMMIT: importación completa.");
                System.out.println(
                        "Fuentes originales: " + sourceIds.size()
                );
                System.out.println(
                        "Versión de referencias: " + referenceVersion
                );
                System.out.println(
                        "Integración: " + integrationId
                );
                System.out.println(
                        "Eventos guardados: "
                                + (integration.path("timeline").size()
                                + integration.path("undated").size())
                );
                System.out.println(
                        "Anomalías guardadas: "
                                + integration.path("issues").size()
                );

            } catch (Exception exception) {
                try {
                    connection.rollback();
                    System.err.println(
                            "ROLLBACK: no se confirmó la importación."
                    );
                } catch (Exception rollbackError) {
                    exception.addSuppressed(rollbackError);
                }

                throw exception;
            }

        } finally {
            Arrays.fill(password, '\0');
        }
    }

    private static JsonNode integrateSnapshot(
            Path executable,
            Map<String, byte[]> originals
    ) throws IOException {

        Path temporary = Files.createTempDirectory("halley-snapshot-");

        try {
            for (Map.Entry<String, byte[]> entry : originals.entrySet()) {
                Files.write(
                        temporary.resolve(entry.getKey()),
                        entry.getValue()
                );
            }

            return new HaskellClient(executable).integrate(
                    temporary, "2041-06-14"
            );

        } finally {
            try (Stream<Path> paths = Files.walk(temporary)) {
                for (Path path : paths.sorted(
                        Comparator.reverseOrder()).toList()) {
                    Files.deleteIfExists(path);
                }
            }
        }
    }

    private static long saveSource(
            Connection connection,
            String name,
            byte[] content
    ) throws Exception {

        String hash = HexFormat.of().formatHex(
                MessageDigest.getInstance("SHA-256").digest(content)
        );

        String search = """
                SELECT id, contenido
                FROM halley.fuente
                WHERE nombre = ? AND sha256 = ?
                ORDER BY id
                LIMIT 1
                """;

        try (PreparedStatement statement =
                     connection.prepareStatement(search)) {

            statement.setString(1, name);
            statement.setString(2, hash);

            try (ResultSet result = statement.executeQuery()) {
                if (result.next()) {
                    if (!Arrays.equals(content, result.getBytes("contenido"))) {
                        throw new IOException(
                                "El contenido existente no coincide: " + name
                        );
                    }

                    return result.getLong("id");
                }
            }
        }

        String insert = """
                INSERT INTO halley.fuente
                    (nombre, tipo, contenido, sha256)
                VALUES (?, ?, ?, ?)
                RETURNING id
                """;

        try (PreparedStatement statement =
                     connection.prepareStatement(insert)) {

            boolean reference =
                    name.equals("personal.csv")
                    || name.equals("estacion.csv");

            statement.setString(1, name);
            statement.setString(2, reference ? "referencia" : "evidencia");
            statement.setBytes(3, content);
            statement.setString(4, hash);

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new IOException(
                            "No se obtuvo identificador para " + name
                    );
                }

                return result.getLong("id");
            }
        }
    }
}