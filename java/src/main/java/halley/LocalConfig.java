package halley;

import java.io.Console;
import java.io.IOException;
import java.nio.file.Path;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;

final class LocalConfig {

    private LocalConfig() {
    }

    static Connection connect(String password) throws SQLException {
        return DriverManager.getConnection(
                value("HALLEY_JDBC_URL", "jdbc:postgresql://127.0.0.1:5432/halley7"),
                value("HALLEY_DB_USER", "halley_java"),
                password
        );
    }

    static char[] password() throws IOException {
        String configured = System.getenv("HALLEY_DB_PASSWORD");
        if (configured != null && !configured.isEmpty()) {
            return configured.toCharArray();
        }

        Console console = System.console();
        if (console == null) {
            throw new IOException("Usa una terminal o configura HALLEY_DB_PASSWORD.");
        }

        char[] secret = console.readPassword("Contraseña PostgreSQL de Halley-7: ");
        if (secret == null || secret.length == 0) {
            throw new IOException("Se requiere la contraseña PostgreSQL.");
        }
        return secret;
    }

    static PrologClient prolog() throws IOException {
        return new PrologClient(
                Path.of(value("HALLEY_SWIPL", "swipl")),
                Path.of("prolog/src/servidor.pl")
        );
    }

    static String value(String name, String fallback) {
        String configured = System.getenv(name);
        return configured == null || configured.isBlank() ? fallback : configured;
    }

    static int apiPort() {
        return Integer.parseInt(value("HALLEY_API_PORT", "8080"));
    }
}
