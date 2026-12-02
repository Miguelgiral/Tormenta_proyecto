"""Pruebas de robustez sobre una base Halley-7 aislada e inicializada."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
import json
import os
from pathlib import Path
import socket
import subprocess
from threading import Barrier
import time
from urllib.request import Request, urlopen
from uuid import UUID, uuid4


ROOT = Path(__file__).resolve().parents[1]
CLASSPATH = "java/out;java/lib/*"


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def wait_for(description, predicate, seconds=45):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        result = predicate()
        if result:
            return result
        time.sleep(0.2)
    raise RuntimeError(f"Tiempo agotado: {description}")


def stop(process):
    if process.poll() is None:
        if os.name == "nt":
            # El lanzador de Java de Windows puede iniciar la JVM en un proceso hijo.
            result = subprocess.run(
                ["taskkill", "/PID", str(process.pid), "/T", "/F"],
                capture_output=True,
            )
            if result.returncode and process.poll() is None:
                raise RuntimeError(f"No se pudo detener el árbol del proceso {process.pid}.")
        else:
            process.kill()
    process.wait(timeout=10)


def run(args):
    directory = ROOT / "datos" / "runtime" / f"robustez-{uuid4()}"
    queue = directory / "cola"
    directory.mkdir(parents=True)
    print(f"Registros y cola de la prueba: {directory}", flush=True)

    password = os.environ["HALLEY_DB_PASSWORD"]
    env = os.environ | {
        "HALLEY_JDBC_URL": f"jdbc:postgresql://{args.db_host}:{args.db_port}/{args.database}",
        "HALLEY_DB_USER": "halley_java",
        "HALLEY_API_PORT": str(args.api_port),
        "HALLEY_SIMULATOR_QUEUE": str(queue),
    }
    pg_env = env | {"PGPASSWORD": password}
    pg = [
        args.psql, "-X", "-w", "-Aqt", "-h", args.db_host, "-p", str(args.db_port),
        "-U", "halley_java", "-d", args.database, "-v", "ON_ERROR_STOP=1",
    ]
    base = f"http://127.0.0.1:{args.api_port}/api"

    def sql(statement):
        result = subprocess.run(
            [*pg, "-c", statement], env=pg_env, text=True, encoding="utf-8",
            capture_output=True, check=True, timeout=10,
        )
        return result.stdout.strip()

    def request(path, body=None, token=None):
        headers = {"Content-Type": "application/json"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        data = json.dumps(body).encode() if isinstance(body, dict) else body
        with urlopen(Request(base + path, data=data, headers=headers), timeout=15) as response:
            return response.status, json.load(response)

    def publication():
        integration, version = sql(
            "SELECT integracion_id, version FROM halley.estado_investigacion WHERE id = 1"
        ).split("|")
        return int(integration), int(version)

    with socket.socket() as port:
        check(port.connect_ex(("127.0.0.1", args.api_port)) != 0,
              "El puerto de la prueba ya está ocupado.")

    historical, previous_version = publication()
    original_count = sql(f"SELECT count(*) FROM halley.evento WHERE integracion_id = {historical}")
    check(sql("SELECT count(*) FROM halley.procesamiento_vivo WHERE estado <> 'completada'") == "0",
          "La base de prueba tiene lecturas previas sin procesar.")

    with ExitStack() as stack:
        def start(log_name, component, *arguments):
            log = stack.enter_context((directory / f"{log_name}.log").open("wb"))
            process = subprocess.Popen(
                ["java", "-cp", CLASSPATH, "halley." + component, *arguments],
                cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT,
            )
            stack.callback(stop, process)
            return process

        offline = start("simulador-sin-api", "StationSimulator", "3", "100")
        files = wait_for("tres lecturas en disco", lambda: (
            list(queue.glob("*.json")) if len(list(queue.glob("*.json"))) == 3 else None
        ))
        stop(offline)

        readings = [file.read_bytes() for file in files]
        ids = [str(UUID(json.loads(reading)["reading_id"])) for reading in readings]
        id_list = ", ".join(f"'{reading_id}'" for reading_id in ids)

        api = start("api", "ApiServer")

        def healthy():
            check(api.poll() is None, "La API terminó. Consulta api.log.")
            try:
                return request("/health")[0] == 200
            except OSError:
                return False

        wait_for("arranque de API", healthy)
        replay = start("simulador-recuperado", "StationSimulator", "0", "100")
        check(replay.wait(timeout=30) == 0 and not list(queue.glob("*.json")),
              "El simulador reiniciado no vació su cola.")
        check(
            sql(f"SELECT count(*) FROM halley.lectura_vivo WHERE id IN ({id_list})") == "3",
            "Faltan lecturas registradas al reiniciar el simulador.",
        )
        for reading in readings:
            status, receipt = request("/readings", reading)
            check(status == 200 and receipt["duplicate"], "El reintento no fue idempotente.")

        # Bloquear el punto de publicación deja al trabajador entre reserva y commit.
        with subprocess.Popen(
            pg, env=pg_env, text=True, encoding="utf-8",
            stdin=subprocess.PIPE, stdout=subprocess.PIPE,
        ) as lock:
            try:
                lock.stdin.write(
                    "BEGIN;\nSET LOCAL lock_timeout = '5s';\n"
                    "SELECT id FROM halley.estado_investigacion WHERE id=1 FOR UPDATE;\n"
                )
                lock.stdin.flush()
                check(lock.stdout.readline().strip() == "1", "No se pudo bloquear la publicación.")
                interrupted = start("trabajador-interrumpido", "LiveWorker", args.live)
                reserved = wait_for("reserva del trabajador", lambda: sql(
                    f"SELECT lectura_id FROM halley.procesamiento_vivo "
                    f"WHERE estado='procesando' AND lectura_id IN ({id_list})"
                ))
                stop(interrupted)
            finally:
                lock.stdin.close()
                lock.wait(timeout=10)

        reserved = str(UUID(reserved))
        check(publication()[1] == previous_version, "La lectura interrumpida llegó a publicarse.")
        sql(f"""
            UPDATE halley.procesamiento_vivo SET lease_hasta = clock_timestamp() - interval '1 second'
            WHERE lectura_id = '{reserved}' AND estado = 'procesando'
        """)

        tokens = [
            request("/investigators", {"name": f"Prueba robustez {index}"})[1]["token"]
            for index in (1, 2)
        ]
        question = {
            "integration_id": historical, "sensor": "T-ALM",
            "at_epoch": 2254790000, "threshold": -7.3,
        }

        def answer(token, barrier):
            barrier.wait(timeout=10)
            status, response = request("/temperature-queries", question, token)
            check(status == 201, "La consulta no quedó registrada.")
            payload = response["payload"]
            query_id = payload.pop("query_id")
            return query_id, payload

        with ThreadPoolExecutor(max_workers=2) as pool:
            workers = [
                start(f"trabajador-{index}", "LiveWorker", args.live) for index in (1, 2)
            ]
            expected = previous_version + len(readings)
            overlap = False
            deadline = time.monotonic() + 45
            while time.monotonic() < deadline:
                before = publication()[1]
                barrier = Barrier(2)
                results = [pool.submit(answer, token, barrier) for token in tokens]
                first, second = [result.result(timeout=25) for result in results]
                check(first[0] != second[0] and first[1] == second[1],
                      "Las consultas iguales en la misma integración devolvieron conclusiones distintas.")
                for query_id, payload in (first, second):
                    revision = str(UUID(payload["revision_id"]))
                    query = str(UUID(query_id))
                    check(sql(f"""
                        SELECT count(*)
                        FROM halley.consulta_ejecucion q
                        JOIN halley.consulta_revision enlace
                          ON enlace.consulta_id = q.id
                        JOIN halley.revision r
                          ON r.id = enlace.revision_id
                        WHERE q.id = '{query}'
                          AND q.integracion_id = {historical}
                          AND r.id = '{revision}'
                          AND r.integracion_id = q.integracion_id
                          AND r.vista = q.vista
                    """) == "1",
                        "La consulta no coincide con su revision persistida.")
                after = publication()[1]
                overlap |= before < after
                check(all(worker.poll() is None for worker in workers), "Un trabajador terminó.")
                if after >= expected:
                    break
            check(overlap, "La publicación no avanzó durante ningún par de consultas.")

        active, final_version = publication()
        check(final_version == expected, "El número de publicaciones no coincide con las lecturas.")
        check(sql(f"""
            SELECT count(*) FROM halley.procesamiento_vivo
            WHERE lectura_id IN ({id_list}) AND estado = 'completada'
        """) == "3", "Una lectura quedó sin completar.")
        check(sql(f"""
            SELECT count(*) FROM halley.procesamiento_vivo
            WHERE lectura_id = '{reserved}' AND intentos >= 2
        """) == "1", "No se recuperó la reserva vencida.")
        check(sql(f"""
            SELECT count(*) FROM (
                SELECT v.id FROM halley.lectura_vivo v
                JOIN halley.registro_original r ON r.fuente_id = v.fuente_id
                JOIN halley.evento_origen o ON o.registro_id = r.id
                JOIN halley.evento e ON e.id = o.evento_id
                WHERE v.id IN ({id_list}) AND e.integracion_id = {active}
                GROUP BY v.id HAVING count(DISTINCT e.id) = 1
            ) AS publicados
        """) == "3", "La cronología activa perdió o duplicó eventos de la prueba.")
        check(sql(f"SELECT count(*) FROM halley.evento WHERE integracion_id = {historical}")
              == original_count, "Cambió la integración fijada para las consultas.")

    print("3/3 lecturas recuperadas y publicadas una sola vez.")
    print("Reserva vencida recuperada con dos trabajadores activos.")
    print("Consultas de dos investigadores consistentes durante la publicación.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--database", required=True, help="Base aislada ya inicializada")
    parser.add_argument("--live", required=True, help="Ruta absoluta a halley-live.exe")
    parser.add_argument("--psql", default="psql")
    parser.add_argument("--db-host", default="127.0.0.1")
    parser.add_argument("--db-port", default=5432, type=int)
    parser.add_argument("--api-port", default=8081, type=int)
    run(parser.parse_args())
