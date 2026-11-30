package halley;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.Set;

public final class IntegrationDemo {

    private static final Set<String> MODULES = Set.of(
            "COM", "DOR", "LAB-A", "LAB-B",
            "GEN", "RAD", "ALM", "EXT"
    );

    private IntegrationDemo() {
    }

    public static void main(String[] args)
            throws IOException, NoSuchAlgorithmException {

        Path source = Path.of("datos/originales/estacion.csv");
        byte[] original = Files.readAllBytes(source);

        String hash = HexFormat.of().formatHex(
                MessageDigest.getInstance("SHA-256").digest(original)
        );

        List<String> lines = Files.readAllLines(
                source, StandardCharsets.UTF_8
        );

        if (lines.isEmpty()
                || !lines.getFirst().replace("\uFEFF", "").strip()
                .equals("puerta,modulo_1,modulo_2,lector_tarjeta")) {
            throw new IOException("Encabezado de estacion.csv inválido.");
        }

        List<String> doors = new ArrayList<>();
        Set<String> codes = new java.util.HashSet<>();

        for (int index = 1; index < lines.size(); index++) {
            String line = lines.get(index);

            if (line.isBlank()) {
                throw new IOException(
                        "Fila vacía en estación: " + (index + 1)
                );
            }

            String[] fields = line.split(",", -1);

            if (fields.length != 4) {
                throw new IOException(
                        "Fila de estación inválida: " + (index + 1)
                );
            }

            for (int field = 0; field < fields.length; field++) {
                fields[field] = fields[field].strip();
            }

            if (!fields[0].matches("P[0-9]+")
                    || !codes.add(fields[0])
                    || !MODULES.contains(fields[1])
                    || !MODULES.contains(fields[2])
                    || fields[1].equals(fields[2])
                    || !(fields[3].equals("si")
                         || fields[3].equals("no"))) {
                throw new IOException(
                        "Referencia de puerta inválida: " + (index + 1)
                );
            }

            // Los valores interpolados están restringidos arriba
            // a códigos seguros, sin caracteres especiales JSON.
            String evidenceId =
                    "sha256:" + hash + ":line:" + (index + 1);

            doors.add("""
                    {"code":"%s","from":"%s","to":"%s","reader":%s,"evidence_id":"%s"}
                    """.formatted(
                    fields[0],
                    fields[1],
                    fields[2],
                    fields[3].equals("si"),
                    evidenceId
            ).strip());
        }

        if (doors.isEmpty()) {
            throw new IOException("La estación no contiene puertas.");
        }

        String request = """
                {"protocol_version":1,"request_id":"java-ruta-001","operation":"evaluate_query","payload":{"query_id":"demo-001","revision_id":"sha256:%s","view":"original","question":{"type":"route_possible","parameters":{"from":"COM","to":"GEN","available_seconds":240}},"snapshot":{"topology_complete":false,"doors":[%s]}}}
                """.formatted(hash, String.join(",", doors)).strip();

        try (PrologClient client = new PrologClient(
                Path.of("C:/Program Files/swipl/bin/swipl.exe"),
                Path.of("prolog/src/servidor.pl"))) {

            System.out.println("Puertas leídas: " + doors.size());
            System.out.println(client.request(request, 5));
        }
    }
}