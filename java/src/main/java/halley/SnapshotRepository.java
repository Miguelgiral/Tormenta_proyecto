package halley;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;

public final class SnapshotRepository {

    private SnapshotRepository() {
    }

    // Participa en la transacción del procesador.
    public static void inherit(
            Connection connection,
            long parentId,
            long childId
    ) throws SQLException {

        if (parentId == childId) {
            throw new SQLException(
                    "Una integración no puede heredarse a sí misma."
            );
        }

        ReferenceRepository.execute(connection, """
                INSERT INTO halley.integracion_padre
                    (integracion_id, padre_id)
                VALUES (?, ?)
                """, childId, parentId);

        ReferenceRepository.execute(connection, """
                INSERT INTO halley.integracion_fuente
                    (integracion_id, fuente_id)
                SELECT ?, fuente_id
                FROM halley.integracion_fuente
                WHERE integracion_id = ?
                ON CONFLICT DO NOTHING
                """, childId, parentId);

        ReferenceRepository.execute(connection, """
                INSERT INTO halley.evento (
                    integracion_id, clave_normalizador, tipo,
                    tiempo_inicio, tiempo_fin, precision_temporal,
                    texto_temporal_original, supuestos, datos
                )
                SELECT ?, clave_normalizador, tipo,
                       tiempo_inicio, tiempo_fin, precision_temporal,
                       texto_temporal_original, supuestos, datos
                FROM halley.evento
                WHERE integracion_id = ?
                ON CONFLICT (integracion_id, clave_normalizador)
                DO NOTHING
                """, childId, parentId);

        // Los eventos nuevos conservan los registros originales
        // de los eventos equivalentes de la integración anterior.
        ReferenceRepository.execute(connection, """
                INSERT INTO halley.evento_origen (evento_id, registro_id)
                SELECT nuevo.id, origen.registro_id
                FROM halley.evento anterior
                JOIN halley.evento nuevo
                  ON nuevo.clave_normalizador = anterior.clave_normalizador
                 AND nuevo.integracion_id = ?
                JOIN halley.evento_origen origen
                  ON origen.evento_id = anterior.id
                WHERE anterior.integracion_id = ?
                ON CONFLICT DO NOTHING
                """, childId, parentId);

        copyIssues(connection, parentId, childId);
    }

    private static void copyIssues(
            Connection connection,
            long parentId,
            long childId
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                SELECT id, categoria, descripcion, tratamiento
                FROM halley.anomalia
                WHERE integracion_id = ?
                ORDER BY id
                """)) {

            statement.setLong(1, parentId);

            try (ResultSet issues = statement.executeQuery()) {
                while (issues.next()) {
                    long previousIssue = issues.getLong("id");

                    long newIssue = insertIssue(
                            connection,
                            childId,
                            issues.getString("categoria"),
                            issues.getString("descripcion"),
                            issues.getString("tratamiento")
                    );

                    ReferenceRepository.execute(connection, """
                            INSERT INTO halley.anomalia_registro
                                (anomalia_id, registro_id)
                            SELECT ?, registro_id
                            FROM halley.anomalia_registro
                            WHERE anomalia_id = ?
                            ON CONFLICT DO NOTHING
                            """, newIssue, previousIssue);

                    // Traducir referencias a eventos hacia sus copias.
                    ReferenceRepository.execute(connection, """
                            INSERT INTO halley.anomalia_evento
                                (anomalia_id, evento_id)
                            SELECT ?, nuevo.id
                            FROM halley.anomalia_evento enlace
                            JOIN halley.evento anterior
                              ON anterior.id = enlace.evento_id
                            JOIN halley.evento nuevo
                              ON nuevo.clave_normalizador =
                                 anterior.clave_normalizador
                             AND nuevo.integracion_id = ?
                            WHERE enlace.anomalia_id = ?
                            ON CONFLICT DO NOTHING
                            """, newIssue, childId, previousIssue);
                }
            }
        }
    }

    private static long insertIssue(
            Connection connection,
            long integrationId,
            String category,
            String description,
            String treatment
    ) throws SQLException {

        try (PreparedStatement statement = connection.prepareStatement("""
                INSERT INTO halley.anomalia
                    (integracion_id, categoria, descripcion, tratamiento)
                VALUES (?, ?, ?, ?)
                RETURNING id
                """)) {

            statement.setLong(1, integrationId);
            statement.setString(2, category);
            statement.setString(3, description);
            statement.setString(4, treatment);

            try (ResultSet result = statement.executeQuery()) {
                if (!result.next()) {
                    throw new SQLException(
                            "No se obtuvo la anomalía copiada."
                    );
                }

                return result.getLong(1);
            }
        }
    }
}